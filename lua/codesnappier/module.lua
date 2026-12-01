local module = {
  generator = nil,
}

local path_utils = require("codesnappier.utils.path")
local platform = require("codesnappier.utils.platform")
local uv = vim.uv or vim.loop

local OS_LIB_EXTENSION_MAP = {
  mac = "dylib",
  osx = "dylib",
  windows = "dll",
  linux = "so",
}

local sep = path_utils.get_separator()

-- Background build state, shared by every caller in this Neovim instance.
local build = {
  status = "idle", -- idle | building | ready | failed
  output = "",
  callbacks = {},
  verified_builds = {},
}

function module.get_lib_extension()
  local extension = OS_LIB_EXTENSION_MAP[jit.os:lower()]
  return extension or "so"
end

local function get_plugin_root()
  return vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
end

local function get_lib_file_name()
  local is_win = platform.is_windows()
  return (is_win and "generator." or "libgenerator.") .. module.get_lib_extension()
end

-- The native generator is compiled from source. A Rust toolchain is a hard
-- requirement: no prebuilt binaries are bundled, downloaded or cached.
function module.has_rust_toolchain()
  return vim.fn.executable("cargo") == 1 and vim.fn.executable("rustc") == 1
end

--- Current background build status: "idle" | "building" | "ready" | "failed".
function module.build_status()
  return build.status
end

--- Last cargo output, useful for diagnostics and error messages.
function module.build_output()
  return build.output
end

local function latest_source_mtime(plugin_root)
  local generator_dir = path_utils.join(sep, plugin_root, "generator")
  local manifest = path_utils.join(sep, generator_dir, "Cargo.toml")
  if vim.fn.filereadable(manifest) ~= 1 then
    return nil -- packaged install without sources; nothing to rebuild
  end

  local files = {
    manifest,
    path_utils.join(sep, generator_dir, "Cargo.lock"),
    path_utils.join(sep, plugin_root, ".cargo", "config.toml"),
    path_utils.join(sep, plugin_root, "vendor", "codesnap", "Cargo.toml"),
  }
  for _, source in ipairs(vim.fn.glob(path_utils.join(sep, generator_dir, "src", "**", "*.rs"), true, true)) do
    table.insert(files, source)
  end
  for _, source in ipairs(
    vim.fn.glob(path_utils.join(sep, plugin_root, "vendor", "codesnap", "src", "**", "*.rs"), true, true)
  ) do
    table.insert(files, source)
  end

  local max_mtime = 0
  for _, file in ipairs(files) do
    local mtime = vim.fn.getftime(file)
    if mtime > max_mtime then
      max_mtime = mtime
    end
  end

  return max_mtime
end

local function get_stamp_file_path()
  local state_dir = vim.fn.stdpath("state")
  if type(state_dir) ~= "string" or state_dir == "" then
    return nil
  end
  return path_utils.join(sep, state_dir, "codesnappier", "verified_builds.json")
end

local function read_stamp_table(stamp_path)
  if not stamp_path or vim.fn.filereadable(stamp_path) ~= 1 then
    return {}
  end
  local ok_read, lines = pcall(vim.fn.readfile, stamp_path)
  if not ok_read or type(lines) ~= "table" or #lines == 0 then
    return {}
  end
  local ok_decode, data = pcall(vim.json.decode, table.concat(lines, "\n"))
  if not ok_decode or type(data) ~= "table" then
    return {}
  end
  return data
end

local function stamp_key(plugin_root, profile)
  return plugin_root .. "::" .. profile
end

local function get_verified_entry(plugin_root, profile)
  local key = stamp_key(plugin_root, profile)
  local cached = build.verified_builds[key]
  if cached then
    return cached
  end

  local data = read_stamp_table(get_stamp_file_path())
  local entry = data[key]
  if type(entry) == "table" then
    build.verified_builds[key] = entry
    return entry
  end
  return nil
end

local function save_verified_entry(plugin_root, profile, entry)
  local key = stamp_key(plugin_root, profile)
  build.verified_builds[key] = entry

  local stamp_path = get_stamp_file_path()
  if not stamp_path then
    return
  end

  local stamp_dir = vim.fs.dirname(stamp_path)
  if stamp_dir and stamp_dir ~= "" and vim.fn.isdirectory(stamp_dir) == 0 then
    local ok_mkdir = pcall(vim.fn.mkdir, stamp_dir, "p")
    if not ok_mkdir then
      return
    end
  end

  local data = read_stamp_table(stamp_path)
  data[key] = entry
  local ok_encode, encoded = pcall(vim.json.encode, data)
  if not ok_encode or type(encoded) ~= "string" then
    return
  end

  local tmp_path = stamp_path .. ".tmp." .. tostring(vim.fn.getpid())
  local ok_write = pcall(vim.fn.writefile, { encoded }, tmp_path)
  if not ok_write then
    pcall(uv.fs_unlink, tmp_path)
    return
  end

  local ok_rename = pcall(uv.fs_rename, tmp_path, stamp_path)
  if not ok_rename then
    pcall(uv.fs_unlink, tmp_path)
    pcall(vim.fn.writefile, { encoded }, stamp_path)
  end
end

-- True when the crate sources changed after the given library was built.
local function sources_newer_than(lib_path, plugin_root, is_debug)
  local max_mtime = latest_source_mtime(plugin_root)
  if not max_mtime then
    return false
  end

  local lib_time = vim.fn.getftime(lib_path)
  if lib_time <= 0 then
    return false
  end

  if max_mtime <= lib_time then
    return false
  end

  local profile = is_debug and "debug" or "release"
  local verified = get_verified_entry(plugin_root, profile)
  if
    verified
    and verified.lib_path == lib_path
    and verified.lib_mtime == lib_time
    and verified.source_mtime
    and max_mtime <= verified.source_mtime
  then
    return false
  end

  return true
end

local function lib_candidates(plugin_root, is_debug)
  local lib_file = get_lib_file_name()
  local release_lib = path_utils.join(sep, plugin_root, "generator", "target", "release", lib_file)
  local debug_lib = path_utils.join(sep, plugin_root, "generator", "target", "debug", lib_file)
  local packaged_lib = path_utils.join(sep, plugin_root, "lua", "generator." .. module.get_lib_extension())

  local candidates
  if is_debug then
    candidates = { debug_lib, release_lib, packaged_lib }
  else
    candidates = { release_lib, packaged_lib, debug_lib }
  end

  local cargo_target_dir = vim.env.CARGO_TARGET_DIR
  if cargo_target_dir and cargo_target_dir ~= "" then
    local custom_release = path_utils.join(sep, cargo_target_dir, "release", lib_file)
    local custom_debug = path_utils.join(sep, cargo_target_dir, "debug", lib_file)
    if is_debug then
      table.insert(candidates, 1, custom_debug)
      table.insert(candidates, 2, custom_release)
    else
      table.insert(candidates, 1, custom_release)
      table.insert(candidates, 2, custom_debug)
    end
  end

  return candidates
end

-- Where the library would live, without dlopen()ing it. We deliberately avoid
-- loading a stale library that a background build is about to overwrite.
local function find_library_path(plugin_root, is_debug)
  for _, candidate in ipairs(lib_candidates(plugin_root, is_debug)) do
    if vim.fn.filereadable(candidate) == 1 then
      return candidate
    end
  end
  return nil
end

local function tail(text, max_lines)
  local lines = vim.split(text or "", "\n", { plain = true })
  if #lines <= max_lines then
    return table.concat(lines, "\n")
  end
  return table.concat(vim.list_slice(lines, #lines - max_lines + 1), "\n")
end

local function notify(message, level)
  if vim.in_fast_event() then
    vim.schedule(function()
      vim.notify("CodeSnappier: " .. message, level)
    end)
    return
  end
  vim.notify("CodeSnappier: " .. message, level)
end

local function flush_callbacks(ok, output)
  local callbacks = build.callbacks
  build.callbacks = {}
  for _, cb in ipairs(callbacks) do
    cb(ok, output)
  end
end

--- Compile the generator in the background. Never blocks the editor, so a
--- snapshot command cannot freeze Neovim while cargo runs.
--- @param is_debug boolean|nil
--- @param on_done fun(ok: boolean, output: string)|nil
--- @return boolean started
function module.build_async(is_debug, on_done)
  local plugin_root = get_plugin_root()

  if build.status == "building" then
    if on_done then
      table.insert(build.callbacks, on_done)
    end
    return false
  end

  local generator_dir = path_utils.join(sep, plugin_root, "generator")
  local manifest = path_utils.join(sep, generator_dir, "Cargo.toml")
  if vim.fn.filereadable(manifest) ~= 1 then
    build.status = "failed"
    build.output = "generator sources not found at " .. generator_dir
    if on_done then
      on_done(false, build.output)
    end
    return false
  end

  if not module.has_rust_toolchain() then
    build.status = "failed"
    build.output = "cargo/rustc not found"
    notify(
      "a Rust toolchain is required to compile the native generator. "
        .. "Install it from https://rustup.rs and restart Neovim.",
      vim.log.levels.ERROR
    )
    if on_done then
      on_done(false, build.output)
    end
    return false
  end

  local cmd = { "cargo", "build", "--manifest-path", manifest }
  if not is_debug then
    table.insert(cmd, "--release")
  end

  local profile = is_debug and "debug" or "release"
  local started_source_mtime = latest_source_mtime(plugin_root)

  build.status = "building"
  build.output = ""
  build.callbacks = on_done and { on_done } or {}

  local stdout_chunks = {}
  local stderr_chunks = {}

  local function collect(sink)
    return function(_, data)
      if not data then
        return
      end
      for _, line in ipairs(data) do
        if line ~= "" then
          sink[#sink + 1] = line
        end
      end
    end
  end

  local job = vim.fn.jobstart(cmd, {
    -- Cargo discovers `.cargo/config.toml` by walking up from its working
    -- directory. Running from the plugin root is required: the macOS Lua
    -- module link flags live there, and without them the build fails with
    -- undefined `lua_*` symbols (and recompiles every dependency).
    cwd = plugin_root,
    stdout_buffered = true,
    stderr_buffered = true,
    on_stdout = collect(stdout_chunks),
    on_stderr = collect(stderr_chunks),
    on_exit = function(_, code)
      vim.schedule(function()
        local parts = {}
        if #stderr_chunks > 0 then
          table.insert(parts, table.concat(stderr_chunks, "\n"))
        end
        if #stdout_chunks > 0 then
          table.insert(parts, table.concat(stdout_chunks, "\n"))
        end
        local output = table.concat(parts, "\n")
        build.output = output

        local built_lib_path = find_library_path(plugin_root, is_debug)
        local ok = code == 0 and built_lib_path ~= nil
        if ok then
          build.status = "ready"
          if started_source_mtime then
            save_verified_entry(plugin_root, profile, {
              lib_path = built_lib_path,
              lib_mtime = vim.fn.getftime(built_lib_path),
              source_mtime = started_source_mtime,
            })
          end
        else
          build.status = "failed"
          local reason = code == 0 and "cargo produced no generator library"
            or ("cargo exited with code " .. tostring(code))
          notify("cargo build failed (" .. reason .. "):\n" .. tail(output, 25), vim.log.levels.ERROR)
        end

        flush_callbacks(ok, output)
      end)
    end,
  })

  if job <= 0 then
    build.status = "failed"
    build.output = "failed to start cargo"
    notify("failed to start cargo. Is it installed and on your PATH?", vim.log.levels.ERROR)
    flush_callbacks(false, build.output)
    return false
  end

  return true
end

--- Build in the background if the library is missing or older than the
--- sources. Called during plugin startup so compilation happens before the
--- first snapshot command instead of inside it.
--- @param is_debug boolean|nil
--- @return boolean started
function module.ensure_built_async(is_debug)
  local plugin_root = get_plugin_root()
  local lib_path = find_library_path(plugin_root, is_debug)

  if lib_path and not sources_newer_than(lib_path, plugin_root, is_debug) then
    build.status = "ready"
    return false
  end

  -- Do not hammer cargo or repeat errors after a failure in this session; a
  -- restart (or a manual `make build_generator`) retries.
  if build.status == "failed" then
    return false
  end

  if not module.has_rust_toolchain() then
    build.status = "failed"
    build.output = "cargo/rustc not found"
    if not lib_path then
      notify(
        "a Rust toolchain is required to compile the native generator. "
          .. "Install it from https://rustup.rs, then run 'make build_generator' "
          .. "inside the plugin directory.",
        vim.log.levels.ERROR
      )
    end
    return false
  end

  return module.build_async(is_debug)
end

--- Load the generator, compiling it in the background when necessary.
--- Returns nil plus a human readable reason instead of blocking or throwing,
--- so commands can notify the user and carry on.
--- @param is_debug boolean|nil
--- @return table|nil generator
--- @return string|nil error
function module.load_generator(is_debug)
  if module.generator ~= nil then
    return module.generator
  end

  local plugin_root = get_plugin_root()
  local lib_path = find_library_path(plugin_root, is_debug)

  if not lib_path then
    if not module.has_rust_toolchain() then
      build.status = "failed"
      build.output = "cargo/rustc not found"
      local msg = "a Rust toolchain is required to compile the native generator. "
        .. "Install it from https://rustup.rs, then run 'make build_generator' "
        .. "inside the plugin directory."
      return nil, msg
    end

    module.ensure_built_async(is_debug)
    if build.status == "building" then
      return nil, "the native generator is still compiling in the background; please try again in a moment"
    end
    return nil, "the native generator could not be built.\n" .. tail(build.output, 25)
  end

  if sources_newer_than(lib_path, plugin_root, is_debug) then
    if module.has_rust_toolchain() and build.status ~= "failed" then
      module.ensure_built_async(is_debug)
      if build.status == "building" then
        return nil, "the native generator is being rebuilt in the background; please try again in a moment"
      end
    end
  end

  local loader, load_err = package.loadlib(lib_path, "luaopen_generator")
  if not loader then
    local suffix = load_err and (": " .. tostring(load_err)) or ""
    return nil, "failed to load the native generator at " .. lib_path .. suffix
  end

  local ok, generator = pcall(loader)
  if not ok then
    return nil, "failed to initialize the native generator: " .. tostring(generator)
  end

  module.generator = generator
  return generator
end

--- Path of the current generator library, or nil when it is not built yet.
--- Starts a background build when the sources are newer than the library.
--- @param is_debug boolean|nil
--- @return string|nil
function module.generator_file_path(is_debug)
  local plugin_root = get_plugin_root()
  local lib_path = find_library_path(plugin_root, is_debug)
  if lib_path and sources_newer_than(lib_path, plugin_root, is_debug) then
    module.ensure_built_async(is_debug)
  end
  return lib_path
end

return module

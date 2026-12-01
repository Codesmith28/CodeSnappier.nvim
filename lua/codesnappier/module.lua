local module = {
  generator = nil,
}

local path_utils = require("codesnappier.utils.path")
local platform = require("codesnappier.utils.platform")

local OS_LIB_EXTENSION_MAP = {
  mac = "dylib",
  osx = "dylib",
  windows = "dll",
  linux = "so",
}

local sep = path_utils.get_separator()

function module.get_lib_extension()
  local extension = OS_LIB_EXTENSION_MAP[jit.os:lower()]
  return extension or "so"
end

local function get_plugin_root()
  return vim.fn.fnamemodify(debug.getinfo(1).source:sub(2), ":p:h:h:h")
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

-- True when the crate sources changed after the given library was built.
local function sources_newer_than(lib_path, plugin_root)
  local generator_dir = path_utils.join(sep, plugin_root, "generator")
  local manifest = path_utils.join(sep, generator_dir, "Cargo.toml")
  if vim.fn.filereadable(manifest) ~= 1 then
    return false -- packaged install without sources; nothing to rebuild
  end

  local lib_time = vim.fn.getftime(lib_path)
  if lib_time <= 0 then
    return false
  end

  local files = {
    manifest,
    path_utils.join(sep, generator_dir, "Cargo.lock"),
    path_utils.join(sep, plugin_root, "vendor", "codesnap", "Cargo.toml"),
  }
  for _, source in ipairs(vim.fn.glob(path_utils.join(sep, generator_dir, "src", "**", "*.rs"), false, true)) do
    table.insert(files, source)
  end
  for _, source in ipairs(
    vim.fn.glob(path_utils.join(sep, plugin_root, "vendor", "codesnap", "src", "**", "*.rs"), false, true)
  ) do
    table.insert(files, source)
  end

  for _, file in ipairs(files) do
    if vim.fn.getftime(file) > lib_time then
      return true
    end
  end

  return false
end

local function build_generator(plugin_root, is_debug)
  local generator_dir = path_utils.join(sep, plugin_root, "generator")
  local manifest = path_utils.join(sep, generator_dir, "Cargo.toml")

  if vim.fn.filereadable(manifest) ~= 1 then
    return false, "generator sources not found at " .. generator_dir
  end

  local cmd = { "cargo", "build", "--manifest-path", manifest }
  if not is_debug then
    table.insert(cmd, "--release")
  end

  vim.notify("CodeSnappier: compiling native generator with cargo...", vim.log.levels.INFO)
  local result = vim.fn.system(cmd)
  if vim.v.shell_error ~= 0 then
    return false, result
  end

  return true
end

local function try_load(candidate)
  if vim.fn.filereadable(candidate) ~= 1 then
    return nil
  end
  if package.loadlib(candidate, "luaopen_generator") then
    return candidate
  end
  return nil
end

-- Get the path of the generator library, building it from source when needed.
function module.generator_file_path(is_debug)
  local plugin_root = get_plugin_root()
  local ext = module.get_lib_extension()
  local lib_file = get_lib_file_name()

  local release_lib = path_utils.join(sep, plugin_root, "generator", "target", "release", lib_file)
  local debug_lib = path_utils.join(sep, plugin_root, "generator", "target", "debug", lib_file)
  local packaged_lib = path_utils.join(sep, plugin_root, "lua", "generator." .. ext)

  local search_targets = is_debug and { debug_lib, release_lib, packaged_lib }
    or { release_lib, packaged_lib, debug_lib }

  local found = nil
  for _, candidate in ipairs(search_targets) do
    found = try_load(candidate)
    if found then
      break
    end
  end

  local stale = found ~= nil and module.has_rust_toolchain() and sources_newer_than(found, plugin_root)
  if found and not stale then
    return found
  end

  if not module.has_rust_toolchain() then
    if found then
      return found
    end
    error(
      "CodeSnappier requires a Rust toolchain to compile its native generator, "
        .. "but cargo/rustc were not found.\n"
        .. "Install Rust from https://rustup.rs, then run 'make build_generator' "
        .. "inside the plugin directory."
    )
  end

  local ok, build_err = build_generator(plugin_root, is_debug)
  if not ok then
    if found then
      vim.notify(
        "CodeSnappier: cargo build failed, keeping the existing generator binary:\n" .. tostring(build_err),
        vim.log.levels.WARN
      )
      return found
    end
    error("CodeSnappier: cargo build failed:\n" .. tostring(build_err))
  end

  local rebuilt = try_load(is_debug and debug_lib or release_lib)
    or try_load(is_debug and release_lib or debug_lib)
  if rebuilt then
    return rebuilt
  end

  if found then
    return found
  end

  error(
    "CodeSnappier: cargo build succeeded but the generator library could not be loaded. "
      .. "Try running 'make build_generator' inside the plugin directory."
  )
end

function module.load_generator(is_debug)
  if module.generator ~= nil then
    return module.generator
  end

  local generator_path = module.generator_file_path(is_debug)
  local loader = package.loadlib(generator_path, "luaopen_generator")

  if not loader then
    error("Failed to load generator: " .. generator_path)
  end

  module.generator = loader()
  return module.generator
end

return module

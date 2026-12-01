local static = require("codesnappier.static")
local table_utils = require("codesnappier.utils.table")
local module = require("codesnappier.module")
local config_module = require("codesnappier.config")
local modal = require("codesnappier.modal")
local path = require("codesnappier.path")
local path_utils = require("codesnappier.utils.path")

local main = {
  cwd = static.cwd,
  highlight_mode_config = nil,
}

-- Start compiling (if needed) as soon as Neovim finishes loading the module,
-- without blocking startup or any snapshot command.
vim.schedule(function()
  module.ensure_built_async()
end)

local function get_generator()
  local generator, err = module.load_generator()
  if not generator then
    local level = module.build_status() == "failed" and vim.log.levels.ERROR or vim.log.levels.WARN
    vim.notify("CodeSnappier: " .. (err or "native generator is not available"), level)
    return nil
  end
  return generator
end

function main.setup(config)
  static.config = table_utils.merge_config(static.config, config == nil and {} or config)
  if static.config.snapshot_config then
    path.expand_paths_in_config(static.config.snapshot_config)
  end
end

-- Save snapshot to specified save_path
--- @param save_path string|table|nil
--- @param detail table|nil
function main.save(save_path, detail)
  if type(save_path) == "table" and detail == nil then
    detail = save_path
    save_path = nil
  end
  local generator = get_generator()
  if not generator then
    return
  end
  local resolved_path = path_utils.resolve_save_path(save_path)

  local parent_dir = vim.fs.dirname(resolved_path)
  if parent_dir and parent_dir ~= "" and vim.fn.isdirectory(parent_dir) == 0 then
    vim.fn.mkdir(parent_dir, "p")
  end

  local config = config_module.get_config(detail)
  generator.save(resolved_path, config)
  pcall(vim.cmd, "delmarks <>")
  vim.notify("Save snapshot in " .. resolved_path .. " successfully", vim.log.levels.INFO)
end

--- Fast non-blocking clipboard copy for generated image snapshots
--- @param config table
--- @param generator table|nil
--- @return boolean
local function copy_snapshot_image(config, generator)
  generator = generator or get_generator()
  if not generator then
    return false
  end

  if vim.fn.has("linux") == 1 and generator.get_png_bytes then
    local is_wayland = (vim.env.WAYLAND_DISPLAY ~= nil and vim.env.WAYLAND_DISPLAY ~= "")
      or (vim.env.WAYLAND_SOCKET ~= nil and vim.env.WAYLAND_SOCKET ~= "")
    local is_x11 = (vim.env.DISPLAY ~= nil and vim.env.DISPLAY ~= "")

    if is_wayland and vim.fn.executable("wl-copy") == 1 then
      local ok, bytes = pcall(generator.get_png_bytes, config)
      if ok and bytes and #bytes > 0 then
        local job = vim.fn.jobstart({ "wl-copy", "--type", "image/png" }, { detach = true })
        if job > 0 then
          vim.fn.jobsend(job, bytes)
          vim.fn.jobclose(job, "stdin")
          return true
        end
      end
    elseif is_x11 and vim.fn.executable("xclip") == 1 then
      local ok, bytes = pcall(generator.get_png_bytes, config)
      if ok and bytes and #bytes > 0 then
        local job = vim.fn.jobstart({ "xclip", "-selection", "clipboard", "-target", "image/png" }, { detach = true })
        if job > 0 then
          vim.fn.jobsend(job, bytes)
          vim.fn.jobclose(job, "stdin")
          return true
        end
      end
    end
  end

  -- Native generator copy (macOS NSPasteboard, Windows Win32 clipboard, or Linux arboard fallback)
  generator.copy(config)
  return true
end

-- Copy snapshot into clipboard
--- @param detail_or_path any
--- @param maybe_detail table|nil
function main.copy(detail_or_path, maybe_detail)
  local generator = get_generator()
  if not generator then
    return
  end
  local detail = type(detail_or_path) == "table" and detail_or_path
    or (type(maybe_detail) == "table" and maybe_detail or nil)
  local config = config_module.get_config(detail)
  if not copy_snapshot_image(config, generator) then
    return
  end
  pcall(vim.cmd, "delmarks <>")
  vim.notify("The snapshot is copied into clipboard successfully!", vim.log.levels.INFO)
end

-- Generate ASCII code snapshot and copy it into clipboard
--- @param detail_or_path any
--- @param maybe_detail table|nil
function main.copy_ascii(detail_or_path, maybe_detail)
  local generator = get_generator()
  if not generator then
    return
  end
  local detail = type(detail_or_path) == "table" and detail_or_path
    or (type(maybe_detail) == "table" and maybe_detail or nil)
  local config = config_module.get_config(detail)
  generator.copy_ascii(config)
  pcall(vim.cmd, "delmarks <>")
  vim.notify("The ASCII code snapshot is copied into clipboard successfully!", vim.log.levels.INFO)
end

--- @param detail_or_path any
--- @param maybe_detail table|nil
function main.copy_highlight(detail_or_path, maybe_detail)
  if not get_generator() then
    return
  end
  local detail = type(detail_or_path) == "table" and detail_or_path
    or (type(maybe_detail) == "table" and maybe_detail or nil)
  local original_config = config_module.get_config(detail)
  if not original_config or not original_config.content or not original_config.content.content then
    vim.notify("No code is selected", vim.log.levels.ERROR)
    return
  end

  local selected_text = original_config.content.content
  local filetype = vim.bo.filetype

  -- Pop up the modal and handle the result in the callback
  modal.pop_modal(selected_text, filetype, function(selection)
    if not selection then
      vim.notify("Selection cancelled", vim.log.levels.INFO)
      return
    end

    -- Extract the selected lines from the original text
    local lines = vim.split(selected_text, "\n", { plain = true })
    local start_line, end_line = selection[1], selection[2]

    -- Validate line numbers
    if start_line < 1 or end_line > #lines or start_line > end_line then
      vim.notify("Invalid selection range", vim.log.levels.ERROR)
      return
    end

    local config = config_module.get_config(detail)
    if not config or not config.content then
      vim.notify("Failed to get configuration", vim.log.levels.ERROR)
      return
    end

    config.content.highlight_lines = {
      { start_line, end_line, static.config.highlight_color },
    }

    if not copy_snapshot_image(config) then
      return
    end
    pcall(vim.cmd, "delmarks <>")
    vim.notify("The snapshot is copied into clipboard successfully!", vim.log.levels.INFO)
  end)
end

--- @param save_path string|table|nil
--- @param detail table|nil
function main.save_highlight(save_path, detail)
  if type(save_path) == "table" and detail == nil then
    detail = save_path
    save_path = nil
  end
  if not get_generator() then
    return
  end
  local resolved_path = path_utils.resolve_save_path(save_path)
  local original_config = config_module.get_config(detail)
  if not original_config or not original_config.content or not original_config.content.content then
    vim.notify("No code is selected", vim.log.levels.ERROR)
    return
  end

  local selected_text = original_config.content.content
  local filetype = vim.bo.filetype

  modal.pop_modal(selected_text, filetype, function(selection)
    if not selection then
      vim.notify("Selection cancelled", vim.log.levels.INFO)
      return
    end

    local lines = vim.split(selected_text, "\n", { plain = true })
    local start_line, end_line = selection[1], selection[2]

    if start_line < 1 or end_line > #lines or start_line > end_line then
      vim.notify("Invalid selection range", vim.log.levels.ERROR)
      return
    end

    local config = config_module.get_config(detail)
    if not config or not config.content then
      vim.notify("Failed to get configuration", vim.log.levels.ERROR)
      return
    end

    config.content.highlight_lines = {
      { start_line, end_line, static.config.highlight_color },
    }

    local parent_dir = vim.fs.dirname(resolved_path)
    if parent_dir and parent_dir ~= "" and vim.fn.isdirectory(parent_dir) == 0 then
      vim.fn.mkdir(parent_dir, "p")
    end

    local active_generator = get_generator()
    if not active_generator then
      return
    end
    active_generator.save(resolved_path, config)
    pcall(vim.cmd, "delmarks <>")
    vim.notify("Save snapshot in " .. resolved_path .. " successfully", vim.log.levels.INFO)
  end)
end

return main

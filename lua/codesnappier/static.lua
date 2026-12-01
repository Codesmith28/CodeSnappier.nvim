local path_utils = require("codesnappier.utils.path")

return {
  config = {
    font_family = nil, -- Optional explicit font (e.g. "JetBrains Mono"). nil/"auto" = system monospace, "terminal" = active terminal font
    show_line_number = true,
    diff_config = {
      add_color = "#98C37960",
      delete_color = "#E06C7550",
    },
    highlight_color = "#ffffff20",
    show_workspace = true,
    snapshot_config = {
      theme = "nvim_theme",
      title = nil,
      window = {
        mac_window_bar = true,
        shadow = {
          radius = 0,
          color = "#00000000",
        },
        margin = {
          x = 0,
          y = 0,
        },
        border = {
          width = 0,
          color = "#00000000",
        },
        title_config = {
          color = "#ffffff",
        },
        radius = 12,
      },
      themes_folders = {},
      fonts_folders = {},
      line_number_color = nil,
      command_output_config = {
        prompt = "❯",
        prompt_color = "#F78FB3",
        command_color = "#98C379",
        string_arg_color = "#ff0000",
      },
      code_config = {
        breadcrumbs = {
          enable = true,
          separator = "/",
          color = "#80848b",
        },
      },
      watermark = nil,
      -- nil = solid background derived from the active colorscheme
      background = nil,
    },
  },
  cwd = path_utils.back(path_utils.back(debug.getinfo(1, "S").source:sub(2):match("(.*[/\\])"))),
}

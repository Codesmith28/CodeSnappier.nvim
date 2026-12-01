<h1 align="center">CodeSnappier.nvim</h1>

<p align="center">
  <b>Fast, beautiful code snapshots for Neovim — noticeably snappier.</b><br>
  Matches your active colorscheme and system monospace font, and generates clean edge-to-edge PNGs.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Neovim-0.9+-57A143?logo=neovim&logoColor=fff&style=flat-square" alt="Neovim 0.9+" />
  <img src="https://img.shields.io/badge/Rust-Core-DEA584?logo=rust&logoColor=fff&style=flat-square" alt="Rust" />
  <img src="https://img.shields.io/badge/License-MIT-green?style=flat-square" alt="License" />
</p>

---

## ✨ Features

- 🎨 **Neovim Theme Matching**: Automatically extracts your editor's active colorscheme.
- 🔤 **System Monospace by Default**: Uses the system monospace font (SF Mono/Menlo on macOS, fontconfig's monospace on Linux, Consolas on Windows); override it with `font_family`.
- 🪟 **macOS Title Bar**: Displays macOS traffic lights and repository-relative breadcrumbs.
- 🖼️ **Edge-to-Edge Output**: Solid theme background and no outer padding by default — the window fills the PNG. (Transparency and padding remain opt-in.)
- ⚡ **Near-Instant (~98ms)**: Optimized Rust engine with non-blocking, detached async clipboard delivery.
- 🦀 **Built From Source**: The native engine is compiled locally with Cargo. A Rust toolchain (`cargo` + `rustc`) is required — no prebuilt binaries are bundled or downloaded.

---

## ⚡ Performance

| Operation | Upstream | CodeSnappier | Speedup |
| :--- | :--- | :--- | :--- |
| **Copy to Clipboard** (`:CodeSnappier`, ~10 lines) | ~1,225 ms | **~98 ms** | **~12x faster** |
| **Save to Disk** (`:CodeSnappierSave`, ~10 lines) | ~180 ms | **~95 ms** | **~1.9x faster** |
| **Clipboard Delivery Hand-off** | ~1,185 ms (blocking) | **~1.5 ms** (detached) | **~790x faster** |
| **Format & Installation** | `.tiff` / requires Rust | **Pure PNG / built from source** | **Universal** |

---

## 📦 Installation

> **Requires a Rust toolchain.** CodeSnappier compiles its native engine from source, so `cargo` and `rustc` must be installed (see [rustup.rs](https://rustup.rs)). The plugin compiles asynchronously in the background when loaded on startup (if not already built), or eagerly on install/update via `build = "make build_generator"` below.

### [lazy.nvim](https://github.com/folke/lazy.nvim)

```lua
{
  "Codesmith28/CodeSnappier.nvim",
  build = "make build_generator",
  event = "VeryLazy",
  cmd = { "CodeSnappier", "CodeSnappierSave", "CodeSnap", "CodeSnapSave" },
  keys = {
    { "<leader>Cc", "<cmd>CodeSnappier<cr>", mode = "x", desc = "Copy snapshot to clipboard" },
    { "<leader>Cs", "<cmd>CodeSnappierSave<cr>", mode = "x", desc = "Save snapshot to file" },
  },
  opts = {
    save_path = "~/Pictures/Screenshots",
  },
}
```

> `event = "VeryLazy"` (or `lazy = false`) ensures CodeSnappier loads at startup so background compilation runs before your first snapshot command, instead of being deferred until `cmd`/`keys` is triggered.

<details>
<summary>Other plugin managers (Packer, vim-plug)</summary>

#### [packer.nvim](https://github.com/wbthomason/packer.nvim)
```lua
use({
  "Codesmith28/CodeSnappier.nvim",
  config = function()
    require("codesnappier").setup()
  end,
  run = "make build_generator",
})
```

#### [vim-plug](https://github.com/junegunn/vim-plug)
```vim
Plug 'Codesmith28/CodeSnappier.nvim', { 'do': 'make build_generator' }
```
</details>

<details>
<summary>Building from source</summary>

```bash
git clone https://github.com/Codesmith28/CodeSnappier.nvim.git ~/.local/share/nvim/lazy/CodeSnappier.nvim
cd ~/.local/share/nvim/lazy/CodeSnappier.nvim
make build_generator
```

`cargo` and `rustc` must be on your `PATH`; the script exits with an error if they are missing.
</details>

---

## ⌨️ Commands & Keymaps

| Command | Alias | Keymap (Visual) | Description |
| :--- | :--- | :--- | :--- |
| `:CodeSnappier` | `:CodeSnap` | `<leader>Cc` | Copies snapshot to clipboard strictly as PNG. |
| `:CodeSnappierSave [path]` | `:CodeSnapSave` | `<leader>Cs` | Saves snapshot to disk strictly as PNG. |
| `:CodeSnappierHighlight` | `:CodeSnapHighlight` | — | Interactively select lines to highlight before copying. |
| `:CodeSnappierASCII` | `:CodeSnapASCII` | — | Copies snapshot as ASCII art text box. |

---

## ⚙️ Configuration

CodeSnappier works out of the box with zero configuration. You can customize any option in `setup()`:

```lua
require("codesnappier").setup({
  -- Font override. nil / "auto" = system monospace for your OS
  -- (SF Mono/Menlo on macOS, fontconfig monospace on Linux, Consolas on
  -- Windows). Use "terminal" to match your terminal emulator font, or any
  -- installed family name such as "JetBrains Mono".
  font_family = nil,

  -- Default destination directory for :CodeSnappierSave
  save_path = "~/Pictures/Screenshots",

  -- Show line numbers in snapshot
  show_line_number = true,

  -- Prepend repository folder name to breadcrumbs
  show_workspace = true,

  snapshot_config = {
    -- "auto" extracts active Neovim colorscheme (or set static theme like "candy")
    theme = "auto",

    -- Render scale factor (2 = fast HiDPI, 3 = 4K retina)
    scale_factor = 2,

    -- Window styling
    window = {
      mac_window_bar = true,
      -- Outer padding around the window. 0 = the window fills the PNG.
      margin = { x = 0, y = 0 },
      shadow = { radius = 0, color = "#00000000" },
      border = { width = 0, color = "#00000000" },
      radius = 12,
    },

    -- Solid theme background by default. Set "#00000000" for transparency
    -- (useful together with a non-zero window.margin).
    background = nil,

    -- Watermark (disabled by default)
    watermark = nil,

    code_config = {
      breadcrumbs = {
        enable = true,
        separator = "/",
      },
    },
  },
})
```

---

## 📄 License

[MIT](LICENSE)

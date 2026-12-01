# Patched `codesnap` crate (vendored)

Source: <https://crates.io/crates/codesnap> version 0.13.4 (MIT), originally
from <https://github.com/codesnap-rs/codesnap> (formerly `mistricky/CodeSnap`).

`generator/Cargo.toml` depends on this local copy via a path dependency. It is
built from source like the rest of the project; nothing is downloaded at
runtime.

## Why it is vendored

Upstream measures text with a hardcoded `CaskaydiaCove Nerd Font` (its bundled
font) but renders text with the configured font. When the configured font is
wider than Caskaydia (almost any system monospace font), the computed window
width is too small and code lines overflow the window. Upstream 0.14.0 and
`main` still have this bug, hence the local patch.

## Changes from upstream 0.13.4

1. **Measure with the font that is actually drawn**
   - `FontRenderer::measure_text` now takes `Attrs` instead of using a
     hardcoded font family.
   - `Code`, `CommandLineHeader`, `CommandLineOutput`, `Breadcrumbs`,
     `LineNumber` and `Title` measure with the same font family (and weight,
     for the title) they render with.
   - Breadcrumbs width is measured instead of estimated at 8px/char.

2. **No bundled fonts**
   - Removed `assets/fonts` (~13 MB) and the `include_bytes!` constants.
   - `FontRenderer::new` loads system fonts (`FontSystem::new()`), then the
     configured `fonts_folders`. The default attrs fall back to
     `Family::Monospace`.

3. **Removed unused examples** (`examples/`) to keep the vendor small.
   `assets/code_themes` and `assets/theme_configs` are still required by
   `ThemeProvider`/`themes.rs`.

4. **Minor warning cleanups** (unused `var` import, deprecated `std::i64`
   import) so the crate builds without needless noise.

Keep these patches in mind when bumping the upstream version.

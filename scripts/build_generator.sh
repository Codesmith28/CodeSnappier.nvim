#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

if ! command -v cargo >/dev/null 2>&1 || ! command -v rustc >/dev/null 2>&1; then
  echo "error: CodeSnappier requires a Rust toolchain (cargo/rustc)." >&2
  echo "Install it from https://rustup.rs and try again." >&2
  exit 1
fi

PROFILE_DIR="debug"
CARGO_FLAGS=()
if [[ "${1:-}" == "--release" ]]; then
  PROFILE_DIR="release"
  CARGO_FLAGS=(--release)
fi

# Run Cargo from the repo root so .cargo/config.toml (e.g. macOS dynamic_lookup)
# always applies regardless of the caller's working directory.
cd "$REPO_ROOT"
cargo build "${CARGO_FLAGS[@]}" --manifest-path "$REPO_ROOT/generator/Cargo.toml"

LIB_EXT="so"
case "$(uname -s)" in
  Darwin) LIB_EXT="dylib" ;;
  MINGW*|MSYS*|CYGWIN*) LIB_EXT="dll" ;;
esac

# cdylib output is libgenerator.<ext> on Unix and generator.<ext> on Windows.
SRC_LIB="$REPO_ROOT/generator/target/$PROFILE_DIR/libgenerator.$LIB_EXT"
if [ ! -f "$SRC_LIB" ]; then
  SRC_LIB="$REPO_ROOT/generator/target/$PROFILE_DIR/generator.$LIB_EXT"
fi

if [ ! -f "$SRC_LIB" ]; then
  echo "error: cargo build finished but no generator library was found in generator/target/$PROFILE_DIR" >&2
  exit 1
fi

mkdir -p "$REPO_ROOT/lua"
cp -f "$SRC_LIB" "$REPO_ROOT/lua/generator.$LIB_EXT"
echo "Built native generator: lua/generator.$LIB_EXT"

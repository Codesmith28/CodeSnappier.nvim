{
  description = "CodeSnappier.nvim - fast, pretty code snapshots for Neovim";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs = {
    self,
    nixpkgs,
  }: let
    # Systems for which the generator is compiled and the plugin is provided.
    systems = [
      "x86_64-linux"
      "aarch64-linux"
      "x86_64-darwin"
      "aarch64-darwin"
    ];

    forAllSystems = f:
      nixpkgs.lib.genAttrs systems (system:
        f {
          inherit system;
          pkgs = import nixpkgs {inherit system;};
        });

    # Plugin version, read from project.toml so it stays in sync with releases.
    version = let
      toml = builtins.readFile ./project.toml;
      m = builtins.match ".*version[[:space:]]*=[[:space:]]*\"([^\"]+)\".*" toml;
    in
      if m == null
      then "0.0.0"
      else builtins.head m;
  in {
    # The Rust `generator` crate, built as a native Lua module (cdylib).
    packages = forAllSystems ({
      pkgs,
      ...
    }: let
      inherit (pkgs) lib stdenv;

      generator = pkgs.rustPlatform.buildRustPackage {
        pname = "codesnap-generator";
        inherit version;
        src = self;
        # Build the `generator` crate from the repo root so its vendored
        # `codesnap` path dependency (../vendor/codesnap) is available.
        buildAndTestSubdir = "generator";
        cargoLock.lockFile = ./generator/Cargo.lock;

        nativeBuildInputs = [
          pkgs.pkg-config
          pkgs.rustPlatform.bindgenHook
        ];

        buildInputs = [
          pkgs.libuv.dev
          pkgs.openssl
        ];

        env = {
          # Use the system OpenSSL rather than the vendored copy pinned in
          # generator/Cargo.toml (vendoring is only needed for cross-compiled
          # release binaries, not for a native Nix build).
          OPENSSL_NO_VENDOR = 1;

          # On Darwin, undefined symbols are resolved at load time against
          # Neovim's LuaJIT runtime.
          RUSTFLAGS = lib.optionalString stdenv.hostPlatform.isDarwin "-C link-arg=-undefined -C link-arg=dynamic_lookup";
        };

        doCheck = false;
      };

      libExt =
        if stdenv.hostPlatform.isDarwin
        then "dylib"
        else "so";

      plugin = pkgs.vimUtils.buildVimPlugin {
        pname = "codesnap.nvim";
        inherit version;
        src = self;
        doCheck = false;

        # Ship the Nix-built generator as the default native module the loader
        # looks for (lua/generator.<ext>). Nothing is downloaded at runtime.
        postInstall = ''
          mkdir -p $out/lua
          ln -s ${generator}/lib/libgenerator.${libExt} $out/lua/generator.${libExt}
        '';
      };
    in {
      inherit generator;
      default = plugin;
    });

    # `nix flake check` builds the plugin and asserts that Neovim can require
    # the plugin and successfully load the native generator module.
    checks = forAllSystems ({
      pkgs,
      system,
    }: {
      plugin-loads = let
        plugin = self.packages.${system}.default;
        nvim = pkgs.neovim;
      in
        pkgs.runCommand "codesnap-plugin-loads" {
          nativeBuildInputs = [nvim];
        } ''
          export HOME=$TMPDIR
          nvim --headless --clean \
            --cmd "set runtimepath^=${plugin}" \
            -c "lua require('codesnappier').setup({})" \
            -c "lua assert(require('codesnappier.module').load_generator() ~= nil, 'generator failed to load')" \
            -c "lua require('codesnap').setup({})" \
            -c "qa!" 2> $TMPDIR/err || (cat $TMPDIR/err; exit 1)
          echo "codesnappier.nvim loaded and generator module resolved" > $out
        '';
    });

    devShells = forAllSystems ({
      pkgs,
      system,
    }: {
      default = pkgs.mkShell {
        inputsFrom = [self.packages.${system}.generator];
        packages = with pkgs; [
          cargo
          rustc
          rust-analyzer
          rustfmt
          clippy
          stylua
        ];
      };
    });

    formatter = forAllSystems ({pkgs, ...}: pkgs.alejandra);
  };
}

{
  pkgs,
  osConfig,
  lib,
  inputs,
  ...
}:
let
  isWSLHost = (osConfig.networking.hostName or "") == "wsl-arifinoid";
  unstablePkgs = import inputs.nixpkgs-unstable {
    system = pkgs.stdenv.hostPlatform.system;
    config.allowUnfree = true;
  };
  npmCli = pkgs.callPackage "${inputs.self}/nix/packages/npm-cli.nix" { };
  rustToolchain = pkgs.rust-bin.stable.latest.default.override {
    extensions = [
      "rust-src"
      "rust-analyzer"
    ];
  };
in
{
  imports = [ inputs.omp.homeManagerModules.default ];

  xdg.configFile."opencode/opencode.json".source = "${inputs.self}/.config/opencode/opencode.json";
  xdg.configFile."opencode/plugins".source = "${inputs.self}/.config/opencode/plugins";
  home.file.".omp/agent/models.yml".source = "${inputs.self}/.config/omp/agent/models.yml";
  home.file.".omp/agent/mcp.json".source = "${inputs.self}/.config/omp/agent/mcp.json";

  # Claude Code stores user-scoped MCP servers in ~/.claude.json (stateful, not
  # a plain config file), so merge the pencil server in without clobbering the
  # rest of that file.
  home.activation.claudeMcpPencil = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    CLAUDE_JSON="$HOME/.claude.json"
    if [ ! -f "$CLAUDE_JSON" ]; then
      printf '%s\n' '{"mcpServers":{}}' > "$CLAUDE_JSON"
      chmod 600 "$CLAUDE_JSON"
    fi
    ${pkgs.jq}/bin/jq '
      .mcpServers = ((.mcpServers // {}) | .pencil = {
        "type": "stdio",
        "command": "/mnt/c/Users/Arif Kiki/AppData/Local/Programs/Pen/resources/app.asar.unpacked/out/mcp-server-windows-x64.exe",
        "args": ["--app", "desktop"],
        "env": {}
      })
    ' "$CLAUDE_JSON" > "$CLAUDE_JSON.tmp" && mv "$CLAUDE_JSON.tmp" "$CLAUDE_JSON"
  '';

  # The LongCat token is not committed. .config/claude/settings.json holds a
  # placeholder and the real ANTHROPIC_AUTH_TOKEN is injected at activation
  # from sops, so the secret never ends up in the repo or the nix store.
  home.activation.claudeSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    SECRET_FILE=${lib.escapeShellArg osConfig.sops.secrets.longcat_api_key.path}
    SETTINGS="$HOME/.claude/settings.json"
    install -d -m 0755 "$HOME/.claude"
    umask 077
    ${pkgs.jq}/bin/jq --rawfile token "$SECRET_FILE" \
      '.env.ANTHROPIC_AUTH_TOKEN = ($token | rtrimstr("\n"))' \
      ${lib.escapeShellArg "${inputs.self}/.config/claude/settings.json"} > "$SETTINGS.tmp"
    mv "$SETTINGS.tmp" "$SETTINGS"
  '';

  home.activation.wakatimeCfg = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    WKEY=$(cat ${osConfig.sops.secrets.wakatime_api_key.path})
    umask 077
    printf '[settings]\napi_key = %s\n' "$WKEY" > "$HOME/.wakatime.cfg"
  '';

  home.packages =
    with pkgs;
    [
      npmCli.pi
      npmCli."9router"
      npmCli.omo
      npmCli.rea
      npmCli.codebuddy
      bun
      unstablePkgs.claude-code
      bash-language-server
      cmake
      colima
      docker
      docker-compose
      eslint
      fzf
      gcc
      gnumake
      go
      gofumpt
      goimports-reviser
      golangci-lint
      golines
      go-migrate
      gopls
      inputs.herdr.packages.${pkgs.system}.default
      jq
      just
      k9s
      lua5_4_compat
      lua-language-server
      meson
      minikube
      nixfmt-classic
      nodejs
      nodePackages.typescript
      nodePackages.typescript-language-server
      unstablePkgs.opencode
      openssl
      openssl.dev
      pgsync
      pkg-config
      pnpm
      podman
      podman-compose
      postgresql
      pyright
      python314
      quick-lint-js
      rabbitmq-c
      redis
      rustToolchain
      # tauri deps
      at-spi2-atk.dev
      atk.dev
      cairo.dev
      dbus.dev
      gdk-pixbuf.dev
      glib.dev
      gobject-introspection
      gobject-introspection.dev
      gtk3.dev
      harfbuzz.dev
      librsvg.dev
      libsoup_3.dev
      pango.dev
      webkitgtk_4_1.dev
      zlib
      zlib.dev
      typescript
      typescript-language-server
      uv
      yaml-language-server
      yarn
      zig
    ]
    ++ lib.optionals (!isWSLHost) [ alacritty ];

  programs.go.enable = true;
  programs.go.package = pkgs.go;

  programs.omp.enable = true;
  programs.omp.package = inputs.omp.packages.${pkgs.system}.default.overrideAttrs (old: {
    buildPhase =
      lib.replaceStrings
        [ ''echo "Compiling OMP"'' ]
        [
          ''
            for addon in packages/natives/native/*.node; do
              bun scripts/stamp-native-version.ts "$addon"
            done
            echo "Compiling OMP"
          ''
        ]
        old.buildPhase;
  });

  home.sessionVariables = {
    RUST_SRC_PATH = "${rustToolchain}/lib/rustlib/src/rust/library";
  };

  programs.fish.shellInit =
    let
      pkgConfigPath = lib.makeSearchPath "lib/pkgconfig" [
        pkgs.glib.dev
        pkgs.gtk3.dev
        pkgs.webkitgtk_4_1.dev
        pkgs.libsoup_3.dev
        pkgs.openssl.dev
        pkgs.pango.dev
        pkgs.cairo.dev
        pkgs.gdk-pixbuf.dev
        pkgs.librsvg.dev
        pkgs.atk.dev
        pkgs.at-spi2-atk.dev
        pkgs.dbus.dev
        pkgs.gobject-introspection.dev
        pkgs.harfbuzz.dev
        pkgs.zlib.dev
      ];
    in
    ''


      set -gx PKG_CONFIG_PATH "${pkgConfigPath}" $PKG_CONFIG_PATH
      set -gx LIBRARY_PATH "${lib.makeLibraryPath [ pkgs.zlib ]}" $LIBRARY_PATH
    '';

  programs.alacritty = lib.mkIf (!isWSLHost) {
    enable = true;

    settings = {
      font = {
        normal = {
          family = "FiraCode Nerd Font";
          style = "Regular";
        };
        bold = {
          family = "FiraCode Nerd Font";
          style = "Bold";
        };
        italic = {
          family = "FiraCode Nerd Font";
          style = "Italic";
        };
        size = 12.0;
      };
    };
  };
}

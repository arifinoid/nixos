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

  xdg.configFile."opencode/plugins".source = "${inputs.self}/.config/opencode/plugins";
  home.file.".omp/agent/mcp.json".source = "${inputs.self}/.config/omp/agent/mcp.json";

  # The 100millionai provider is reached through the local 9router, so the
  # configs need the 9router *client* key (nine_router_api_key), not the
  # upstream 100millionai key. The repo configs carry a placeholder and the
  # real key is injected at activation from sops, so the secret never ends up
  # in the repo or the nix store.
  home.activation.agentProviderConfigs = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    install -d -m 0755 "$HOME/.config/opencode" "$HOME/.omp/agent"
    umask 077
    SECRET=${lib.escapeShellArg osConfig.sops.secrets.nine_router_api_key.path}
    ${pkgs.jq}/bin/jq --rawfile key "$SECRET" \
      '.provider."100millionai".options.apiKey = ($key | rtrimstr("\n"))' \
      ${lib.escapeShellArg "${inputs.self}/.config/opencode/opencode.json"} \
      > "$HOME/.config/opencode/opencode.json.tmp"
    mv "$HOME/.config/opencode/opencode.json.tmp" "$HOME/.config/opencode/opencode.json"

    KEY=$(cat "$SECRET")
    KEY="$KEY" ${pkgs.yq-go}/bin/yq \
      '.providers."100millionai".apiKey = strenv(KEY)' \
      ${lib.escapeShellArg "${inputs.self}/.config/omp/agent/models.yml"} \
      > "$HOME/.omp/agent/models.yml.tmp"
    mv "$HOME/.omp/agent/models.yml.tmp" "$HOME/.omp/agent/models.yml"
  '';

  # The LongCat tokens are not committed. .config/claude/settings.json holds a
  # placeholder and the real ANTHROPIC_AUTH_TOKEN is injected at activation
  # from sops, so the secret never ends up in the repo or the nix store.
  #
  # Two settings files are rendered: settings.json uses longcat_api_key and is
  # what plain `claude` reads, while settings-longcat2.json uses
  # longcat_api_key_2 and is picked up by the `claude-longcat2` wrapper. That
  # makes switching keys a per-invocation choice instead of rewriting state.
  home.activation.claudeSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    install -d -m 0755 "$HOME/.claude"
    umask 077
    render_claude_settings() {
      ${pkgs.jq}/bin/jq --rawfile token "$1" \
        '.env.ANTHROPIC_AUTH_TOKEN = ($token | rtrimstr("\n"))' \
        ${lib.escapeShellArg "${inputs.self}/.config/claude/settings.json"} > "$2.tmp"
      mv "$2.tmp" "$2"
    }
    render_claude_settings ${lib.escapeShellArg osConfig.sops.secrets.longcat_api_key.path} "$HOME/.claude/settings.json"
    render_claude_settings ${lib.escapeShellArg osConfig.sops.secrets.longcat_api_key_2.path} "$HOME/.claude/settings-longcat2.json"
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
      # Run Claude Code with the second LongCat key. Plain `claude` keeps using
      # the first key, so a rate-limited session can just be restarted with
      # `claude-longcat2`.
      (writeShellScriptBin "claude-longcat2" ''
        exec ${unstablePkgs.claude-code}/bin/claude --settings "$HOME/.claude/settings-longcat2.json" "$@"
      '')
      bash-language-server
      cmake
      colima
      docker
      docker-compose
      eslint
      fzf
      gcc
      gnumake
      gofumpt
      goimports-reviser
      # stable's golangci-lint is built with go1.24 and refuses to load configs
      # for modules targeting go >= 1.27; unstable builds it with go1.27.3.
      unstablePkgs.golangci-lint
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
  # release-25.05 ships Go 1.24, which cannot build modules that target
  # go >= 1.27 (e.g. Scholaris / Laravel for Go). unstable has go_1_27.
  programs.go.package = unstablePkgs.go_1_27;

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

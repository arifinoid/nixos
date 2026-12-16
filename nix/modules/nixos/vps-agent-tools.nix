# Agent CLIs + dotfiles for the VPS, mirroring the home-manager setup used on
# the laptop/WSL hosts. The VPS has no home-manager (see README), so the
# packages go to environment.systemPackages and the configs are installed into
# /root by an activation script, from the same repo sources the home modules
# use. Host-specific bits (the npx-based rea wrapper) are rewritten for the
# VPS.
{
  config,
  pkgs,
  inputs,
  lib,
  ...
}:

let
  unstablePkgs = import inputs.nixpkgs-unstable {
    system = pkgs.stdenv.hostPlatform.system;
    config.allowUnfree = true;
  };

  npmCli = pkgs.callPackage "${inputs.self}/nix/packages/npm-cli.nix" { };
  agentCli = pkgs.callPackage "${inputs.self}/nix/packages/agent-cli.nix" { };
  opencodePlugin = pkgs.callPackage "${inputs.self}/nix/packages/opencode-plugin.nix" { };
  ecc = pkgs.callPackage "${inputs.self}/nix/packages/ecc-skills.nix" { };
  sync = inputs.icm-sync.packages.${pkgs.stdenv.hostPlatform.system}.sync;

  # Same patch as nix/modules/home/development.nix: omp refuses to load its
  # native addons unless they carry the version stamp.
  ompPkg = inputs.omp.packages.${pkgs.system}.default.overrideAttrs (old: {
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

  # One symlink per skill, into both shared skill directories.
  skillLinks = lib.concatMapStringsSep "\n" (
    name:
    "ln -sfn ${lib.escapeShellArg ecc.skillLinks.${name}.source} "
    + lib.escapeShellArg "/root/.agents/skills/${name}"
    + "\nln -sfn ${lib.escapeShellArg ecc.skillLinks.${name}.source} "
    + lib.escapeShellArg "/root/.claude/skills/${name}"
  ) (lib.attrNames ecc.skillLinks);
in
{
  environment.systemPackages = [
    unstablePkgs.opencode
    unstablePkgs.claude-code
    (pkgs.writeShellScriptBin "claude-longcat2" ''
      exec ${unstablePkgs.claude-code}/bin/claude --settings /root/.claude/settings-longcat2.json "$@"
    '')
    ompPkg
    agentCli.rtk
    agentCli.icm
    sync
    npmCli.rea
  ];

  system.activationScripts.vps-agent-config = ''
    JQ=${lib.escapeShellArg "${pkgs.jq}/bin/jq"}

    install -d -m 0755 /root/.config/opencode /root/.config/opencode/plugins
    install -d -m 0755 /root/.omp/agent
    install -d -m 0755 /root/.agents/skills /root/.claude/skills

    # A stray imperative rtk sits in ~/.local/bin, which ~/.zprofile prepends to
    # PATH, so it would shadow the declarative one declared above. It is the
    # same version, so drop it and let the Nix profile own the binary.
    if [ -e /root/.local/bin/rtk ] && [ ! -L /root/.local/bin/rtk ]; then
      rm -f /root/.local/bin/rtk
    fi

    # OpenCode: the provider config is rendered after setupSecrets (see
    # vps-agent-provider-config below); only the plugins are copied here.
    cp -r ${lib.escapeShellArg "${inputs.self}/.config/opencode/plugins/."} /root/.config/opencode/plugins/
    rm -rf /root/.config/opencode/node_modules
    ln -sfn ${lib.escapeShellArg "${opencodePlugin}/lib/node_modules"} /root/.config/opencode/node_modules

    # omp: the MCP file points rea at the store path. The models file is
    # rendered after setupSecrets (see vps-agent-provider-config below).
    $JQ --arg rea ${lib.escapeShellArg "${npmCli.rea}/bin/rea"} '
      .mcpServers.rea.command = $rea
    ' ${lib.escapeShellArg "${inputs.self}/.config/omp/agent/mcp.json"} > /root/.omp/agent/mcp.json.tmp
    mv /root/.omp/agent/mcp.json.tmp /root/.omp/agent/mcp.json

    # ECC skills (same pinned set as the home-manager hosts).
    ${skillLinks}
  '';

  # Claude Code settings: same source as the desktop hosts, with the LongCat
  # tokens injected from sops. This runs after sops-nix has materialised the
  # secrets, and jq trims the trailing newline the secret carries so the JSON
  # stays valid (the sops template mechanism would inject it verbatim).
  #
  # Plain `claude` uses longcat_api_key; the `claude-longcat2` wrapper below
  # loads the settings file rendered from longcat_api_key_2.
  system.activationScripts.vps-claude-settings = lib.stringAfter [ "setupSecrets" ] ''
    JQ=${lib.escapeShellArg "${pkgs.jq}/bin/jq"}

    install -d -m 0755 /root/.claude
    umask 077
    render_claude_settings() {
      $JQ --rawfile token "$1" '
        .env.ANTHROPIC_AUTH_TOKEN = ($token | rtrimstr("\n"))
      ' ${lib.escapeShellArg "${inputs.self}/.config/claude/settings.json"} > "$2.tmp"
      mv "$2.tmp" "$2"
    }
    render_claude_settings ${lib.escapeShellArg config.sops.secrets.longcat_api_key.path} /root/.claude/settings.json
    render_claude_settings ${lib.escapeShellArg config.sops.secrets.longcat_api_key_2.path} /root/.claude/settings-longcat2.json
  '';

  # opencode/omp provider configs: the 9router *client* key is injected from
  # sops into the placeholder the repo files carry, so it never reaches the
  # repo or the nix store. The 100millionai upstream key stays inside 9router's
  # provider connection. Runs after setupSecrets like the Claude settings above.
  system.activationScripts.vps-agent-provider-config = lib.stringAfter [ "setupSecrets" ] ''
    JQ=${lib.escapeShellArg "${pkgs.jq}/bin/jq"}
    YQ=${lib.escapeShellArg "${pkgs.yq-go}/bin/yq"}
    SECRET=${lib.escapeShellArg config.sops.secrets.nine_router_api_key.path}

    install -d -m 0755 /root/.config/opencode /root/.omp/agent
    umask 077
    $JQ --rawfile key "$SECRET" '
      .provider."100millionai".options.apiKey = ($key | rtrimstr("\n"))
    ' ${lib.escapeShellArg "${inputs.self}/.config/opencode/opencode.json"} > /root/.config/opencode/opencode.json.tmp
    mv /root/.config/opencode/opencode.json.tmp /root/.config/opencode/opencode.json

    KEY=$(cat "$SECRET")
    KEY="$KEY" $YQ '
      .providers."100millionai".apiKey = strenv(KEY)
    ' ${lib.escapeShellArg "${inputs.self}/.config/omp/agent/models.yml"} > /root/.omp/agent/models.yml.tmp
    mv /root/.omp/agent/models.yml.tmp /root/.omp/agent/models.yml
  '';

  # ICM sync client: the VPS is the canonical store, but it also runs a client
  # so memories made on this host join the same store.
  sops.templates."/root/.config/icm-sync/env" = {
    name = "root/.config/icm-sync/env";
    path = "/root/.config/icm-sync/env";
    mode = "0600";
    owner = "root";
    group = "root";
    content = ''
      ICM_SYNC_URL=https://icm.arifinoid.web.id
      ICM_SYNC_TOKEN=${config.sops.placeholder.icm_sync_token}
      ICM_SYNC_DEVICE=vps
    '';
  };

  systemd.services.icm-sync = {
    description = "ICM memory sync";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      # icm-sync takes an exclusive lock on ~/.local/share/icm/sync-state.json
      # before it does anything, and treats *any* failure to create that lock as
      # "another sync is already running" — including a missing parent dir. On a
      # fresh host the dir only appears once the icm CLI has run, so create it
      # here or the first timer runs fail.
      ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p /root/.local/share/icm";
      ExecStart = "${sync}/bin/icm-sync";
      EnvironmentFile = "/root/.config/icm-sync/env";
    };
  };

  systemd.timers.icm-sync = {
    description = "ICM memory sync every 10 minutes";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "10min";
      Persistent = true;
    };
  };
}

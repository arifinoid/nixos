# Agent CLIs + dotfiles for the VPS, mirroring the home-manager setup used on
# the laptop/WSL hosts. The VPS has no home-manager (see README), so the
# packages go to environment.systemPackages and the configs are installed into
# /root by an activation script, from the same repo sources the home modules
# use. Host-specific bits (the Windows-only pencil MCP, the npx-based rea
# wrapper) are rewritten for the VPS.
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
    # PATH, so it would shadow the declarative one below. It is the same version,
    # so drop it and let the Nix profile own the binary.
    if [ -e /root/.local/bin/rtk ] && [ ! -L /root/.local/bin/rtk ]; then
      rm -f /root/.local/bin/rtk
    fi

    # OpenCode: the repo config, minus the Windows-only pencil MCP.
    $JQ 'del(.mcp.pencil)' ${lib.escapeShellArg "${inputs.self}/.config/opencode/opencode.json"} > /root/.config/opencode/opencode.json.tmp
    mv /root/.config/opencode/opencode.json.tmp /root/.config/opencode/opencode.json

    cp -r ${lib.escapeShellArg "${inputs.self}/.config/opencode/plugins/."} /root/.config/opencode/plugins/
    rm -rf /root/.config/opencode/node_modules
    ln -sfn ${lib.escapeShellArg "${opencodePlugin}/lib/node_modules"} /root/.config/opencode/node_modules

    # omp: models as-is; the MCP file points rea at the store path and drops the
    # Windows-only pencil server.
    cp ${lib.escapeShellArg "${inputs.self}/.config/omp/agent/models.yml"} /root/.omp/agent/models.yml
    $JQ --arg rea ${lib.escapeShellArg "${npmCli.rea}/bin/rea"} '
      .mcpServers.rea.command = $rea | del(.mcpServers.pencil)
    ' ${lib.escapeShellArg "${inputs.self}/.config/omp/agent/mcp.json"} > /root/.omp/agent/mcp.json.tmp
    mv /root/.omp/agent/mcp.json.tmp /root/.omp/agent/mcp.json

    # ECC skills (same pinned set as the home-manager hosts).
    ${skillLinks}
  '';

  # Claude Code settings and the ICM sync client env are rendered by sops-nix
  # (see the templates below), so their secrets are injected without any
  # ordering dependency on the activation script above.
  sops.templates."/root/.claude/settings.json" = {
    name = "root/.claude/settings.json";
    path = "/root/.claude/settings.json";
    mode = "0600";
    owner = "root";
    group = "root";
    # The repo source carries a placeholder; sops-nix replaces it with the
    # longcat token (same trick as the nine-router templates in vps-secrets.nix).
    content =
      lib.replaceStrings
        [ "__LONGCAT_AUTH_TOKEN_FROM_SOPS__" ]
        [ config.sops.placeholder.longcat_api_key ]
        (builtins.readFile "${inputs.self}/.config/claude/settings.json");
  };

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

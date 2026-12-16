# Shared base for all NixOS hosts (bare metal + WSL).
{
  pkgs,
  inputs,
  ...
}:

let
  unstablePkgs = import inputs.nixpkgs-unstable {
    system = pkgs.stdenv.hostPlatform.system;
    config.allowUnfree = true;
  };
in
{
  imports = [
    inputs.sops.nixosModules.sops
  ];

  services.ollama = {
    enable = true;
    package = unstablePkgs.ollama;
    environmentVariables = {
      OLLAMA_KEEP_ALIVE = "30m";
      OLLAMA_MAX_LOADED_MODELS = "2";
      OLLAMA_NUM_PARALLEL = "1";
    };
  };

  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    trusted-users = [
      "root"
      "arifinoid"
    ];
    substituters = [
      "https://arifinoid-nix.cachix.org"
      "https://nix-community.cachix.org"
    ];
    trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "arifinoid-nix.cachix.org-1:nWkuaaSkZMWvDUE+eTMi6sVZOHZs1YpiQ55J60qcj0A="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    ];
  };
  nix.gc = {
    automatic = true;
    dates = "daily";
    options = "--delete-older-than 7d";
  };

  nixpkgs.config.allowUnfree = true;
  # lima via colima: this version is marked insecure in recent nixpkgs.
  # Remove this line once colima moves to a fixed lima.
  nixpkgs.config.permittedInsecurePackages = [
    "lima-1.0.7"
  ];
  nixpkgs.overlays = [
    inputs.rust-overlay.overlays.default
    # Colima/Lima writes GSSAPIAuthentication into its generated ssh_config,
    # but nixpkgs openssh is built without GSSAPI, so ssh aborts on the unknown
    # option. Use the GSSAPI-enabled build everywhere.
    (_final: prev: { openssh = prev.openssh_gssapi; })
  ];

  users.users.arifinoid = {
    isNormalUser = true;
    description = "Rohmad Arifin";
    shell = pkgs.zsh;
  };

  programs.fish.enable = true;
  programs.zsh.enable = true;

  environment.shells = with pkgs; [
    zsh
    fish
  ];

  sops = {
    defaultSopsFile = "${inputs.self}/secrets/secret.yaml";
    age.keyFile = "/var/lib/sops-nix/key.txt";
    package = inputs.sops.packages.${pkgs.stdenv.hostPlatform.system}.sops-install-secrets;
    secrets = {
      wakatime_api_key = {
        owner = "arifinoid";
        group = "users";
        mode = "0400";
      };
      longcat_api_key = {
        owner = "arifinoid";
        group = "users";
        mode = "0400";
      };
      longcat_api_key_2 = {
        owner = "arifinoid";
        group = "users";
        mode = "0400";
      };
      # ICM sync client (~/.config/icm-sync/env, written at activation).
      icm_sync_token = {
        owner = "arifinoid";
        group = "users";
        mode = "0400";
      };
      # 9router client key, used by hermes and by the opencode/omp
      # 100millionai provider (see modules/home/development.nix).
      nine_router_api_key = {
        owner = "arifinoid";
        group = "users";
        mode = "0400";
      };
      # Upstream 100millionai key, kept for the 9router provider
      # connection. opencode/omp use nine_router_api_key instead.
      "100millionai_api_key" = {
        owner = "arifinoid";
        group = "users";
        mode = "0400";
      };
    };
  };

  home-manager.useGlobalPkgs = true;
  home-manager.useUserPackages = true;
  home-manager.backupFileExtension = "backup";

  system.stateVersion = "25.05";
}

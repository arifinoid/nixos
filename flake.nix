{
  description = "NixOS flake of arifinoid";

  outputs =
    inputs:
    let
      flake = inputs.flake-parts.lib.mkFlake { inherit inputs; } {
        systems = [
          "aarch64-darwin"
          "aarch64-linux"
          "x86_64-linux"
        ];

        imports = [
          ./nix
        ];
      };
    in
    flake
    // {
      nix = {
        caches = [ "https://arifinoid-nix.cachix.org" ];
        extraTrustedPublicKeys = [
          "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
          "arifinoid-nix.cachix.org-1:nWkuaaSkZMWvDUE+eTMi6sVZOHZs1YpiQ55J60qcj0A="
        ];
      };
    };

  inputs = {
    nixpkgs-stable.url = "github:nixos/nixpkgs/release-25.05";
    nixpkgs.follows = "nixpkgs-stable";

    # Unstable: only for packages that are too old in 25.05
    # (currently claude-code & opencode). See development.nix.
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";

    rust-overlay.url = "github:oxalica/rust-overlay";
    rust-overlay.inputs.nixpkgs.follows = "nixpkgs";

    # Partitioning (disks), used by the vps host
    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";

    # utils
    flake-parts.url = "github:hercules-ci/flake-parts";

    # nixos wsl
    nixos-wsl.url = "github:nix-community/NixOS-WSL/main";

    # home manager
    home-manager.url = "github:nix-community/home-manager/release-25.05";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    # Secret Ops
    # (unstable) because its Go helper needs a toolchain >= 1.26.
    sops.url = "github:Mic92/sops-nix";

    # Ez
    ez-configs.url = "github:ehllie/ez-configs";
    ez-configs.inputs.nixpkgs.follows = "nixpkgs";
    ez-configs.inputs.flake-parts.follows = "flake-parts";

    # Nixvim
    nixvim = {
      url = "github:nix-community/nixvim";
    };

    # Browser
    zen-browser = {
      url = "github:MarceColl/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Herdr
    herdr.url = "github:herdrdev/herdr/v0.9.0";

    # Oh My Pi coding agent
    omp.url = "github:can1357/oh-my-pi";

    # Scholaris: the NixOS module lives in its own repo and is imported by the
    # vps host (nix/modules/nixos/vps-scholaris.nix). Pinned to the branch that
    # carries the module's first-boot fixes; move to `github:arifinoid/scholaris`
    # once that PR merges.
    scholaris = {
      url = "github:arifinoid/scholaris/fix/vps-deploy";
    };

    # ICM memory sync: canonical store on the VPS, client on every host.
    # Only needs nixpkgs, so it follows this flake's pin.
    icm-sync = {
      url = "github:arifinoid/icm-sync";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
}

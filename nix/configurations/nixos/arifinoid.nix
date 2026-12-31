{
  ezModules,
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
in
{
  imports = [
    ezModules.arifinoid-hardware
    ezModules.bun-overlay
    ezModules.common
  ];

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  networking.hostName = "arifinoid";

  networking.networkmanager.enable = true;

  security.pam.loginLimits = [
    {
      domain = "*";
      type = "soft";
      item = "nofile";
      value = "524288";
    }
    {
      domain = "*";
      type = "hard";
      item = "nofile";
      value = "524288";
    }
  ];

  services.openssh.enable = true;

  time.timeZone = "Asia/Jakarta";

  i18n.defaultLocale = "en_US.UTF-8";

  services.xserver.enable = true;

  # COSMIC desktop environment (try-out). Plasma 6 + SDDM kept commented so the
  # switch back is a one-line change; only one display manager can own the VT.
  services.displayManager.cosmic-greeter.enable = true;
  services.desktopManager.cosmic.enable = true;
  # services.displayManager.sddm.enable = true;
  # services.desktopManager.plasma6.enable = true;

  # The pinned stable nixpkgs only ships COSMIC 1.0.0-alpha.7; the overlay swaps
  # in the 1.11.0 package set from nixpkgs-unstable while the rest of the system
  # stays on stable. Host-local, so the VPS and WSL hosts are unaffected.
  nixpkgs.overlays = [
    (_final: _prev: {
      cosmic-comp = unstablePkgs.cosmic-comp;
      cosmic-session = unstablePkgs.cosmic-session;
      cosmic-settings = unstablePkgs.cosmic-settings;
      cosmic-settings-daemon = unstablePkgs.cosmic-settings-daemon;
      cosmic-applets = unstablePkgs.cosmic-applets;
      cosmic-app-library = unstablePkgs.cosmic-app-library;
      cosmic-applibrary = unstablePkgs.cosmic-app-library;
      cosmic-bg = unstablePkgs.cosmic-bg;
      cosmic-edit = unstablePkgs.cosmic-edit;
      cosmic-files = unstablePkgs.cosmic-files;
      cosmic-greeter = unstablePkgs.cosmic-greeter;
      cosmic-icons = unstablePkgs.cosmic-icons;
      cosmic-idle = unstablePkgs.cosmic-idle;
      cosmic-launcher = unstablePkgs.cosmic-launcher;
      cosmic-notifications = unstablePkgs.cosmic-notifications;
      cosmic-osd = unstablePkgs.cosmic-osd;
      cosmic-panel = unstablePkgs.cosmic-panel;
      cosmic-player = unstablePkgs.cosmic-player;
      cosmic-randr = unstablePkgs.cosmic-randr;
      cosmic-screenshot = unstablePkgs.cosmic-screenshot;
      cosmic-term = unstablePkgs.cosmic-term;
      cosmic-wallpapers = unstablePkgs.cosmic-wallpapers;
      cosmic-workspaces-epoch = unstablePkgs.cosmic-workspaces-epoch;
      xdg-desktop-portal-cosmic = unstablePkgs.xdg-desktop-portal-cosmic;
    })
  ];

  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };

  services.printing.enable = true;

  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  users.users.arifinoid.extraGroups = [
    "networkmanager"
    "wheel"
    "docker"
    # Strata's Intel Arc engine reaches the GPU through /dev/dri/renderD128.
    "render"
  ];
  users.users.arifinoid.packages = with pkgs; [
    kdePackages.kate
  ];

  environment.systemPackages = with pkgs; [
    vim
    wget
    git
    # Intel Arc A380 (Alchemist/i915) compute runtime for Strata's SYCL engine.
    # Strata's linux-x86_64-sycl package carries oneAPI's runtime but not the
    # GPU driver: it dlopen()s libze_loader.so.1 and lets Level Zero discover
    # libze_intel_gpu.so.1 (docs/INTEL_ARC.md). nixpkgs-unstable is used because
    # stable's level-zero/compute-runtime are too old to drive the A380.
    unstablePkgs.level-zero
    unstablePkgs.intel-compute-runtime
    # libstdc++/libgcc_s for the oneAPI libs the engine bundles next to itself.
    # Must be GCC 16 (GLIBCXX_3.4.35); stable's GCC 14 tops out at GLIBCXX_3.4.33.
    unstablePkgs.gcc.cc.lib
    # libOpenCL.so.1, dlopen()ed by the generic SYCL engine.
    ocl-icd
    # HEIC/HEIF support: Loupe views them via glycin + libheif, and
    # `heif-dec` comes from libheif.bin for quick conversions.
    # Loupe comes from unstable: the stable 48.1 build uses GTK 4.18.6, which
    # segfaults in linux_dmabuf_tranche_done when opening a Wayland display on
    # COSMIC. GTK 4.22 (Loupe 50.0) is unaffected.
    unstablePkgs.loupe
    libheif.bin
    kdePackages.partitionmanager
    code-cursor
    vscode
    nixd
    nix-search
    cachix
    fzf
    zoom-us
    # Vesktop ships Vencord built in. The discord package with withVencord
    # injects an asar patch that leaves a black window on COSMIC/Wayland.
    unstablePkgs.vesktop
    inputs.self.packages.${pkgs.system}.nvim
    inputs.self.packages.${pkgs.system}.nviv
    inputs.zen-browser.packages.${pkgs.system}.default
  ];
  # Strata's Terminal and its SYCL engine are foreign (non-Nix) binaries, which
  # NixOS otherwise refuses to run (stub-ld). nix-ld swaps /lib64/ld-linux-x86-64.so.2
  # for a shim that resolves libraries from NIX_LD / NIX_LD_LIBRARY_PATH.
  #
  # The Intel GPU libs come from nixpkgs-unstable, which builds against glibc 2.44
  # and GCC 16. nix-ld's defaults (stable glibc 2.40, GCC 14) are too old for them:
  # level-zero needs GLIBC_ABI_GNU2_TLS and the GPU driver needs GLIBCXX_3.4.35.
  # So the loader and libstdc++ are pinned to the unstable builds and prepended.
  # The engine's own bundled oneAPI libs resolve through its RUNPATH ($ORIGIN).
  programs.nix-ld.enable = true;
  # nix-ld 2.0.4 (stable) maps a PT_LOAD segment's anonymous .bss at the wrong
  # address, so ld.so's _dl_rtld_map lands somewhere it does not expect and the
  # process segfaults. nix-ld 2.0.6 fixed it ("Fix segment-relative BSS mapping"),
  # which is what makes a glibc 2.44 loader work at all. nixpkgs-unstable carries
  # 2.0.6; stable still carries 2.0.4.
  programs.nix-ld.package = unstablePkgs.nix-ld;
  programs.nix-ld.libraries = lib.mkAfter [
    unstablePkgs.level-zero
    unstablePkgs.intel-compute-runtime
    pkgs.ocl-icd
    unstablePkgs.gcc.cc.lib
  ];
  environment.sessionVariables.NIX_LD = lib.mkForce "${unstablePkgs.glibc}/lib/ld-linux-x86-64.so.2";
  environment.sessionVariables.NIX_LD_LIBRARY_PATH = lib.mkForce "${unstablePkgs.glibc}/lib:${unstablePkgs.gcc.cc.lib}/lib:/run/current-system/sw/share/nix-ld/lib";

  environment.variables = {
    MESA_SHADER_CACHE_DIR = "$HOME/.cache/mesa_shader_cache";
  };

  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true;
    dedicatedServer.openFirewall = true;
    localNetworkGameTransfers.openFirewall = true;
    package = pkgs.steam.override {
      extraPkgs = pkgs: [
        pkgs.vulkan-tools
        pkgs.mesa
      ];
    };
  };

  services.blueman.enable = true;

  xdg.portal.enable = true;
  xdg.icons.enable = true;
  xdg.menus.enable = true;
  xdg.sounds.enable = true;

  # shared-mime-info maps .heic to image/heif (image/heic is an alias), so both
  # need an explicit handler; Loupe is not picked automatically otherwise.
  xdg.mime.defaultApplications = {
    "image/heic" = "org.gnome.Loupe.desktop";
    "image/heif" = "org.gnome.Loupe.desktop";
  };

}

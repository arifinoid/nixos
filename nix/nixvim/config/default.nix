{ lib, aiEnable, ... }:
{
  imports = [
    ./autocmd.nix
    ./dashboard.nix
    ./editor
    ./globals.nix
    ./java.nix
    ./keys.nix
    ./lsp.nix
    ./navigations.nix
  ]
  ++ lib.optional aiEnable ./ai;
}

# @opencode/plugin — the SDK imported by the OpenCode plugins in
# .config/opencode/plugins. It is not in nixpkgs, so pin it like the CLIs in
# npm-cli.nix: npm tarball + package-lock.json in ./locks, everything lands in
# /nix/store and the plugins resolve it offline.
#
# To bump a version:
#   1. Extract the tarball, then `npm install --package-lock-only --omit=dev
#      --ignore-scripts` inside it and overwrite ./locks/opencode-plugin-lock.json.
#   2. Set src.hash & npmDepsHash to lib.fakeHash, run `nix build`, copy the
#      "got:" hash that appears into each field, rebuild.
{
  lib,
  pkgs,
}:

pkgs.buildNpmPackage {
  pname = "opencode-plugin";
  version = "2.2.3";
  src = pkgs.fetchurl {
    url = "https://registry.npmjs.org/@opencode/plugin/-/plugin-2.2.3.tgz";
    hash = "sha256-DIlDQcjhyhYSmiw10OkFyyWItoIghf8c79LL0LMmOoU=";
  };
  postPatch = "cp ${./locks/opencode-plugin-lock.json} package-lock.json";
  npmDepsHash = "sha256-u0sxzmfyck+3FCc7JryiNrDnGf74NflAiv3FvgzqGrw=";
  dontNpmBuild = true;
  strictDeps = true;
  allowSubstitutes = true;
  meta = {
    description = "@opencode/plugin SDK used by the OpenCode plugins";
    license = lib.licenses.mit;
    platforms = lib.platforms.all;
  };
}

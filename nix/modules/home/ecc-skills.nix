# ECC skills as plain Agent Skills, shared by Claude Code, OpenCode, OMP, etc.
#
# The ECC CLI/plugin path is brittle here: `ecc setup` wants to rewrite
# ~/.claude/settings.json (a read-only Home Manager symlink) and fails with
# "Could not verify ecc@ecc as enabled only at user scope". Instead, pin the
# upstream repo and link ECC's curated cross-harness skill set directly into the
# shared skill directories. The pinned repo + skill list live in
# nix/packages/ecc-skills.nix so the VPS links the exact same set.
#
# Discovery:
#   ~/.agents/skills  -> OpenCode, OMP, Codex/Copilot-compatible harnesses
#   ~/.claude/skills  -> Claude Code (also read by OMP/OpenCode as compat)
#
# Upstream recommends exactly this for manual installs: `.agents/skills/*` plus
# `skills/search-first` (see ECC README, "Manual install"). The remaining skills
# in `skills/` are intentionally not linked; they are harness-specific or depend
# on ECC's runtime/agents.
{
  lib,
  pkgs,
  inputs,
  ...
}:

let
  ecc = pkgs.callPackage "${inputs.self}/nix/packages/ecc-skills.nix" { };
in
{
  home.file =
    lib.mapAttrs' (name: value: lib.nameValuePair ".agents/skills/${name}" value) ecc.skillLinks
    // lib.mapAttrs' (name: value: lib.nameValuePair ".claude/skills/${name}" value) ecc.skillLinks;
}

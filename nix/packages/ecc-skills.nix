# The ECC skill set shared by every agent host.
#
# The upstream repo is pinned and the skill directories are listed explicitly
# (no readDir on a fetch derivation, so evaluation stays IFD-free). Both the
# home-manager module (laptop/WSL) and the VPS agent module link the same
# directories, so a skill added here shows up on every host.
{
  lib,
  pkgs,
}:

let
  eccSrc = pkgs.fetchFromGitHub {
    owner = "affaan-m";
    repo = "ECC";
    rev = "90606c8315ee09cafc303515c5f33024db6b9882"; # v2.2.3
    hash = "sha256-ps8WhgXaIJMQLRwa8JgbgjAntdTWIMF3j1hpU/RKb0E=";
  };

  # Mirrors `${eccSrc}/.agents/skills` at the pinned rev. Kept explicit to avoid
  # IFD (readDir on a fetch derivation) during evaluation.
  coreSkillNames = [
    "agent-introspection-debugging"
    "agent-sort"
    "api-design"
    "article-writing"
    "backend-patterns"
    "benchmark-methodology"
    "brand-discovery"
    "brand-voice"
    "bun-runtime"
    "change-impact"
    "coding-standards"
    "competitive-platform-analysis"
    "competitive-report-structure"
    "content-engine"
    "context-and-decisions"
    "crosspost"
    "deep-research"
    "dmux-workflows"
    "docs-governance"
    "documentation-lookup"
    "e2e-testing"
    "ecc-conventions"
    "eval-harness"
    "exa-search"
    "fal-ai-media"
    "frontend-patterns"
    "frontend-slides"
    "investor-materials"
    "investor-outreach"
    "market-research"
    "mcp-dependency-review"
    "mcp-server-patterns"
    "mle-workflow"
    "module-regression"
    "nextjs-turbopack"
    "plan-canvas"
    "product-capability"
    "security-review"
    "skill-host-compat"
    "strategic-compact"
    "tdd-workflow"
    "test-collaboration"
    "unified-memory"
    "verification-loop"
    "video-editing"
    "x-api"
  ];
in
{
  inherit eccSrc coreSkillNames;

  skillLinks =
    lib.genAttrs coreSkillNames (name: {
      source = "${eccSrc}/.agents/skills/${name}";
    })
    // {
      search-first.source = "${eccSrc}/skills/search-first";
    };
}

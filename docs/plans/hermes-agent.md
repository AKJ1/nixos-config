# Hermes Agent — Jailed Home Manager Module

**Goal:** Add Hermes (`numtide/llm-agents.nix`) to the repo as a generic, importable
Home Manager module, run sandboxed with bubblewrap via `andersonjoseph/jailed-agents`,
using the upstream **default package (all extras)** — no `extras` override.

**Status:** plan only — nothing implemented yet.

## Settled decisions

| Decision | Choice |
|----------|--------|
| Module shape | Generic directory module `modules/home/hermes-agent/`, imported from `modules/home/default.nix`, enabled per host |
| Package | Upstream default `hermes-agent` with all 16 default extras (includes `messaging`, `mcp`, `acp`, the search set `exa`/`firecrawl`/`parallel-web`/`ddgs`, and `voice`/`edge-tts`/`tts-premium`) |
| Sandboxing | `jailed-agents.lib.<system>.makeJailedHermesAgent { }` (bubblewrap: network + time-zone, cwd mounted rw, `~/.hermes` rw) |
| Flake inputs | One new input: `jailed-agents`, **no `follows`** — keeps jailed-agents' own nixpkgs/llm-agents pins so the numtide binary cache hits instead of local rebuilds |
| Binary cache | Add `https://cache.numtide.com` substituter to `modules/core/system.nix` |

## Verified facts (checked 2026-12-10 against upstream `main`)

- `jailed-agents` main = `ec574ea42dd347ced55b1097329a63ebe53223e2` (2026-12-08).
  Its inputs: `jail-nix` (sourcehut:~alexdavid/jail.nix), `llm-agents` (pinned at
  `658b3c0a0f2b76e860dd2ba1c5ee6bd5798279c9`), `flake-utils`, `nixpkgs` (unstable).
- jailed-agents uses `flake-utils.eachDefaultSystem`, which **nests outputs per
  system**: access via `inputs.jailed-agents.lib.${pkgs.system}.makeJailedHermesAgent`
  or `inputs.jailed-agents.packages.${pkgs.system}.jailed-hermes-agent`.
  `inputs.jailed-agents.lib.makeJailedHermesAgent` does *not* exist (`lib` is a
  system-keyed attrset, not a function).
- `makeJailedHermesAgent` = `makePreconfiguredAgent { defaultName = "jailed-hermes-agent";
  defaultPkg = llm-agents.packages.${system}.hermes-agent; configPaths = [ "~/.hermes" ]; }`.
- The hermes-agent package: `extras ? null` → `defaultExtras` = all 16
  (`anthropic, mistral, bedrock, mcp, acp, exa, firecrawl, parallel-web, ddgs, fal,
  edge-tts, tts-premium, voice, messaging, matrix, modal`). The requested set
  (messaging, mcp, acp, all search, local voice) is a strict subset → leave default.
- `meta.mainProgram = "hermes"`, and jail.nix execs `lib.getExe pkg` — so the jailed
  binary `jailed-hermes-agent` runs the `hermes` CLI. The `hermes-acp` /
  `hermes-agent` entry points are **not** exposed through the jail wrapper
  (mainProgram is hardcoded); fine for interactive use.
- The package sets `HERMES_DISABLE_LAZY_INSTALLS=1` → extras are pre-installed in the
  closure; anything missing warns-and-disables at runtime instead of trying to pip
  install inside the jail.
- Default closure ≈ 700 MB — downloaded from `cache.numtide.com`, not built locally.
  Changing `extras` later would only rebuild the python env merge + wrappers (cheap).
- numtide cache key (same as jailed-agents' own `nixConfig`):
  `niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g=`
- `inputs` is already available to home-manager modules via `extraSpecialArgs`
  (`modules/core/user.nix`).

## Tasks

- [ ] **1. `flake.nix`** — add one input (near `herdr`, with the other agent-ish inputs):

  ```nix
  # Hermes agent (numtide/llm-agents.nix) + bubblewrap jail (jailed-agents).
  # No `follows`: keeps jailed-agents' own nixpkgs/llm-agents pins so the
  # numtide binary cache hits instead of rebuilding the Python closure.
  jailed-agents.url = "github:andersonjoseph/jailed-agents/ec574ea42dd347ced55b1097329a63ebe53223e2";
  ```

- [ ] **2. `modules/core/system.nix`** — extend `nix.settings`:

  ```nix
  substituters = [
    # ... existing ...
    "https://cache.numtide.com"
  ];
  trusted-public-keys = [
    # ... existing ...
    "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
  ];
  ```

  Decide whether `modules/server/system.nix` (InferenceBox, `server` user) gets the
  same two entries — see open questions.

- [ ] **3. `modules/home/hermes-agent/default.nix`** — new module:

  ```nix
  { config, lib, pkgs, inputs, ... }:
  let
    cfg = config.hermesAgent;
  in
  {
    options.hermesAgent = {
      enable = lib.mkEnableOption "Hermes agent, sandboxed with bubblewrap (jailed-agents)";

      package = lib.mkOption {
        type = lib.types.package;
        default = inputs.jailed-agents.lib.${pkgs.system}.makeJailedHermesAgent { };
        defaultText = lib.literalExpression "inputs.jailed-agents.lib.${pkgs.system}.makeJailedHermesAgent { }";
        description = ''
          The jailed hermes-agent package. Provides `jailed-hermes-agent`, which
          runs the `hermes` CLI inside a bubblewrap sandbox with network access,
          the cwd mounted read-write, and `~/.hermes` read-write. Override to
          adjust the jail, e.g.
          `inputs.jailed-agents.lib.${pkgs.system}.makeJailedHermesAgent { fwdEnv = [ "HERMES_API_KEY" ]; }`.
        '';
      };
    };

    config = lib.mkIf cfg.enable {
      home.packages = [ cfg.package ];
    };
  }
  ```

- [ ] **4. `modules/home/default.nix`** — add import (alphabetical, between `./gtk.nix`
  and `./kitty.nix`):

  ```nix
  ./hermes-agent # Hermes agent, jailed (bubblewrap)
  ```

- [ ] **5. Enable per host** — set `hermesAgent.enable = true;` in the relevant
  `modules/home/default.<host>.nix` (see open questions).

- [ ] **6. Verify**:

  ```bash
  git add modules/home/hermes-agent/default.nix docs/plans/hermes-agent.md flake.nix modules/core/system.nix
  nix fmt
  nix build ".#nixosConfigurations.<Host>.config.system.build.toplevel"          # local host
  nix eval ".#nixosConfigurations.<ForeignHost>.config.system.build.toplevel" --raw 2>&1 | head -5
  ```

  Runtime smoke test on the target host after rebuild: `jailed-hermes-agent --version`
  (the package build itself runs this check, so it should pass), then configure a
  provider in `~/.hermes`.

## Security notes

- **Never put secrets in the module's `env`** — jail `env` values are baked into the
  wrapper script in the nix store (world-readable). Use `~/.hermes` config (rw inside
  the jail) or `fwdEnv` to pass through env vars from the user session.
- Keep `enableNix = false` (the default): `true` binds the nix daemon socket into the
  jail, which defeats the sandbox for an agent that can run arbitrary commands.
- The jail has network access (required for LLM APIs) and cwd mounted rw; `~/.hermes`
  is the only extra writable dir by default.
- First build pulls ~700 MB from cache.numtide.com; make sure the substituter is in
  place *before* rebuilding, or it compiles locally for hours.

## Out of scope (future work)

- Slimming `extras`: would need a separate `llm-agents` input (no `follows`) plus
  `pkg = inputs.llm-agents.packages.${pkgs.system}.hermes-agent.override { extras = [ ... ]; }`.
  Not needed since the default set is what we want.
- Exposing `hermes-acp` / `hermes-agent` entry points inside the jail.
- Declarative `~/.hermes` config management (sops, etc.).

## Open questions

1. **Which hosts enable it?** Candidates with per-host home files: `AbsoluteCinema`,
   `PrimeIncarnon`, `p1g7`, `xps9340`, `z13` (and `InferenceBox` for user `server`,
   which would need the module wired into that host's home config instead).
2. **`modules/server/system.nix`:** add the numtide cache there too? Only required if
   InferenceBox enables the module; harmless to add regardless.
3. **Pinning:** pin `jailed-agents` to a rev (recommended — matches repo discipline,
   e.g. nixpkgs/orca-pkgs) or track `main` (like `niri`/`noctalia`)? It auto-updates
   its llm-agents pin via bot PRs, so tracking main = frequent rev churn.

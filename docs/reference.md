# Reference

Flags, environment variables and scripts.

## Flags reference

Every flag of the kit's scripts. Run any of them with `--help` for the same text. `tlk <action>` is the same as `talaka/kit.sh <action>`, and everything after the action goes to its tool.

### `init.sh`

`talaka/shared/lifecycle/tools/init.sh [FLAGS]` — run from the project root.

| Flag | Effect |
|------|--------|
| `--non-interactive`, `-n`, `--yes`, `-y` | Agent / CI mode: no prompts, defaults accepted, existing files skipped. (The `[AGENT ACTION REQUIRED]` next action prints in every mode — see [setup](setup.md#the-next-action).) |
| `--strict` | Exit 4 when a next action is left (the install still happens). For CI, where no agent reads the prompt. `update.sh` forwards it. |
| `--skip`, `--skip-all` | Skip every existing kit-managed path without prompting (automatic when stdin is not a TTY). |
| `--force`, `--overwrite-all` | Overwrite every existing kit-managed path without prompting, including `PROJECT.md` (reset from the template). |
| `--with-autoresearch` | Set up AutoResearch (eval set, `program.md`, the Veles ratchet); an initialised one is always refreshed. |
| `--no-autoresearch` | Skip AutoResearch even if it is initialised. |
| `--no-metrics` | Turn off measured cost, estimates and receipts: removes the unedited tools in `.tlk/autoresearch/tools/` and remembers the choice (`METRICS=off` in `.tlk/.talaka.cfg`). Ignored while AutoResearch is set up. |
| `--with-metrics` | Turn them back on. Without either flag they are installed whenever `jq` is present. |
| `--with-hook` | Install the Claude Code Stop hook that runs memory promote + rollover (opt-in). |
| `--no-hook` | Don't install it, and don't ask. |
| `--no-statusline` | Don't install the pipeline-aware statusline. |
| `--no-output-style` | Don't set `outputStyle` to `Concise`. |
| `--no-env` | Don't add the `TALAKA_*` settings to `settings.local.json` → `env`. |
| `--no-cli` | Don't install the `tlk` launcher. |
| `--no-path` | Windows: install `tlk.cmd` but leave the user `PATH` alone. |
| `--sync=personal\|project\|off` | Sync the artefacts dir between your devices; `off` also stops the automatic set-up. |
| `--sync-remote=URL` | The repo for `--sync=personal`. |
| `--sync-branch=NAME` | Override the sync branch name. |
| `--artefacts-dir=NAME` | Keep all kit state in `NAME/` instead of `.tlk/` (relative path inside the project; refused when state already lives elsewhere). Needs `jq`. |
| `--tune` | After the install, probe the project and write `PROJECT_PROFILE.md`. |
| `--no-tune` | Skip the probe (default). |
| `--help`, `-h` | Show the help and exit. |

`--ide=*` was removed and exits 2.

### `update.sh`

`talaka/shared/lifecycle/tools/update.sh [--no-pull] [INIT_FLAGS…]`

| Flag | Effect |
|------|--------|
| `--no-pull` | Skip `git submodule update --remote`; only re-run `init.sh` (the submodule is already updated). |
| `--resolve` | Update nothing: settle the kit updates that met your local edits, one by one. `--list`, `--diff PATH`, `--ours PATH`, `--theirs PATH` do it without questions. Exits 1 while something still waits. |
| anything else | Passed to `init.sh` unchanged (`--skip`, `--non-interactive`, `--with-hook`, …). |

### `teardown.sh`

`talaka/shared/lifecycle/tools/teardown.sh [FLAGS]`

| Flag | Effect |
|------|--------|
| `--full-clean` | Also remove `PROJECT.md`, `.talaka.cfg`, `scratch/` and `dashboard/`, and the artefacts dir when nothing of yours remains. |
| `--remove-submodule` | Also `git submodule deinit` and remove the kit submodule. |
| `--yes`, `-y` | Auto-confirm prompts. |
| `--dry-run` | Show what would be removed; remove nothing. |

### `doctor.sh`

`talaka/shared/lifecycle/tools/doctor.sh [--strict]` · `doctor.sh --install [TOOL…] [FLAGS]`

| Flag | Effect |
|------|--------|
| `--strict` | Exit 1 when a recommended tool (jq) is missing, not only a required one. |
| `--install [TOOL…]` | Install missing tools — default: the missing recommended ones; installable: `jq`, `python3`, `gh`, `bash`. Never prompts for a password. |
| `--allow-download` | With `--install`: fall back to downloading jq's official binary (SHA-256 pinned) into a user bin dir. Only jq. |
| `--dry-run` | Print the commands `--install` would run; run none. |

Exit codes: `0` ok · `1` a required (or, with `--strict`, recommended) tool is missing · `2` bad usage · `4` `--install` could not install something (the output says what to run).

### `install-cli.sh`, `install-env.sh`, `install-output-style.sh`

| Script | Flag | Effect |
|--------|------|--------|
| `install-cli.sh` | *(none)* | Install or refresh the `tlk` launcher (idempotent). |
| | `--remove` | Delete it (only a launcher that is ours); on Windows also the `PATH` entry the script added. |
| | `--status` | Exit 0 when an up-to-date launcher is installed, 1 otherwise. |
| | `--no-path` | Windows: don't touch the user `PATH`. |
| | `--dry-run` | Say what would change; change nothing. |
| `install-env.sh` | `--remove` | Delete the kit's `TALAKA_*` keys from `settings.local.json` → `env`. |
| | `--dry-run` | Print what would change; write nothing. |
| `install-output-style.sh` | `--force` | Overwrite an `outputStyle` set to something else. |
| | `--remove` | Delete the key, only when it is still `Concise`. |
| | `--dry-run` | Print what would change; write nothing. |

### `sync.sh` (`tlk sync`)

| Command / flag | Effect |
|----------------|--------|
| *(no command)* | Sync now when on; otherwise the setup wizard (TTY) or the status (no TTY). |
| `status [--fetch]` | Where it syncs to, where the settings came from, commits ahead/behind; `--fetch` asks the remote first. |
| `enable [OPTIONS]` | Turn it on, asking only what it cannot work out. |
| `run [--quiet] [--allow-secrets]` | Commit, pull, push. |
| `resolve --ours\|--theirs\|--manual` | Finish a sync that hit a conflict. |
| `continue` | After `--manual`: commit the merged files and push. |
| `disable [--purge]` | Stop syncing; files stay. `--purge` also drops `.tlk/.git`; the remote is untouched. |
| `hooks [--remove]` | (Re)install or remove the Claude Code hooks. |
| `hook start\|stop\|end` | What the hooks run (quiet, never fail). |
| `auto [INIT FLAGS]` | What `init.sh` runs: connect or refresh, no questions unless `--first-install` on a TTY. |

### `spec-candidates.sh`

`shared/project/tools/spec-candidates.sh <feature> [--last N] [--tsv]` lists up to five open or recently archived specs that share code spans, paths or words with this one. `/requirements-eliciting` runs it when a spec is ready and reads those specs for the same entity under a different rule; collisions become open questions in the spec. It only gathers candidates and never blocks.

### `trace.sh` (`tlk trace`)

`shared/project/tools/trace.sh <feature> [--tsv]` checks a feature's acceptance criteria against its tests. `<feature>` is the feature's folder, its slug, or the end of its slug.

- It reads the criteria from the *Acceptance Criteria* list in `spec.md`. A criterion opens with its id (`AC3: …`, `AC-E11-04: …`). Criteria without an id are numbered by position, with a warning.
- It reads the AC-to-test map from `tech-plan.md`: the table under an *AC-to-test* or *traceability* heading. Each row names its criterion by id. The status is `written`, `pending` or `manual (UAT)`.
- For each `written` row, it checks that the file exists and that every part of the test name (`describe > it`) appears in it.

A criterion counts as covered when at least one of its rows checks out. It counts as manual when its rows say `manual (UAT)`. Otherwise it is uncovered: missing from the map, still `pending`, or pointing at a test that does not exist. Map rows that name no criterion in the spec get a warning.

Exit codes: `0` when every criterion is covered or manual; `1` when any is uncovered or there is no map; `2` for bad arguments or a spec with no criteria. architecture-planning runs this before it returns. Bagnik's test gate fails on a non-zero exit.

### `lessons.sh` (`tlk lessons`)

`shared/learning/tools/lessons.sh` carries lessons between your own projects, through `~/.config/talaka/lessons.md`.

| Command | Effect |
|------|--------|
| *(none)*, `list` | Your lessons, which of them this project has, and which fit its stack. |
| `candidates` | This project's curated patterns, anti-patterns, tools and libraries you have not shared. |
| `share <mem_id>…` | Copy these into your lessons. One that supersedes a lesson of yours replaces it. |
| `take <mem_id>… \| --stack \| --all` | Bring lessons into this project's curated memory with `confidence: low`. `--stack` takes those about something named in `PROJECT_PROFILE.md` or in *Tech stack* in `PROJECT.md`. |
| `drop <mem_id>…` | Remove from your lessons. Projects keep what they took. |

Exit codes: `0` ok; `1` an id was not found, or could not be shared or taken; `2` bad arguments.

### `config.sh` (`tlk config`)

`shared/config/tools/config.sh` reads and writes every setting through the registry, `shared/config/parameters.tsv`. Each value is written where it is read, so the files stay as they are; this command is the one way in.

| Command | Effect |
|------|--------|
| `[list] [--all] [--changed]` | Every setting you can change: its value here and where that value comes from (the default, a file, or an export in this shell). `--all` also lists command-line defaults and values fixed in the kit. `--changed` lists only settings that differ from the default. |
| `get <name>` | The value in effect, on a line by itself. |
| `show <name>` | The value and its source, the default, the unit, where it is set, what reads it, what it does, and how to change it. |
| `set <name> <value>` | Checks the value against the registry's unit, then writes it: one key in `.claude/settings.local.json` → `env` (needs `jq`), the setting's one line in `PROJECT.md`, or the `λ` line in `program.md`. Nothing else in the file changes, including a note after the value. Exits 3 for a setting that cannot be written from here (an install-time export, a command-line flag, a value fixed in the kit) and says how to change it. |
| `unset <name>` | Back to the default: removes the env key, or puts the template's line back in `PROJECT.md`. |

`<name>` can be the registry's name (`TALAKA_WATCH_INTERVAL`, `"Judge samples"`, `λ`) or a looser spelling: any case, `-` or `_` instead of spaces, no `TALAKA_` prefix, a unique prefix (`watch-interval`, `judge-samples`, `lambda`). Token prices are a table, so they keep their own command: `tlk price`.

If an environment setting is set in more than one place, an `export` in your shell wins for whatever runs in that shell. Otherwise `settings.local.json` wins over `settings.json`, which is the team's file. Agents and hooks get the value from the files. `tlk config` shows which value applies, and warns when an export hides the file's value.

`enable` options: `--mode=personal|project`, `--remote=URL`, `--create-remote[=NAME]` (create a private repo with `gh`; default `talaka-state`), `--branch=NAME`, `--global` (remember mode/remote in `git config --global`), `--no-auto` (no hooks), `--allow-secrets` (push even if something looks like a token), `--yes`, `-y`.

### `kit.sh` (`tlk`)

| Flag | Effect |
|------|--------|
| `<action> [args…]` | Run one action and exit; the args go to its tool. |
| `--non-interactive`, `-n` | Forwarded to `init`; implied when stdin is not a TTY. |
| `--list-json` | Dump the action registry as JSON. |
| `--help`, `-h` | Print the full reference. |

## Environment variables

Kit settings that are read from the environment carry a `TALAKA_` prefix. Agents run kit scripts in **separate shell calls**, so an `export` in one call is gone by the next. Set them in the `"env"` block of `.claude/settings.local.json` (or, team-wide, `.claude/settings.json`); Claude Code passes that block to every command it runs. `tlk config set <name> <value>` writes it for you. `tlk watch` and `tlk sync` read the same block when you run them from a terminal, so you get the same value an agent gets unless your shell exports another one. `init.sh` writes the first group there with its defaults, so you can edit the value in place:

```json
{
  "env": {
    "TALAKA_MEMORY_PROMOTE_INTERVAL": "900",
    "TALAKA_METRICS_MAX_RUN": "86400"
  }
}
```

Names carry no unit suffix: **every duration is in seconds**, and each value's unit is stated below. Values in `"env"` are written as strings (`"900"`).

**Written into `settings.local.json` by `init.sh`** — they change what agents' tool calls do:

| Variable | Default | Read by | Effect |
|---|---|---|---|
| `TALAKA_MEMORY_PROMOTE_INTERVAL` | `900` s | `memory/tools/log.sh` | Seconds between `promote.sh` runs triggered by medium/low-confidence memory writes. High-confidence writes always promote at once. `0` promotes on every write (slow on Git Bash). |
| `TALAKA_METRICS_MAX_RUN` | `86400` s (24 h) | `.tlk/autoresearch/tools/record-metrics.sh` | Longest plausible worker run, in seconds. A `--since` older than this, or a `--wall-ms` above it, is recorded as `null` rather than as a measurement. |

**Documented only — not written by `init.sh`:**

| Variable | Default | Read by | Effect |
|---|---|---|---|
| `TALAKA_COST_PER_TOKEN` | unset | `record-metrics.sh` | Flat $/token for rows passed `--tokens` without a measurement. Unset on purpose: an invented rate makes an unmeasured row look priced. Measured rows are priced from `pricing.json` and ignore it. |
| `TALAKA_COST_PER_MIN` | `0` | `record-metrics.sh` | $/minute of wall clock added to `cost_usd`. The API bills tokens, not time — set it only if your team really prices agent minutes. |
| `TALAKA_NOTIFY` | `off` | `shared/notify/tools/notify.sh`, run by the memory Stop hook | `desktop` notifies you (osascript, notify-send, a Windows balloon; else the terminal bell) when a feature stops for you, once per stop, with the reason and a dashboard link; `bell` only rings. `notify.sh test` checks the channel. |
| `TALAKA_NOTIFY_CMD` | unset | `shared/notify/tools/notify.sh` | Your own command, run as `<cmd> "<title>" "<message>" "<link>"` instead of the desktop channel — a one-line script can push to your phone. The kit itself makes no network call. |
| `TALAKA_WATCH_INTERVAL` | `3` | `feature-status.sh --watch` (`tlk watch`) | Seconds between redraws. `--interval N` overrides it for one run. |
| `TALAKA_WIKI_DIR` | `wiki` | `knowledge-curating/new-wiki.sh` | Where the committed knowledge wiki lives, relative to the project root. |
| `TALAKA_ISSUES_REPO` | `bthos/talaka` | `shared/feedback/tools/kit-issue.sh` | Repository field reports are filed on — point it at your fork. |
| `TALAKA_PROMPT_TIMEOUT` | `15` s | `shared/lifecycle/tools/init.sh` | Seconds `init.sh` waits for an answer at its interactive prompts. Set it in your terminal, not `settings.json`. |
| `TALAKA_UPDATE_TIMEOUT` | `120` s | `shared/lifecycle/tools/update.sh` | Without a terminal (agent, CI), `tlk update` stops with exit code 124 when it prints nothing for this long. `0` = no limit. |
| `TALAKA_BIN_DIR` | `~/.local/bin` (`~/bin` on Windows) | `doctor.sh`, `install-cli.sh` | Where `doctor.sh --install --allow-download` puts the downloaded jq binary, and where `init.sh` installs `tlk`. By default it uses the first of `~/.local/bin` and `~/bin` that is already on `PATH`. |
| `TALAKA_CLI_NAME` | `tlk` | `shared/lifecycle/tools/install-cli.sh` | Name the launcher is installed under. |
| `TALAKA_KIT` | unset | the `tlk` launcher | Kit directory to use instead of looking for one from the current folder upwards. |
| `TALAKA_SYNC` | unset | `shared/sync/tools/sync.sh` | `personal`, `project` or `off`: overrides `git config talaka.sync.mode`. `off` also stops `init.sh` from setting sync up. An export, or `settings.local.json` → `env`. |
| `TALAKA_SYNC_REMOTE` | unset | `shared/sync/tools/sync.sh` | The repo for personal-mode sync; overrides `git config talaka.sync.remote`. An export, or `settings.local.json` → `env`. |
| `TALAKA_SYNC_USER_LAYER` | `on` | `shared/sync/tools/sync.sh` | `off` keeps your settings for every project (`~/.config/talaka`) out of sync. |
| `TALAKA_SYNC_PUSH_INTERVAL` | `600` s | `shared/sync/tools/sync.sh` | Least time between pushes from the Stop hook; in between, turns only commit locally. The session-end hook always pushes. |
| `TALAKA_JQ_BASE_URL` | jq's GitHub releases | `shared/lifecycle/tools/doctor.sh` | A mirror for that download. The SHA-256 pinned in the kit is checked whatever the source. |

Every one of these, plus `PROJECT.md`'s fields and the kit's fixed thresholds, is listed in `shared/config/parameters.tsv`. `tlk config` and the dashboard's **Settings** view show each one with its current value. `PACE_SNAPSHOT_REFRESH` (`30` s, `statusline/tools/pace.sh`) sets how often the statusline rewrites `.tlk/usage.env` when nothing changed.

`COST_PER_TOKEN`, `COST_PER_MIN` and `BELUN_WIKI_DIR` are the pre-prefix names and are still honoured. Two related knobs are **not** environment variables: the ratchet's cost weight λ lives in `.tlk/autoresearch/program.md` (`λ = 0.3`), and `ARTEFACTS_DIR` (default `.tlk`) relocates the whole artefacts tree for every kit script.

## Scripts

Each skill bundles its own script. Shared scripts live under `talaka/shared/<category>/tools/`, and component scripts under their component (e.g. `talaka/memory/tools/`, `talaka/statusline/tools/`). Run them from the **project root** so paths like `.tlk/PROJECT.md` resolve correctly.

### Skill scripts (bundled, copied into `.claude/skills/` by `init.sh`)

| Script | Invoked by | What it does |
|--------|-----------|--------------|
| `.claude/skills/requirements-eliciting/new-feature.sh <slug>` | requirements-eliciting | Creates `.tlk/features/YYYY-MM-DD-<slug>/` with `spec.md` skeleton and `handoff-log.md` |
| `.claude/skills/architecture-planning/check-coverage.sh [feature-path]` | architecture-planning | Runs test command, prints results, appends a progress entry (exit code + summary) to `handoff-log.md` |
| `.claude/skills/bugs-diagnosing/new-investigation.sh <slug>` | bugs-diagnosing | Creates `.tlk/debug/YYYY-MM-DD-<slug>/` with `hypothesis.md`, `instrumentation-log.md`, `findings.md`, `handoff-log.md` skeletons. Probe snippets live under `.claude/skills/bugs-diagnosing/templates/probes/`. |
| `.claude/skills/knowledge-curating/new-wiki.sh` | knowledge-curating | Bootstraps `wiki/` at the project root (`SCHEMA.md`, `index.md`, `log.md`, `pages/`, `sources/`). The wiki is committed knowledge — it lives outside the git-ignored `.tlk/` tree on purpose (override with `TALAKA_WIKI_DIR`). |
| `.claude/skills/cli-designing/new-cli.sh <api-slug>` | cli-designing | Creates `.tlk/features/YYYY-MM-DD-cli-<slug>/` with `research-brief.md`, `design.md`, `scorecard.md` (the ≥85/100 QA contract Bagnik gates on), and `handoff-log.md` |
| `.claude/skills/codebase-mapping/new-map.sh <slug>` | codebase-mapping | Creates `.tlk/maps/YYYY-MM-DD-<slug>/` with `map.md`, `open-questions.md`, `handoff-log.md` skeletons |
| `.claude/skills/storybook-generating/stories-coverage.sh [--missing] [dir…]` | storybook-generating | Lists candidate React components under the source roots (default `src`) as `covered` / `missing` a `*.stories.*`, then `COMPONENTS= COVERED= MISSING=` |
| `.claude/skills/storybook-generating/check-index.sh [storybook-static]` | storybook-generating | Reads the built Storybook's `index.json`, counts stories per title, flags `thin` (one story, `Foundations/` exempt). Needs jq or python3 |
| `.claude/skills/screenshots-testing/changed-stories.sh [--base <ref>]` | screenshots-testing | Stories a change can have altered (changed files plus their importers, followed transitively), as `index.json` `importPath`s; `ALL` when a global file changed or the base is unknown. Summary `CHANGED= STORIES=` on stderr |
| `.claude/skills/screenshots-testing/diff-summary.sh [test-results/visual]` | screenshots-testing | Reads the last run's output images: `changed` (has `-diff.png`), `new` (no baseline), then `CHANGED= NEW=` |
| `.claude/skills/screenshots-testing/in-container.sh [--print] [--node SCRIPT] [args…]` | screenshots-testing | Runs `playwright test -c playwright.visual.config.ts` (or, with `--node`, a Node script) in `mcr.microsoft.com/playwright:v<installed version>-noble` (docker or podman), forwarding `VISUAL_*` |
| `.claude/skills/screenshots-testing/contact-sheet.sh [--html-only] [test-results/visual]` | screenshots-testing | One review sheet per changed or new story in `test-results/visual/_sheets/`: every mode in a row, expected / actual / diff side by side. Review aid only |
| `.claude/skills/prose-auditing/scan-prose.sh FILE… \| --diff [BASE]` | prose-auditing | Candidate stock phrasing from `patterns.tsv` in docs files, or only the docs lines added since BASE: `path:line`, pattern id, excerpt, suggested fix, then `FINDINGS= FILES=`. Skips code |
| `.claude/skills/data-mocking/detect-stack.sh [dir]` | data-mocking | Prints `key=value` facts that decide the mock tool: languages, package manager, UI, frameworks, test runners, API clients, protocols, contracts (OpenAPI / GraphQL / proto / AsyncAPI / WSDL), mock tools already present, Docker |
| `.claude/skills/e2e-testing/bundle-leaks.sh DIR PATTERN… \| DIR -f FILE` | e2e-testing | Fixed strings that must not be in a build — fixtures in production, real endpoints in the E2E test build: `leak`, pattern, file, then `LEAKS= PATTERNS=`; exit 1 on a leak |
| `.claude/skills/consistency-auditing/new-audit.sh <slug>` | consistency-auditing | Creates `.tlk/audits/YYYY-MM-DD-<slug>/` with `audit.md` (ranked, located findings + recommended fixes) and `handoff-log.md` |
| `.claude/skills/patterns-adapting/new-adaptation.sh <slug>` | patterns-adapting | Creates `.tlk/features/YYYY-MM-DD-adapt-<slug>/` with `research-brief.md`, `adaptation.md`, `handoff-log.md` skeletons |
| `.claude/skills/contradictions-resolving/new-session.sh <slug> [feature-path]` | contradictions-resolving | Writes the TRIZ worksheet `triz-<slug>.md` into the feature folder given, or — standalone — creates `.tlk/features/YYYY-MM-DD-triz-<slug>/` with the worksheet and `handoff-log.md`. Never overwrites |
| `.claude/skills/contradictions-resolving/run-evals.sh [--skill-file F] [case…]` | maintainers | Runs the skill's hand-written evals (`evals/*.md`) through the kit's `generate.sh` and `judge.sh`: `[1]`/`[0]` per case, then `SCORE=`. Exit 1 on a failed case, 3 on a broken judge or generator |
| `.claude/skills/research-briefing/new-research.sh <slug>` | research-briefing | Creates `.tlk/research/YYYY-MM-DD-<slug>/` with `research-brief.md` (verified findings + single recommended approach) and `handoff-log.md` |

### Shared tools

| Script | What it does |
|--------|-------------|
| `talaka/shared/project/tools/bump-version.sh patch\|minor` | Bumps version in all files listed in `.tlk/PROJECT.md` (Cmok uses `patch`, Zlydni uses `minor`) — run from project root |
| `talaka/shared/lifecycle/tools/next.sh` | What is left to set up, as one `[AGENT ACTION REQUIRED]` prompt worked out from disk (`tlk next`). `--count`: the number only; `--strict`: exit 4 while anything is left |
| `talaka/shared/project/tools/validate-config.sh` | Checks `.tlk/PROJECT.md` for unfilled `<placeholder>` values — run after `init.sh` |
| `talaka/shared/project/tools/diet.sh [--features N] [--json]` | Context diet (`tlk diet`): skills in `.claude/skills/` and agents in `.claude/agents/` with no run in the last N features (default 10) — no `cost.jsonl` row and no call in the project's Claude Code transcripts — and curated (L3) memory entries no search returned, from `.tlk/memory/search-hits.tsv`. Without transcripts, a skill that records no metrics is listed as *unknown*, not unused. Removes nothing. |
| `talaka/shared/project/tools/feature-status.sh` | Shows pipeline status for active features in `.tlk/features/`. On a terminal, worker names have their dashboard colours (`NO_COLOR` turns that off). `--json` prints the state `--watch` shows, for the kit's own tools: internal, its shape may change in any update |
| `talaka/shared/project/tools/uat.sh accept\|reject\|reject-scope\|status <feature> ["why"] [--back ux\|mockups\|spec]` | Records the user's UAT verdict: a handoff entry, a `uat.jsonl` row with file hashes, `uat/round-N/` copies of spec and UX, and the files changed since the last round. |
| `talaka/shared/project/tools/archive-move.sh SRC DEST` | Moves a finished folder into the archive. Retries when Windows denies the rename, then copies, compares and deletes. On failure nothing changes. |
| `talaka/shared/side-tasks/tools/side-task.sh new\|status\|set\|scope\|close\|promote\|path\|index` | Side-tasks — small tracked work outside any feature in `.tlk/side-tasks/`. `new --triage "files=N areas=N contract=yes\|no ux=yes\|no designs=N"` refuses work that is really a feature (exit 3; `--force` overrides). See *Side-tasks* above. |
| `talaka/dashboard/tools/snapshot.sh [--open] [--full] [--quiet]` | Writes the dashboard snapshot to `.tlk/dashboard/` (incremental; `--full` rewrites every chunk) and optionally opens it. See *Dashboard* above. |
| `talaka/statusline/tools/pace.sh [--delay]` | Usage-limit pace for the coordinator: `mode=speed-up\|normal\|slow-down\|stop` from the snapshot the statusline writes (`.tlk/usage.env`); `--delay` prints a `/loop` wake delay for that mode. Exit 4 = not measured, run at normal. See `PIPELINE.md` → *Pace*. |
| `talaka/shared/feedback/tools/kit-issue.sh add\|list\|show\|submit\|link\|dismiss` | Field reports about the kit itself: agents record slow/hanging scripts, fabrication pressure, misplaced artifacts in `.tlk/kit-issues.md`; `submit` previews, `submit --confirm` files a GitHub issue after the user agrees. See *Kit issues* above. |
| `talaka/shared/debug/tools/debug-log-server.py` | Local debug log server (Python 3 stdlib, loopback only). Captures runtime probes from instrumented code into `<investigation>/runtime.jsonl`. Endpoints: `/log`, `/console`, `/network`, `/tail`, `/stream`, `/shutdown`. |
| `talaka/shared/debug/tools/debug-log-server.sh` | Degraded `nc`-based fallback when `python3` is unavailable. Same investigation contract, no SSE. |
| `talaka/shared/debug/tools/debug-strip.sh <id>` | Removes every line carrying the `DEBUG:<id>` sentinel. Self-blocks (non-zero exit) if residue remains. |

### Lifecycle scripts

| Script | What it does |
|--------|-------------|
| `kit.sh` | **Recommended human entry point** (`tlk` from any folder of the project). The menu offers only what fits the install stage: not installed, needs config, ready. Actions come in four groups — *Setup* (`init`, `next`, `doctor`, `probe`, `edit-pm`, `validate`, `update`, `teardown`, `sync`, `config`, `components`), *Daily work* (`status`, `watch`, `sidetask`, `dashboard`, `memory`, `why`), *Reports* (`replay`, `trace`, `diet`, `price`, `issues`) and *Maintenance* (`bump`, `bump-min`, `distill`, `mem-prom`, `mem-roll`, `ratchet`, `patches`, `claude-check`). `tlk help` (or `h` in the menu) gives one line on each; arguments after the action go to its tool. |
| `shared/lifecycle/tools/init.sh` | Sets up `.tlk/`; copies agents to `.claude/agents/` and skills to `.claude/skills/`; manages include blocks in `CLAUDE.md` and `AGENTS.md`; writes `.tlk/.gitignore` and `.claude/.gitignore`; maintains **`.tlk/.talaka.files`**. |
| `shared/lifecycle/tools/doctor.sh` | Checks the tools the kit needs: bash ≥ 4, git, sha256sum/shasum (required), jq (recommended), and python3, gh, claude (optional). `--install [TOOL…]` installs missing ones through the system package manager without ever prompting for a password. `--allow-download` adds a fallback that downloads jq's official binary, checked against a pinned SHA-256, into a user bin dir. Exit 4 means the user has to run the printed command. Also `kit.sh doctor`. |
| `shared/lifecycle/tools/update.sh` | `git submodule update --remote` for the kit, then re-runs `shared/lifecycle/tools/init.sh` with the same arguments you pass (optional `--no-pull` to skip the fetch). Warns once if `.cursor/` or `.github/` copies from a pre-Claude-only install are still present (it does not remove them — see [Leftovers from old installs](setup.md#leftovers-from-old-installs)). Warns if `templates/PIPELINE.md.template` drifted since last init. |
| `shared/lifecycle/tools/teardown.sh` | Strips managed include blocks from `CLAUDE.md` and `AGENTS.md`; strips the `.claude/.gitignore` block; removes kit-installed copies when SHA-256 matches **`.tlk/.talaka.files`**. `--full-clean` also removes `.tlk/PROJECT.md`, `.tlk/.talaka.cfg`, and `.tlk/scratch/`; `--remove-submodule` deinits git. |
| `shared/lifecycle/tools/install-cli.sh` | Installs the `tlk` launcher (`shared/lifecycle/tools/tlk.sh`) into a user bin dir — on Windows plus `tlk.cmd` and a user-`PATH` entry for PowerShell / cmd; `--remove`, `--status`, `--no-path`, `--dry-run`. Run by `init.sh` unless `--no-cli`. |
| `shared/sync/tools/sync.sh` | Artefact sync between your devices — `tlk sync [status\|enable\|disable\|run\|resolve\|continue\|hooks]`. See [Your artefacts on several devices](sync.md#your-artefacts-on-several-devices). |
| `talaka/shared/lifecycle/tools/lib.sh` | Shared helpers (colors, paths, managed blocks, `.gitignore` renderer) — sourced by `shared/lifecycle/tools/init.sh`, `shared/lifecycle/tools/update.sh`, `shared/lifecycle/tools/teardown.sh`, and some tools; not run directly. |

# Talaka

A reusable AI development pipeline — 6 agents, 19 skills, and a coordinator-driven handoff protocol. Installs one Claude-shaped layout (`.claude/agents/`, `.claude/skills/`) with two entry-point files at the project root: **`CLAUDE.md`** (read natively by Claude Code) and **`AGENTS.md`** (the cross-IDE convention — read by any workspace-aware tool that follows the AGENTS.md spec). One install covers every IDE.

The kit is **minimally invasive** and **per-developer** (it commits nothing of its own): every kit-touched path is either inside the git-ignored `.tlk/`, inside `.claude/`, the optional committed `wiki/`, or wrapped in a removable `<!-- talaka:start --> … <!-- talaka:end -->` block in `CLAUDE.md` / `AGENTS.md`. Your root `.gitignore` is never touched: each directory the kit writes into carries its own `.gitignore`. `teardown.sh` strips the block (or removes the file when its SHA-256 still matches the kit copy recorded in `.tlk/.talaka.files`), so manual edits are always preserved.

Import as a git submodule in under a minute — or tell your AI agent *"install https://github.com/bthos/talaka per its README"* and it follows [the install steps](#install-for-an-llm-agent).

## Contents

- [Install (for an LLM agent)](#install-for-an-llm-agent)
- [What it is](#what-it-is)
  - [Agents](#agents)
  - [Skills](#skills)
- [Quick start](#quick-start)
  - [The `tlk` command](#the-tlk-command)
- [Layout — what gets written](#layout--what-gets-written)
  - [Per-directory `.gitignore` files](#per-directory-gitignore-files)
- [What `init.sh` does](#what-initsh-does)
- [Environment variables](#environment-variables)
- [Claude cloud environment](#claude-cloud-environment)
- [Flags reference](#flags-reference)
  - [`init.sh`](#initsh)
  - [`update.sh`](#updatesh)
  - [`teardown.sh`](#teardownsh)
  - [`doctor.sh`](#doctorsh)
  - [`install-cli.sh`, `install-env.sh`, `install-output-style.sh`](#install-clish-install-envsh-install-output-stylesh)
  - [`sync.sh` (`tlk sync`)](#syncsh-tlk-sync)
  - [`kit.sh` (`tlk`)](#kitsh-tlk)
- [Updating the kit](#updating-the-kit)
  - [Renamed agents and skills](#renamed-agents-and-skills)
  - [Leftovers from old installs](#leftovers-from-old-installs)
- [Overriding an agent or skill](#overriding-an-agent-or-skill)
- [Removing the kit](#removing-the-kit)
- [Dashboard](#dashboard)
- [Self-improving agents](#self-improving-agents)
  - [Measured cost, not estimated cost](#measured-cost-not-estimated-cost)
  - [Memory layers](#memory-layers)
  - [Scheduling regular maintenance](#scheduling-regular-maintenance)
- [Knowledge wiki (knowledge-curating)](#knowledge-wiki-knowledge-curating)
- [CLI factory (cli-designing)](#cli-factory-cli-designing)
- [Goal loop (`/loop` + `.claude/loop.md`)](#goal-loop-loop--claudeloopmd)
- [Kit issues (field reports)](#kit-issues-field-reports)
- [Feature artifacts](#feature-artifacts)
- [Side-tasks](#side-tasks)
- [Invocation reference](#invocation-reference)
- [Scripts](#scripts)
  - [Skill scripts (bundled, copied into `.claude/skills/` by `init.sh`)](#skill-scripts-bundled-copied-into-claudeskills-by-initsh)
  - [Shared tools](#shared-tools)
  - [Lifecycle scripts](#lifecycle-scripts)
- [Coordinator protocol](#coordinator-protocol)
- [Team use](#team-use)
- [Your artefacts on several devices](#your-artefacts-on-several-devices)

## Install (for an LLM agent)

These steps are written to be followed by an agent (Claude Code or any tool with a shell). Every command runs without a TTY. Do not start the interactive `talaka/kit.sh` menu: it needs a terminal.

0. **Check what is already there, then get the kit and check tools.**
   - **Kit installed already:** either `.tlk/.talaka.cfg` exists, or `"ARTEFACTS_DIR"` appears in `.claude/settings.local.json` → `env` and that directory holds `.talaka.cfg`. This is an update: run `talaka/shared/lifecycle/tools/update.sh --non-interactive`, then go to step 4. Don't ask about the location: it is remembered. To change components, use the flags from step 1 with `update.sh`.
   - **Otherwise, add the kit** from the project root. Adding the submodule only adds files; nothing is installed yet. If `talaka/` is already there (e.g. a teammate committed it), run only the second command.
     ```bash
     git submodule add https://github.com/bthos/talaka talaka
     git submodule update --init --recursive
     ```
   - **Then check the tools.** This changes nothing:
     ```bash
     talaka/shared/lifecycle/tools/doctor.sh
     ```
     The kit **requires** bash ≥ 4, git, and sha256sum or shasum. It **recommends** jq: without it there is no statusline, no Claude Code settings are written, and `--artefacts-dir` is refused. python3, gh and the claude CLI are **optional**. If something required is missing, stop and tell the user what to install (on macOS that is usually `brew install bash`; on Windows, Git for Windows).

1. **Ask the user before installing.** Ask everything in **one message**, show the defaults, and say that replying "defaults" is fine. Don't re-ask what their request already answered. With no one to ask (CI, a scheduled run), use the defaults.

   **Where should the kit keep its working state?** Default: `.tlk/`. This folder holds `PROJECT.md`, the pipeline doc, memory, feature folders and the dashboard. It is per-developer and git-ignored. Any other relative path inside the project works too (e.g. `.ai/talaka`). The choice is saved and every later run follows it. It can't sit inside `.git/`, `.claude/` or `talaka/`.

   **Which optional components should be installed?**

   | Component | Default | Needs | What it does | Flag |
   |-----------|---------|-------|--------------|------|
   | Statusline | on | jq | Status bar in Claude Code showing the active agent, feature stage and usage pace | `--no-statusline` to skip |
   | Concise output style | on | jq | Sets `outputStyle: Concise`, which trims the coordinator's narration. A style the user already set is kept. | `--no-output-style` to skip |
   | Kit settings (env) | on | jq | Adds the `TALAKA_*` knobs, with their defaults, to `.claude/settings.local.json`, where agents' tool calls see them | `--no-env` to skip |
   | Memory Stop hook | off | jq | Runs memory promote + rollover whenever a Claude Code session ends, so memory upkeep needs no cron job | `--with-hook` |
   | Project profile | off | — | Probes the stack, frameworks and conventions into `PROJECT_PROFILE.md` so agents tune themselves. Recommended for existing codebases. | `--tune` |
   | AutoResearch | off | jq, claude | Self-tuning loop (eval set + Veles ratchet). Advanced: it needs archived features to learn from, and it spends model calls. | `--with-autoresearch` |

   **A component is never enabled while a tool it needs is missing.** `init.sh` and `kit.sh components` leave it off whatever the flags say. A requested one is reported as not enabled, with the tool it needs, and the summary marks it **needs jq** (or whichever tool). `doctor.sh` lists these under *Features* before you ask. So:
   - Don't offer a component as available when `doctor.sh` lists it as unavailable. Mention that it needs the tool, together with the question about installing that tool.
   - If the user turns down the tool, or it can't be installed, that component stays off. Tell them so.

   Every component can be switched later from `talaka/kit.sh components`. Components whose tools are missing show there as `[needs jq]` and can't be installed until the tool is.

   **Install missing tools?** Ask only if `doctor.sh` reported something missing. Installing software changes the user's machine, so never do it without a yes. Say which tool, why the kit wants it, and how it would be installed:
   - **Package manager.** `doctor.sh --install` uses the system's package manager (brew; apt-get, dnf, yum, apk, pacman or zypper; winget, scoop or choco). On Linux it needs root or password-less sudo, and it never prompts for a password.
   - **Direct download, as a fallback.** `doctor.sh --install --allow-download` fetches jq's official static binary into `~/.local/bin` (`~/bin` on Windows), with no root. It checks the binary against a SHA-256 pinned in the kit. Offer it only when no package manager can do it, and only use it if the user agrees to a download.

2. **Install tools (if agreed), then the kit**, from the project root, with the user's answers as flags:
   ```bash
   talaka/shared/lifecycle/tools/doctor.sh --install [jq] [python3] [gh] [--allow-download]
   talaka/shared/lifecycle/tools/init.sh --non-interactive \
     [--artefacts-dir=<dir>] [--tune] [--with-hook] [--with-autoresearch] \
     [--no-statusline] [--no-output-style] [--no-env]
   ```
   - **Exit codes:** `doctor.sh --install` exits 0 when everything asked for is now present. It exits 4 when it couldn't install something, and then prints the exact command for the user to run. Pass that on rather than improvising: don't `sudo` with a password, don't pipe install scripts into a shell, don't download from elsewhere. If it says a new directory isn't on `PATH`, tell the user the line to add to their shell profile. If winget installed the tool, the user needs a new terminal before it is found. You can still go ahead without jq: the install works, just without the parts listed above. Don't use `--artefacts-dir` then.
   - **`init.sh` flags:** leave out every flag whose answer is the default. It must end with `✓ Done.`. Its **Optional components** list shows what is now on and off, so check it against what the user asked for. It also prints an **`[AGENT ACTION REQUIRED]`** block.
   - **If `init.sh` refuses** because kit state already lives in another folder, don't work around it. Tell the user and offer the `mv` command it printed.

3. **Configure `<dir>/PROJECT.md`** (`.tlk/PROJECT.md` by default). This is part of the install, not a follow-up. Replace the placeholders under *Project-Specific Configuration* using your own Read/Edit tools. Infer the values from `package.json`, `pyproject.toml`, `Cargo.toml`, `go.mod`, `Makefile` or CI workflows. The `[AGENT ACTION REQUIRED]` block lists what `probe-project.sh` detected, each with the file it came from. Those are hints, not answers: confirm each one (is the tool a dependency, does the command run) before writing it. The kit **executes** these values, so a placeholder or prose fails:

   | Field | Typical value | When the project has none |
   |-------|---------------|---------------------------|
   | Test command | `npm test`, `pytest`, `cargo test`, `go test ./...` | a real check, e.g. `node --check app.js`; else `true` |
   | Build command | `npm run build`, `make`, `cargo build` | `true` |
   | Version files | `package.json`, `pyproject.toml`, … | `none` |

   Fill *What it is*, *Tech stack* and *Key conventions* too. They are optional, but agents work better with them. The other optional fields (Focused test command, Judge command, Generator command, Pace thresholds) can stay as placeholders: the kit then uses its defaults.

4. **Verify.** Both commands must succeed:
   ```bash
   talaka/shared/project/tools/validate-config.sh    # → "Configuration OK."
   talaka/kit.sh status                              # refused until the stage is "ready"
   ```
   The install is finished only when both pass. Don't report it done before that.

5. **Report to the user:**
   - **Where the state lives**, and which components are on and which are off. For any that are off because a tool is missing, name the tool and the command that installs it.
   - **Tools installed for them**, if any, and how: package manager or download, and where.
   - **What to commit:** `.gitmodules` and the `talaka` gitlink, plus the managed blocks in `CLAUDE.md` / `AGENTS.md` if the user wants them shared. Everything in the artefacts folder and the kit's `.claude/` copies is per-developer and git-ignored by the kit's own `.gitignore` files.
   - **For teammates:** anyone who wants the kit runs `git submodule update --init` after cloning, then follows these steps. Their location and components are their own choice.
   - **Custom location only:** Claude Code reads the saved `ARTEFACTS_DIR` when a session starts. Tell the user to **restart the session** before starting work. Until then, in this session, put `ARTEFACTS_DIR=<dir>` in front of any kit script other than `kit.sh`, `init.sh`, `update.sh`, `teardown.sh` and `validate-config.sh`, which find the saved location on their own.

## What it is

A coordinator-driven team of AI agents for structured development. Each agent knows its own job — and only its own job. Quality gates ensure nothing ships without passing Bagnik.

```
Idea → requirements-eliciting (spec) → ux-designing (UX) + Mokash (docs, parallel)
     → mockups-creating (mockups) → User UAT
     → architecture-planning (arch + tests) → Bagnik (test gate)
     → Cmok (build) + Mokash (docs, parallel) → Bagnik (code QA)
     → Zlydni (commit + archive)
```

**One decision-maker.** No agent invokes another. Every agent and skill does its task, appends `progress` entries to the feature's `handoff-log.md` as checkpoints land, appends one return entry, and returns to the **coordinator** — the main session you talk to. The coordinator reads that log and decides who runs next, so each `→` above is its decision, not a call one agent makes to another.

**Partial results survive.** A worker's context dies when it returns, so anything it learned that did not fit the one-line result is lost unless it was written down. Progress entries are that record: *build compiles, nothing tested yet*; *suite ran, three failures in auth*; *round 2 rejected, composite regressed*. They carry no `Recommend:` line and the coordinator does not route on them — they exist so a run that is interrupted, or a fix loop that is not converging, still leaves evidence behind.

This keeps routing observable and interruptible: the coordinator holds the whole event track, so it can spot a fix loop that is not converging, splice in `@yaga` when a gate fails twice for opaque reasons, or stop and ask you — none of which an agent seeing only its own slice can do. Agents still *recommend* a next step; the recommendation is an input, not a jump. See `.tlk/PIPELINE.md` → **Coordinator Protocol** for the routing table, and `tests/lint/structure.test.sh` for the guard that keeps invocations out of shipped prompts.

### Agents

| Agent | Беларуская | Role | Model | Mythology |
|-------|-----------|------|-------|-----------|
| Bagnik | **Багнік** | Test gate & code QA | Opus | Болотный дух на дне — ничего не пропускает мимо; к нему самому всё приходит. |
| Cmok | **Цмок** | Build | Sonnet | Белорусский дракон — добродушный, справедливый, одаривает сокровищами. |
| Mokash | **Мокаш** | Documentation | Sonnet | Богиня прядения и учёта — ткёт нити знаний. |
| Veles | **Вялес** | AutoResearch ratchet (self-improve) | Sonnet | Хозяин Яви, Нави и Прави — управляет рatchet loop в трёх мирах. |
| Yaga | **Яга** | Debugging side-loop (hypothesis → instrument → observe → strip) | Opus | Баба Яга видит сокрытое — но требует, чтобы вы ответили на её загадки прежде, чем поможет. |
| Zlydni | **Злыдні** | Commits & version control | Haiku | Маленькие духи дома — тихо делают неизбежную работу. |

### Skills

| Skill    | Role                         |
|----------|------------------------------|
| requirements-eliciting  | Spec & requirements          |
| ux-designing    | UX design                    |
| mockups-creating | UX mockups                   |
| design-generating | Design system extraction — tokens, fonts, assets, components, UI kits copied from real sources into the design system directory |
| storybook-generating | Storybook from the codebase — CSF3 stories per real component variant, rendered with the app's own styles, built and render-checked for `/design-sync` into Claude Design |
| screenshots-testing | Visual regression testing (Chromatic-style) — every story per viewport and theme in a pinned Playwright container, diffed against baselines in git, scoped to what changed, each diff accepted or rejected by the user |
| data-mocking | Data mocks fitted to the stack — picks MSW, MirageJS, Prism, WireMock, MockServer, mockd, Mountebank or an in-process library per boundary; shared fixtures, named scenarios, opt-in switch |
| e2e-testing | End-to-end tests of the artifact that ships (web app, browser extension, Electron) — a fixture-fed test build whose fixtures never reach production, a sealed network, console errors fail the test, every spec seen red before it is kept; wired into Bagnik's gate, not Cmok's focused loop |
| architecture-planning   | Architecture & tests         |
| bugs-diagnosing | Hypothesis design for hard bugs |
| knowledge-curating    | Knowledge wiki — ingest / query / lint over `wiki/` (Karpathy's LLM-wiki pattern) |
| cli-designing  | CLI factory — design agent-native CLIs from API specs (printing-press pattern) |
| codebase-mapping | Codebase onboarding — structured map of an unfamiliar repo (tree, entry points, invocation edges, conventions) |
| consistency-auditing | Cross-corpus drift audit — hardcoded values, contradictions, terminology drift, gaps; ranked + located, hands fixes to Cmok |
| patterns-adapting | External pattern → project fit — research a gist/repo/tool, extract the core insight, design the adaptation |
| research-briefing | Pre-planning research — reads codebase + external sources, verified findings only, converges on ONE approach in `research-brief.md`, hands off to architecture-planning |
| prompts-building | Prompt engineering — Builder/Tester loop that authors and validates agent/skill prompts against the kit's own conventions |
| assumptions-challenging | Critical-thinking side-loop — challenges assumptions and stress-tests an approach before it's committed (advisory, read-only). Opt-in *lenses* mode: parallel narrow seats (reversibility, operability, security, cost) plus the cruxes between them |
| prose-auditing | Docs phrasing audit — lists stock LLM phrasing in a docs diff (canned openers, recap endings, inflated adjectives) with the smallest excerpt and a suggested fix; never rewrites or scores. Off by default (`PROJECT.md` → `Prose audit`) |

## Quick start

```bash
cd your-project
git submodule add https://github.com/bthos/talaka talaka

# Interactive launcher — recommended for humans. Detects install stage and
# only offers actions that make sense (init when not installed, validate +
# edit PROJECT.md when unconfigured, full menu once ready).
talaka/kit.sh

# Or call init.sh directly — scripts, CI and agents add --non-interactive
# (see "Install (for an LLM agent)" above).
talaka/shared/lifecycle/tools/init.sh --non-interactive
```

`talaka/kit.sh` is a stage-aware menu: at stage **0 (not installed)** it only shows `init`; at stage **1 (needs config)** it adds `probe`, `edit PROJECT.md`, `validate`, `teardown`, and an **Optional components** submenu; at stage **2 (ready)** it surfaces the full set — feature status, the dashboard, memory search, version bumps, memory rollover/promotion, distill lessons, apply patches. The **Optional components** submenu installs/removes opt-in add-ons (statusline, AutoResearch, memory Stop hook, the `tlk` command, artefact sync) from one place, each showing live `[installed]`/`[off]` status — adding a new add-on is one registry row. Press `h` for inline descriptions of every action. For CI / agents, pass an action as a positional argument: `talaka/kit.sh status` runs once and exits, and anything after the action goes to its tool (`talaka/kit.sh memory "query"`, `talaka/kit.sh sync status`); `talaka/kit.sh init -n` installs in agent mode (`init` and `update` also pick that mode on their own when there is no TTY). The stage is **ready** exactly when `validate-config.sh` passes, so the two never disagree; `talaka/kit.sh --list-json` dumps the action registry as JSON; `talaka/kit.sh --help` prints the full reference.

> **Requirements.** Bash ≥ 4.0 (uses `read -a`, associative-style arrays, `[[ … ]]`), git, and sha256sum or shasum. **jq** is recommended: the statusline and every Claude Code setting the kit writes need it. On Windows use **MSYS2 / Git Bash**. macOS ships bash 3.2, so run `brew install bash`. `talaka/shared/lifecycle/tools/doctor.sh` checks all of this, and `doctor.sh --install` installs what's missing (see `--help`).

`shared/lifecycle/tools/init.sh` installs one layout regardless of which IDE you use. Non-interactive / CI:

```bash
talaka/shared/lifecycle/tools/init.sh                                    # interactive
talaka/shared/lifecycle/tools/init.sh --non-interactive                  # CI / agent
talaka/shared/lifecycle/tools/init.sh -n                                 # short alias

# Other non-interactive bulk choices:
talaka/shared/lifecycle/tools/init.sh --skip-all       # keep all existing kit paths, no prompts
talaka/shared/lifecycle/tools/init.sh --overwrite-all  # replace all kit-managed files, no prompts
```

When a kit-managed path already exists, the interactive prompt is: **s**kip this file, **o**verwrite this file, overwrite **a**ll remaining, skip **r**est (this file and every later conflict), or **d**iff (show `diff -u` of your copy vs the kit's before you decide).

> **`.tlk/PROJECT.md` is never part of this prompt.** It holds *your* project config and is *meant* to diverge from the template, so init/update always **keep it** silently — there's no sensible "overwrite?" question to ask. Reset it from the template only with an explicit `--force` / `--overwrite-all`. If a kit update changes `PROJECT.md.template` (e.g. adds a new config field), init prints a one-line notice with a `diff` command so you can adopt new fields by hand — it still never overwrites your copy.

`--non-interactive` / `-n` is the recommended flag for agents and CI (aliases: `--yes`, `-y`): it skips existing files, suppresses all Y/n prompts, and prints a structured **`[AGENT ACTION REQUIRED]`** block instructing the calling agent to fill `.tlk/PROJECT.md` itself — no nested CLI process is spawned. The block lists the test/build commands and version files `probe-project.sh --commands` detects, with their evidence, as hints; init never writes them into `PROJECT.md`, because a wrong guess would pass `validate-config.sh` and then run the wrong thing. The agent reads the script output and uses its own tools (Read / Glob / Edit) to replace the placeholders.

Then open **`.tlk/PROJECT.md`** and fill in the **Project-Specific Configuration** section:

```markdown
- Test command:           `npm test`
- Focused test command:   `npm test --`
- Build command:          `npm run build`
- Version files:          `package.json, manifest.json`
```

**Test command** is the full suite — Bagnik's gate runs it, and Bagnik is the only worker whose pass means regression is green. **Focused test command** is optional and is Cmok's inner loop: during a build or a fix cycle Cmok runs only the tests covering the files it touched (appending a path or pattern to this command), so a fix loop does not pay for the whole suite on every iteration. Leave it as a placeholder and Cmok filters the test command itself.

Start a feature by invoking the `/requirements-eliciting` skill. Skills are invoked with `/<skill-name>`; agents with `@<agent-name>`. The kit added managed blocks to `CLAUDE.md` and `AGENTS.md` that both point at `.tlk/PIPELINE.md` — your IDE picks up whichever entry-point file it reads.

That's it.

### The `tlk` command

`init.sh` also installs **`tlk`**, a small launcher, into `~/.local/bin` (`~/bin` on Git Bash). It runs the same as `talaka/kit.sh`, from any folder of any project that has the kit, and passes everything after the action through:

```bash
tlk                          # the menu
tlk status                   # feature pipeline status
tlk memory "flaky login"     # search memory
tlk sync                     # sync .tlk/ between your devices (see below)
tlk init --tune              # any init.sh flag
```

It is on by default, `--non-interactive` included; `--no-cli` skips it. It finds the kit by walking up from the current folder (`talaka/kit.sh`, or any `*/kit.sh` next to the kit's `shared/`), so one launcher serves every project, each with its own kit version. A `tlk` that is not the kit's is never overwritten: the launcher goes in as `talaka` instead. If its folder is not on `PATH`, init prints the line to add.

**Windows.** Git Bash finds `tlk` in `~/bin` by itself. For **PowerShell and cmd** the kit also writes `tlk.cmd` next to it — it finds Git for Windows' `bash.exe` and runs the launcher with the same arguments — and adds `~/bin` (`%USERPROFILE%\bin`) to your **user** `PATH` (no admin rights; the existing entries are kept exactly as written, `%VARS%` included). Windows opened after that run `tlk status` like anywhere else. `--no-path` (on `init.sh`, `update.sh` or `install-cli.sh`) leaves the `PATH` alone and prints the PowerShell line to add it yourself. `install-cli.sh --remove` deletes `tlk.cmd` and takes the `PATH` entry out again — only if the kit added it. Remove it from *Manage components* (`cli`) or with `talaka/shared/lifecycle/tools/install-cli.sh --remove`; `teardown.sh` leaves it, since other projects may use it. Agents' instructions keep the full `talaka/…` paths, which work even where `tlk` is not installed.

## Layout — what gets written

```
.
├── talaka/                              ← the submodule (read-only)
├── .tlk/                   ← all per-developer kit state (git-ignored wholesale)
│   ├── PIPELINE.md                           ← canonical pipeline doc (refreshed on update)
│   ├── PROJECT.md                            ← project-specific config (you edit; kept on update)
│   ├── PROJECT_PROFILE.md                    ← (optional, --tune) probed stack/conventions
│   ├── MEMORY.md                             ← L4 root summary (≤2 KB index)
│   ├── SESSION-STATE.md                      ← L1 hot state
│   ├── memory/YYYY-MM-DD.md                  ← L2 daily log
│   ├── memory/{preferences,system,projects,decisions}.md   ← L3 curated facts
│   ├── proposed-patches/<agent>.md           ← agent hardening patches awaiting review
│   ├── features/<slug>/                      ← active feature (spec, UX, tech plan, handoffs)
│   ├── archive/features/<slug>/              ← completed features (moved by Zlydni)
│   ├── archive/debug/<slug>/                 ← closed investigations (moved by Yaga)
│   ├── side-tasks/<date>-<slug>/             ← small tracked work outside any feature (brief, log, outcome)
│   ├── archive/side-tasks/<date>-<slug>/     ← closed and promoted side-tasks
│   ├── dashboard/                            ← (on first use) snapshot + page for the dashboard
│   ├── .talaka.cfg                      ← saved IDE + pipeline template SHA (gitignored)
│   ├── .talaka.files                    ← SHA manifest for teardown (gitignored)
│   ├── .migrations                           ← layout migrations already applied (see Updating the kit)
│   └── .gitignore                            ← `*` — hides all of .tlk/, itself included
│
├── .claude/                                  ← agent + skill copies (kit copies git-ignored; Veles ratchets them)
│   ├── loop.md                               ← goal-loop protocol (default prompt of a bare /loop)
│   └── .gitignore                            ← kit-managed block hiding the kit's copies, settings.local.json (and itself, if the kit created it)
│   (settings.local.json gets statusLine + outputStyle: Concise + env: TALAKA_* — your personal settings file, never the team's settings.json)
│
├── wiki/                                      ← knowledge-curating knowledge wiki — committed knowledge (project root, outside .tlk/)
│
├── CLAUDE.md                                 ← Claude Code entry-point with managed include block
└── AGENTS.md                                 ← cross-IDE entry-point with the same managed block
```

Shared shell helpers live in **`talaka/shared/lifecycle/tools/lib.sh`** (sourced by `init.sh` / `update.sh` / `teardown.sh`, not run by hand). For a guided launcher use **`talaka/kit.sh`** — a stage-aware menu that detects whether the kit is installed/configured and only offers actions that fit.

The IDE entry-point files are **never overwritten**. The kit only manages the content between its `<!-- talaka:start -->` and `<!-- talaka:end -->` markers — anything you add above or below is yours and survives every `init.sh` / `update.sh` / `teardown.sh` cycle.

### Per-directory `.gitignore` files

Talaka is a **per-developer** tool, not a team-sync mechanism — it installs into your working tree but **commits nothing of its own**. So it leaves your root `.gitignore` alone and puts a `.gitignore` next to what it hides, as a block delimited by `# >>> talaka (managed) >>>` … `# <<< talaka (managed) <<<`:

- **`.tlk/.gitignore`** — `*`: all of `.tlk/` (memory, features, `PIPELINE.md`, `PROJECT.md`, bookkeeping), the `.gitignore` itself included. Every bit is personal working state; a second kit user just re-runs `init.sh` to regenerate it.
- **`.claude/.gitignore`** — the kit-installed `agents/*`, `skills/*` and `loop.md` copies, enumerated by name, plus `settings.local.json` (so your own `.claude/` content stays tracked). These are per-developer because Veles ratchets them in place via AutoResearch. When the kit creates this file it also lists `/.gitignore`, so the file hides itself; when your team already has a `.claude/.gitignore`, the block is appended to it and the file stays yours.

Git honours a `.gitignore` whether or not it is tracked, so after `init.sh` nothing under `.tlk/` or `.claude/` that the kit wrote shows up in `git status`. A managed block that an older kit left in the root `.gitignore` is stripped on the next `init.sh` / `update.sh` (commit that change).

`teardown.sh` strips the `.claude/.gitignore` block (removing the file if the kit created it) and keeps `.tlk/.gitignore`, since what stays in `.tlk/` is still personal state. A teammate who does not use Talaka sees none of this; the committed `CLAUDE.md` / `AGENTS.md` include just points at `.tlk/PIPELINE.md`, which is a harmless no-op when that personal file isn't present.

When `.tlk/` is [synced between your devices](#your-artefacts-on-several-devices), `.tlk/` is a git repo of its own: the project repo skips it through a line in `.git/info/exclude` (personal, never committed), and `.tlk/.gitignore` changes to the list of what stays on each device.

The one deliberate exception is **knowledge-curating's `wiki/`**, which lives at the **project root** (outside `.tlk/`) precisely so it *can* be committed — it is curated, shareable knowledge rather than per-developer scratch.

## What `init.sh` does

1. Creates `.tlk/` and copies the canonical pipeline doc + project config:
   - `.tlk/PIPELINE.md` ← from `talaka/templates/PIPELINE.md.template` (kit-managed; refreshed on `--force`)
   - `.tlk/PROJECT.md` ← from `talaka/templates/PROJECT.md.template` (your edits preserved unless `--force`)
2. Writes the per-directory `.gitignore` files described above — `.tlk/.gitignore` ignores **all of `.tlk/`** (the kit commits nothing), `.claude/.gitignore` the kit-installed `.claude/agents|skills` copies. knowledge-curating's root-level `wiki/` is intentionally left tracked.
3. After any fresh copy of `PROJECT.md`, optionally fills placeholders via **`claude -p`** (Claude Code). If stdin is not a TTY but `/dev/tty` exists, the Y/n prompt is read from `/dev/tty` so the step is not skipped silently in some IDE terminals.
4. Copies `agents/*.md` → `.claude/agents/` (records SHA-256 in **`.tlk/.talaka.files`**).
5. Copies `skills/*/` → `.claude/skills/` (same).
6. Copies `templates/loop.md.template` → `.claude/loop.md` — the goal-loop protocol, which Claude Code's bundled `/loop` runs when given no prompt (same SHA tracking). The kit ships no `/goal` or `/loop` command of its own, so the built-ins are never shadowed.
7. Sets `"outputStyle": "Concise"` in `.claude/settings.local.json`, but **only when the key is unset** there and in `.claude/settings.json` — a style you or your team chose is never overwritten. Undo with `talaka/shared/lifecycle/tools/install-output-style.sh --remove`, or toggle it in `kit.sh` → *Manage components*.
8. Adds the kit's settings to `"env"` in `.claude/settings.local.json` with their defaults — see [Environment variables](#environment-variables). **Only missing keys are added**; a value you changed is kept on every re-init. `teardown.sh` removes the `TALAKA_*` keys again. Toggle in `kit.sh` → *Manage components*, or run `talaka/shared/lifecycle/tools/install-env.sh [--remove]`.
9. Adds the managed include block to `CLAUDE.md` and `AGENTS.md` (creates a stub if absent; appends to existing file if present).

Every Claude Code setting the kit writes (steps 7–8, the statusline, the opt-in memory hook) goes into **`.claude/settings.local.json`** — Claude Code's per-developer settings file, which overrides `.claude/settings.json` and is git-ignored by `.claude/.gitignore`. The team's `.claude/settings.json` is only read: a `statusLine` or `outputStyle` set there is respected rather than shadowed, and kit entries an older kit wrote there are moved to `settings.local.json` on the next `init.sh` / `update.sh` (`TALAKA_*` values you changed come along).

**`.tlk/.talaka.files`** records SHA-256 per kit-managed path (paths are relative to the **project root**, e.g. `.claude/agents/bagnik.md`). It sits beside `.tlk/.talaka.cfg` and is covered by `.tlk/.gitignore` so it stays local to each checkout.

Shared scripts live under **`talaka/shared/<category>/tools/`** (lifecycle, project, learning, debug, deferred, audit), and component scripts under their component (e.g. `talaka/memory/tools/`, `talaka/statusline/tools/`) — run them from the **project root**, for example `talaka/shared/project/tools/validate-config.sh`.

The script is **idempotent** — existing kit-managed files prompt for overwrite (or **s** / **o** / **a** / **r** as above). The managed blocks in `CLAUDE.md`, `AGENTS.md` and the `.gitignore` files never prompt: what sits between their markers is the kit's, so an identical block is left alone and a changed one is replaced in place, with the content around it untouched. For CI or scripts, use **`--force`** / **`--overwrite-all`** or **`--skip`** / **`--skip-all`** so nothing blocks on prompts. Each installed path's content hash is tracked in **`.tlk/.talaka.files`** for **`teardown.sh`** (remove only if unchanged). Managed include blocks are tracked with `block:<sha>` (block-only entries) or `stub:<sha>` (whole-file stubs we created from scratch).

## Environment variables

Kit settings that are read from the environment carry a `TALAKA_` prefix. Agents run kit scripts in **separate shell calls**, so an `export` in one call is gone by the next: set them in the `"env"` block of `.claude/settings.local.json` (or, team-wide, `.claude/settings.json`), which Claude Code passes to every command it runs. `init.sh` writes the first group there with its defaults, so you edit the value in place:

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
| `TALAKA_WIKI_DIR` | `wiki` | `knowledge-curating/new-wiki.sh` | Where the committed knowledge wiki lives, relative to the project root. |
| `TALAKA_ISSUES_REPO` | `bthos/talaka` | `shared/feedback/tools/kit-issue.sh` | Repository field reports are filed on — point it at your fork. |
| `TALAKA_PROMPT_TIMEOUT` | `15` s | `shared/lifecycle/tools/init.sh` | Seconds `init.sh` waits for an answer at its interactive prompts. Set it in your terminal, not `settings.json`. |
| `TALAKA_BIN_DIR` | `~/.local/bin` (`~/bin` on Windows) | `doctor.sh`, `install-cli.sh` | Where `doctor.sh --install --allow-download` puts the downloaded jq binary, and where `init.sh` installs `tlk`. By default it uses the first of `~/.local/bin` and `~/bin` that is already on `PATH`. |
| `TALAKA_CLI_NAME` | `tlk` | `shared/lifecycle/tools/install-cli.sh` | Name the launcher is installed under. |
| `TALAKA_KIT` | unset | the `tlk` launcher | Kit directory to use instead of looking for one from the current folder upwards. |
| `TALAKA_SYNC` | unset | `shared/sync/tools/sync.sh` | `personal`, `project` or `off`: overrides `git config talaka.sync.mode`. `off` also stops `init.sh` from setting sync up. |
| `TALAKA_SYNC_REMOTE` | unset | `shared/sync/tools/sync.sh` | The repo for personal-mode sync; overrides `git config talaka.sync.remote`. |
| `TALAKA_SYNC_PUSH_INTERVAL` | `600` s | `shared/sync/tools/sync.sh` | Least time between pushes from the Stop hook; in between, turns only commit locally. The session-end hook always pushes. |
| `TALAKA_JQ_BASE_URL` | jq's GitHub releases | `shared/lifecycle/tools/doctor.sh` | A mirror for that download. The SHA-256 pinned in the kit is checked whatever the source. |

Every one of these, plus `PROJECT.md`'s fields and the kit's fixed thresholds, is listed in `shared/config/parameters.tsv` and shown with its current value in the dashboard's **Settings** view. `PACE_SNAPSHOT_REFRESH` (`30` s, `statusline/tools/pace.sh`) sets how often the statusline rewrites `.tlk/usage.env` when nothing changed.

`COST_PER_TOKEN`, `COST_PER_MIN` and `BELUN_WIKI_DIR` are the pre-prefix names and are still honoured. Two related knobs are **not** environment variables: the ratchet's cost weight λ lives in `.tlk/autoresearch/program.md` (`λ = 0.3`), and `ARTEFACTS_DIR` (default `.tlk`) relocates the whole artefacts tree for every kit script.

## Claude cloud environment

A cloud container starts from a fresh clone of your repo. The kit's install is per-developer and gitignored (`.claude/agents` and `skills`, the `CLAUDE.md` blocks, `settings.local.json`, `tlk`), so it has to be run again in every container; `.tlk/` comes back from [artefact sync](#your-artefacts-on-several-devices). With `.gitmodules` (and the submodule pointer) committed in the project, put this in the environment's **Setup script** (it runs as root, from the directory that holds the checkouts, after the clone and before Claude starts):

```bash
command -v jq >/dev/null || apt-get install -y -qq jq     # statusline and every Claude Code setting need jq
for repo in . */; do
  [ -f "$repo/.gitmodules" ] || continue
  # the kit's submodule: the .gitmodules entry whose URL ends in /talaka(.git), and its path
  name=$(git -C "$repo" config -f .gitmodules --get-regexp '^submodule\..*\.url$' |
         awk '$2 ~ /\/talaka(\.git)?$/ { sub(/^submodule\./,"",$1); sub(/\.url$/,"",$1); print $1; exit }')
  [ -n "$name" ] || continue
  kit=$(git -C "$repo" config -f .gitmodules "submodule.$name.path")
  git -C "$repo" submodule update --init --recursive -- "$kit"
  bash "$repo/$kit/shared/lifecycle/tools/init.sh" -n --sync=personal --sync-remote=https://github.com/me/talaka-state
done
```

`init.sh --sync=personal` connects sync and pulls your `.tlk/` down **before** it writes anything, so `PROJECT.md`, memory and features arrive instead of the templates. The branch is the project's `origin` as `owner/repo` (e.g. `acme/app`) — the same name your other devices use, so nothing to pass. Without a `--sync` flag the state is lost with the container.

- **It finds the project itself.** The loop looks at the directory it starts in and at each checkout below it, and acts only on one whose `.gitmodules` lists the kit; repos without it are skipped, whatever they are called. If your kit's URL doesn't end in `/talaka` or `/talaka.git` (a mirror or fork under another name), change the `awk` pattern.
- **No committed submodule?** Add it to the project once (`git submodule add https://github.com/bthos/talaka talaka`) and commit `.gitmodules` and the pointer; the setup script has nothing to find until then.
- **HTTPS, not SSH.** A cloud container has no SSH key; git reaches GitHub over HTTPS through the session's proxy. Use the `https://github.com/…` form of the sync repo there, even if your other devices use `git@github.com:…` — the remote URL may differ per device, the branch is what matters.
- **The sync repo must be attached to the session.** The proxy gives git access only to the repositories the session was started with; a saved secret or token does not help, and the setup script cannot read them anyway. Add `talaka-state` under **Repositories** in the environment's settings (the Default environment has no such list — use an environment of your own) and start sessions with it selected. Without that, `init.sh` reports `sync not set up`, goes on with the templates (exit 0), and the session still starts. `github.com` must be reachable (it is by default for the attached repositories).
- **`--sync=project` in the cloud:** the branch is `tlk/<you>`, and `<you>` comes from git's `user.email`/`user.name`, which in a container are not yours. Pass the branch explicitly (`--sync-branch=tlk/<you>`, the name your other devices use). Whether a cloud session may push to a branch other than its own working branch depends on the environment; check `tlk sync status --fetch` after the first turn.
- **A failing setup script stops the session from starting**, hence the skips for checkouts without the kit. Other `init.sh` flags work as usual — see [Flags reference](#flags-reference).
- **`PROJECT.md`** still needs its test and build commands; `init.sh` prints an `[AGENT ACTION REQUIRED]` block for that.

## Flags reference

Every flag of the kit's scripts. Run any of them with `--help` for the same text. `tlk <action>` is the same as `talaka/kit.sh <action>`, and everything after the action goes to its tool.

### `init.sh`

`talaka/shared/lifecycle/tools/init.sh [FLAGS]` — run from the project root.

| Flag | Effect |
|------|--------|
| `--non-interactive`, `-n`, `--yes`, `-y` | Agent / CI mode: no prompts, defaults accepted, existing files skipped, prints `[AGENT ACTION REQUIRED]` for `PROJECT.md`. |
| `--skip`, `--skip-all` | Skip every existing kit-managed path without prompting (automatic when stdin is not a TTY). |
| `--force`, `--overwrite-all` | Overwrite every existing kit-managed path without prompting, including `PROJECT.md` (reset from the template). |
| `--with-autoresearch` | Set up AutoResearch (eval set, `program.md`, `record-metrics.sh`); an initialised one is always refreshed. |
| `--no-autoresearch` | Skip AutoResearch even if it is initialised. |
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

`enable` options: `--mode=personal|project`, `--remote=URL`, `--create-remote[=NAME]` (create a private repo with `gh`; default `talaka-state`), `--branch=NAME`, `--global` (remember mode/remote in `git config --global`), `--no-auto` (no hooks), `--allow-secrets` (push even if something looks like a token), `--yes`, `-y`.

### `kit.sh` (`tlk`)

| Flag | Effect |
|------|--------|
| `<action> [args…]` | Run one action and exit; the args go to its tool. |
| `--non-interactive`, `-n` | Forwarded to `init`; implied when stdin is not a TTY. |
| `--list-json` | Dump the action registry as JSON. |
| `--help`, `-h` | Print the full reference. |

## Updating the kit

One command (pulls the submodule's **remote** tracking branch, then runs `init.sh` with your usual flags):

```bash
talaka/shared/lifecycle/tools/update.sh --skip          # example: match how you first ran init
talaka/shared/lifecycle/tools/update.sh --non-interactive
talaka/shared/lifecycle/tools/update.sh --no-pull --skip   # submodule already updated; only re-run init
```

Equivalent manual steps:

```bash
git submodule update --remote talaka
talaka/shared/lifecycle/tools/init.sh   # same --skip / --force / etc. as before

git add talaka
git commit -m "chore: update talaka"
```

**What updates automatically:**
- New agents and skills — `init.sh` installs missing paths and refreshes hashes in **`.tlk/.talaka.files`**
- **Locally-improved agents/skills are 3-way merged, not clobbered.** `init.sh` snapshots the kit version it installs as a merge base under **`.tlk/.base/`**; on the next update it merges `local ⨝ base ⨝ new-kit`, so your local edits — Veles autoresearch ratchets, `apply-patches.sh` blocks, hand tweaks — are carried forward and combined with the incoming kit changes. Non-overlapping changes merge silently; a genuine overlap surfaces as a conflict (interactive: `[k]eep-merged / take-[o]urs / take-[t]heirs`; under `--skip`/`--non-interactive` the local copy is kept and the incoming kit is dropped to `.tlk/.conflicts/…` for review). `--force`/`--overwrite-all` still takes the kit version outright. All comparisons are CR-normalized, so a CRLF-vs-LF mismatch no longer shows a one-line change as a whole-file diff.
- Scripts under `talaka/shared/` and the component `tools/` dirs — they ship with the submodule; `git submodule update` brings new versions
- **Your `.tlk/` layout.** When a kit version changes where something lives under `.tlk/`, it ships a migration in `shared/lifecycle/migrations/NNN-<slug>.sh`. `init.sh`, `update.sh` and `teardown.sh` (not `--dry-run`) each run the ones not yet applied first, in order, and records them in `.tlk/.migrations`; each runs once. A migration that fails is reported, left unrecorded and retried on the next run, and the ones after it wait. Kit tools read only the current layout, so a project is migrated rather than read both ways. `000-root-state-into-artefacts` moves `.talaka.cfg` / `.talaka.files` from the project root of very old installs into `.tlk/`; `001-archive-features` moves features archived directly under `.tlk/archive/` into `.tlk/archive/features/`.
- `.tlk/PIPELINE.md` — refreshed in place when you pass `--force` (or answer **o**); `update.sh` warns you if `talaka/templates/PIPELINE.md.template` has changed since last init so you know when a refresh is worth running
- The managed blocks in `CLAUDE.md` and `AGENTS.md` — refreshed in place; everything outside the markers is preserved

**What does NOT update automatically:**
- `.tlk/PROJECT.md` — project-specific config, never touched (use `--force` to reset from the template)
- User content **outside** the managed block in `CLAUDE.md` / `AGENTS.md`
- Paths you keep via **`--skip`** / **`--skip-all`** during updates — unchanged until you overwrite

**Team members:** after pulling, run `git submodule update --init` to sync the submodule to the committed version (no `--remote` needed — that's only for the person pulling the new release).

### Renamed agents and skills

When the kit renames an agent or skill, `init.sh` (so every `update.sh`) installs the new copy and removes the old one, provided it is still exactly what the kit installed (its SHA-256 in `.tlk/.talaka.files`). A copy you edited is kept, with a warning naming the new path: carry your edits over, then delete the old copy — it is no longer git-ignored. `teardown.sh` applies the same rule. The list lives in `KIT_RENAMED_COPIES` in `shared/lifecycle/tools/lib.sh`; so far: `tasks-researching` → `research-briefing`.

### Leftovers from old installs

Kit versions before the Claude-only layout also generated Cursor and GitHub Copilot copies. The kit no longer scans for or deletes them; `update.sh` only warns once if one of these directories is still there. If you never edited them, remove them by hand:

```bash
rm -rf .cursor/agents .cursor/skills .cursor/rules .github/agents .github/instructions
# .github/copilot-instructions.md: delete the block between the talaka markers
#   (<!-- talaka:start --> … <!-- talaka:end -->), or the whole file if the kit created it.
rmdir .cursor .github 2>/dev/null || true   # only if now empty
```

Check `git status` first: anything under those paths that you or your team wrote yourselves is yours to keep.

## Overriding an agent or skill

Edit the installed copy under **`.claude/agents/`** or **`.claude/skills/`**. Once the file content differs from the last kit-installed bytes, its SHA-256 no longer matches **`.tlk/.talaka.files`**, so **`teardown.sh` leaves it in place** (treats it as manually edited).

To refresh from the kit later, remove the file or run **`init.sh`** with **`--overwrite-all`** / answer **o** at the prompt for that path.

```bash
cp talaka/agents/bagnik.md .claude/agents/bagnik.md   # optional: reset from kit, then edit
# Edit .claude/agents/bagnik.md to your needs
```

## Removing the kit

```bash
# Strip managed blocks from CLAUDE.md and AGENTS.md, remove
# kit-installed copies (only where SHA-256 still matches the manifest), strip the
# .claude/.gitignore block, remove .tlk/PIPELINE.md.
talaka/shared/lifecycle/tools/teardown.sh

# Same plus: delete .tlk/PROJECT.md (after y/N confirmation)
# and rmdir .tlk/ if empty.
talaka/shared/lifecycle/tools/teardown.sh --full-clean

# Same as the first plus: deinit and remove the kit submodule.
talaka/shared/lifecycle/tools/teardown.sh --remove-submodule

# Preview without touching anything.
talaka/shared/lifecycle/tools/teardown.sh --dry-run
```

`teardown.sh` is conservative by design:

- **Managed include blocks** — stripped from `CLAUDE.md` and `AGENTS.md`. If the file was a kit-created stub (manifest entry begins with `stub:`) and still matches that stub byte-for-byte, the whole file is removed. Otherwise the file is kept and only the marked block is excised — your custom content survives.
- **`.claude/.gitignore`** — the managed block is stripped; the file is removed if nothing else is left in it (the kit created it), otherwise your entries are untouched. `.tlk/.gitignore` stays with the rest of `.tlk/` (`--full-clean` removes it with the directory). A legacy block in the root `.gitignore` is stripped too.
- **Agent / skill copies** under `.claude/` — deleted only when the on-disk SHA-256 still matches the value recorded in `.tlk/.talaka.files`. Files you edited by hand are left alone (the script reports them as "modified locally").
- **`.tlk/PIPELINE.md`** — same SHA-256 check.
- **`.tlk/PROJECT.md`** — kept by default (it has your project config); removed only with `--full-clean` (and only after a y/N prompt unless `--yes` is passed).
- **`.tlk/{memory,features,archive,proposed-patches}/`** — never touched by teardown. They are your project's runtime state.
- **`.tlk/scratch/`** — swept by `--full-clean`. Pure ephemera (commit messages, PR bodies, large request payloads) with no user state.
- **`.tlk/dashboard/`** — swept by `--full-clean`. A snapshot of the rest of the tree, rebuilt by one command.
- **Synced `.tlk/`** — the sync hooks are removed; `.tlk/.git` (your synced history) and its `.git/info/exclude` line stay, and so does `PROJECT.md` even with `--full-clean` — deleting it here would delete it on your other devices at the next sync. `tlk sync disable --purge` stops syncing for good.
- **The `tlk` launcher** — kept: it serves every project on the machine. `install-cli.sh --remove` deletes it.

## Dashboard

Everything the agents write down is also something you may want to look at: what waits for you, where each feature stands, what it cost, what the memory now holds, whether Veles is improving anything. The dashboard is one static page that reads `.tlk/` and `wiki/` and shows it. No server, no build step, nothing to install.

```bash
bash talaka/dashboard/tools/snapshot.sh --open      # or: talaka/kit.sh dashboard
```

| View | Shows |
|------|-------|
| **Today** | What needs you: STOP returns, fix loops that are not converging, blockers, open deferred decisions, proposed patches, update conflicts, paused goals, a stale price table, unfiled kit issues. Each with the command that resolves it. Also spend, usage limits with the statusline's pace rule, and the latest handoff entries. |
| **Work** | Features as a board by pipeline stage, or as a timeline of handoff entries (fix loops and STOPs marked). Goals with status, pause reason and resume point; audits, maps and investigations. |
| **Cost** | Spend per day stacked by worker, per feature and goal, per worker. Measured rows only; estimated rows hatched, unmeasured rows counted but never priced. |
| **Memory** | Curated facts as a graph (entities as hubs, supersedes as arrows, hardened rules ringed), as a decision timeline, or as a filterable list. The promotion funnel and the L1 hot state. |
| **AutoResearch** | Composite per round for each ratcheted target, accepted and rejected rounds with their reason. |
| **Wiki** | The `[[wikilink]]` graph with orphans and broken links, and a reader with backlinks. |
| **Map** | One canvas across all of it: which feature produced which decision, which decision hardened into which agent prompt, which wiki page explains it. |
| **Settings** | Every parameter and built-in assumption the kit works with — environment settings, `PROJECT.md` fields, values in other files (λ), command-line defaults and fixed thresholds (STUCK after 48 h, `mem:stale` after 24 h, L2 compaction after 7 days, …) — grouped by area, with the value in effect here, where it comes from, the default, a *changed* mark, where to change it and what reads it. Filter: all / changeable / changed / fixed. |
| **Files** | Every file in the snapshot, unparsed. Nothing the kit writes is out of reach. |

Any object opens the same side panel, and everything in it links onward. `Ctrl K` searches titles, facts, wiki pages and file paths, and on request the text of every file.

**How it stays current.** `snapshot.sh` writes `.tlk/dashboard/`: the page, a `manifest.js` listing every file, and one `data/c<N>.js` per text file holding that file verbatim (escaped for a JS string, never truncated or summarised). A browser opening a page from disk cannot read the files next to it, but it can load scripts; that is the whole trick. Runs are incremental — only files whose size or mtime changed are rewritten — and once the snapshot exists, `memory/tools/tick.sh` (the memory Stop hook) refreshes it after every session. The open page re-reads the manifest every 30 seconds.

**Live mode.** In Chrome or Edge, *Snapshot* in the top bar switches to reading the project folder directly through the File System Access API: pick the project root once, and the page re-reads it every 5 seconds. The folder handle and a text cache keyed by path, size and mtime live in the browser's IndexedDB; both are rebuilt from the files whenever they are missing.

**Where Settings comes from.** The kit's knobs live in one registry, **`shared/config/parameters.tsv`**: name, kind, default, unit, area, where to change it, what reads it, and its effect. `snapshot.sh` writes it to `params.js`, together with the values of its environment settings found in `.claude/settings.local.json`, then `.claude/settings.json`, then the snapshot's own environment. Only registered names are read from those files, so nothing else in them (an API token in `"env"`, say) reaches the page. `PROJECT.md` and `program.md` values are read by the page itself, so they are live in Live mode. A lint test (`tests/lint/parameters.test.sh`) fails when the code reads a `TALAKA_*` setting, or `PROJECT.md` gains a field, that the registry does not list.

**What it never does.** It is read-only: every action is a command to copy. It makes no network requests; every style, script and chart is inside `dashboard/viewer.html`. It does not estimate: a number shown is a number some file contains.

Logs and memory written before this kit version carry less, and the page says so where it matters. A handoff header with a time but no date (`## 14:32 …`) gets its date inferred from the log's modification time, marked `≈`. A curated fact with `entities: []` and a daily-file `source:` gets both read back from the L2 entry it came from.

## Self-improving agents

The kit ships a three-layer self-tuning system so installed agents adapt to your project over time. All three layers are **opt-in** and never overwrite manual edits.

| Layer | What it does | Trigger |
|-------|--------------|---------|
| **1. Probe** | `shared/project/tools/probe-project.sh` writes `.tlk/PROJECT_PROFILE.md` (stack, frameworks, test/build commands, conventions). All skills read it before starting. | `talaka/shared/lifecycle/tools/init.sh --tune` (or run `probe-project.sh` directly) |
| **2. Lesson distillation** | After each archived feature, `shared/learning/tools/distill-lessons.sh` turns `LESSONS.md` files into structured entries across the **memory tree** (see below). With `--target=agents` it also proposes targeted patches to specific agent files; review with `shared/learning/tools/apply-patches.sh`. | Manual: `distill-lessons.sh --target=both` |
| **3. AutoResearch ratchet (Veles)** | `talaka/autoresearch/` — `program.md` (invariants + composite formula `accuracy − 0.3·cost`), `generate.md` + `judge.md` (the variant generates a candidate per eval entry; LLM-as-judge scores it), `eval-set/` (auto-built from archive), `run.sh` (mutate → generate → judge → ratchet). Veles only accepts mutations that don't regress the composite metric and never edits tests, eval-set, or the judge. Mutation prompts now retrieve **prior rejected variants** and **top memory hits** before proposing — the **Karpathy AutoResearch** pattern that prevents reproposing already-failed ideas. | After Zlydni archive (auto, 2 rounds) or manual: `talaka/autoresearch/run.sh --rounds=N` |

### Measured cost, not estimated cost

The composite metric Veles ratchets on is `accuracy − λ·cost`. That only means anything if the cost term is real, so nothing in the metrics path is allowed to guess:

| Tool | What it does |
|------|--------------|
| `collect-usage.sh` | Reads the per-message `usage` blocks out of the Claude Code session transcript — input, output, 5-minute cache writes, 1-hour cache writes and cache reads, per model. Includes the session's subagent transcripts (`<session>/subagents/*.jsonl`); given `--agent`, counts only the subagent that made that agent's `--mark-start` call. Matches the project on Windows whether the path reads `/c/…` or `C:\…`. Exits 3 rather than return a number it could not measure. |
| `pricing.json` | Prices per model **and per token kind**. The two cache-write TTLs are priced differently (1.25× and 2× input), so folding them together understates a Claude Code session badly. Carries `_source_url`, `_fetched` and `_verified`. |
| `fetch-pricing.sh` | Rewrites `pricing.json` from Anthropic's published price list. Run it before trusting a dollar figure; `--check` exits 4 when the table is stale. |
| `record-metrics.sh --mark-start` → `record-metrics.sh` | The first call, on entry, writes the start time to `.tlk/autoresearch/runs/.start-<agent>`; the second reads it as `--since`, derives `--wall-ms`, writes the row and tags it `"source":"measured"`. Without a start the row is `"estimated"` (a caller's assertion) or `"none"` — and only `measured` rows feed the composite. |
| `analyze-metrics.sh` | Reads the rows back. Ranks agents and skills by measured cost against the accuracy it bought, names the one with composite headroom, and prints how old the price table is. Veles runs this before picking a target. |

These tools are copied into `.tlk/autoresearch/tools/`. `run.sh --init` (which `init.sh` re-runs on every kit update) refreshes a copy that is still exactly what an earlier kit shipped, and keeps one the project has edited.

Every agent and skill prompt marks its start this way — never with a `start=$(date +%s)` shell variable, which does not survive between tool calls — and none of them estimates its own token use. An agent's guess about itself is not evidence, and a ratchet fed guesses optimises for whichever worker guessed highest.

The statusline is on the same footing: session cost, context percentage, and the 5-hour / 7-day / spend limits all come from the JSON Claude Code hands the status line on stdin. The kit renders them; it does not compute them. Reading that JSON takes **`jq`, a hard dependency of the statusline** (unlike the test suite, where it is optional): `install-statusline.sh` refuses to install without it, and if jq later goes missing the bar shows a one-line install hint instead of the status.

The limits render as a pace badge and one bar per window: `▼ slow-down·7d | 5h ▓▓▓░┆░░░ 30% ↻ 2h | 7d ▓▓▓┆▓░░░ 60% ↻ 4d`. Each bar is 8 cells, drawn like the context bar. The fill is quota used, rounded up to whole cells; the `┆` takes the place of the cell that the elapsed share of the window falls into, so fill past the `┆` means spending faster than the window refills. The badge — `▲ speed-up`, `● normal`, `▼ slow-down`, `■ stop`, suffixed with the window that decided it — comes from **`talaka/statusline/tools/pace.sh`**, and so does the coordinator's pace: the statusline writes the measured limits to `.tlk/usage.env` on every render, and the coordinator runs `pace.sh` before each routing decision to decide whether to parallelise read-only steps, hold back optional ones, or stop cleanly with a resume point (`PIPELINE.md` → *Pace*). Without the statusline there is no measurement, and the coordinator runs at normal pace. Thresholds are set in `.tlk/PROJECT.md` → `Pace thresholds`.

### Memory layers

Memory is organised as a five-layer tree modelled on **OpenClaw's self-evolving memory** (with all four of its known gaps explicitly closed). All layers are plain Markdown — `git diff`-able, hand-editable, no DB.

| Layer | Path | Purpose |
|-------|------|---------|
| **L0 — Enforcement** | `agents/*.md`, `skills/*/SKILL.md`, `autoresearch/program.md` | Hardened behavioural rules. Mutated only via `apply-patches.sh` or Veles. |
| **L1 — Hot State** | `.tlk/SESSION-STATE.md` | Active feature, active agent, in-flight decisions. Auto-cleared after 24h by `memory/tools/rollover.sh`. |
| **L2 — Daily Memory** | `.tlk/memory/YYYY-MM-DD.md` | Append-only log; agents write here as they work. |
| **L3 — Long-term structured** | `.tlk/memory/{preferences,system,projects,decisions}.md` | Curated facts grouped by entity type with explicit `id`, `decided`, `entities`, `supersedes` fields. |
| **L4 — Root summary** | `.tlk/MEMORY.md` | ≤2 KB index regenerated by `memory/tools/promote.sh`. **Read first** by every skill. |
| **L5 — Semantic recall** | `memory/tools/search.sh` (+ optional `search.py`) | TF-IDF / TF-IDF-cosine top-k retrieval over every layer. |

**Promotion state machine** (`memory/tools/promote.sh`):

```
observed → logged (L2) → curated (L3, 2-strike rule) → hardened (L0 patch) → stable
```

- **Writing memory:** agents call **`memory/tools/log.sh`** (append a structured L2 entry + auto-run promote — every time for `--confidence high`, at most once per `TALAKA_MEMORY_PROMOTE_INTERVAL` seconds, default 900, for medium/low) and **`memory/tools/session.sh`** (set L1 active feature / agent / in-flight decisions) rather than hand-editing YAML — the deterministic seam that actually keeps the tree filled.
- **Single-shot curation:** a `--confidence high` entry promotes to L3 **immediately** (the schema treats `high` as a rule). Medium/low entries wait for the 2-strike rule below.
- **2-strike rule:** if the same fact appears in two daily files it auto-promotes to L3 with `confidence: medium` (no manual curation required).
- **Temporal awareness:** every L3 entry has `decided:`. New entries can declare `supersedes: mem_<id>`; the resolver tags the older entry `[superseded by …]` (no silent overwrites — the past is preserved).
- **Custom ontology:** fixed `entity_type` set (`person | project | file | tool | library | pattern | anti-pattern | decision`) gives `memory/tools/search.sh` and skills a stable contract.
- **Mandatory write checklists** in every skill prompt close OpenClaw's "agent forgets to remember" gap — agents now have explicit triggers for when to append to L2.
- **Hardening:** `memory/tools/promote.sh --propose-hardening` writes proposed agent patches to `.tlk/proposed-patches/<agent>.md`; `shared/learning/tools/apply-patches.sh` lands them with manifest hash refresh.

**Common operations:**

```bash
# Initialise (idempotent; runs automatically inside init.sh)
talaka/memory/tools/init.sh

# Search
talaka/memory/tools/search.sh "auth flow"
talaka/memory/tools/search.sh "auth flow" --layer l3 --top-k 10

# Write memory (agents call these; you can too)
talaka/memory/tools/log.sh --type decision --confidence high "Adopt trunk-based dev."
talaka/memory/tools/session.sh feature 2025-06-03-login
talaka/memory/tools/session.sh decision "Chose device flow over PKCE."

# Curate + roll over (log.sh runs promote for high-confidence writes, and at most every 15 min otherwise)
talaka/memory/tools/promote.sh
talaka/memory/tools/promote.sh --propose-hardening
talaka/memory/tools/rollover.sh
talaka/memory/tools/tick.sh          # promote + rollover in one call
```

Python TF-IDF (`memory/tools/search.py`) is used automatically when `python3` + `scikit-learn` are available; otherwise the pure-bash search runs with no extra dependencies.

### Scheduling regular maintenance

Two things benefit from running on a schedule. **`promote.sh`** already runs from `log.sh` (on every high-confidence write, and at most every 15 minutes otherwise), so the main *time-based* work is **`rollover.sh`** (clears L1 `SESSION-STATE.md` after 24 h idle; compacts L2 daily files older than 7 days). **`tick.sh`** runs promote + rollover together, so scheduling `tick.sh` once a day covers everything. (AutoResearch's `autoresearch/run.sh` is optional and only worth scheduling if you want continuous self-tuning.)

Pick **one** of the options below — they are alternatives, not all required. Each runs from the **project root** and honours `ARTEFACTS_DIR`.

**Option 1 — Claude Code hook (no OS scheduler).** Runs the tick whenever a session/subagent stops. Install it with `talaka/memory/tools/memory-hook.sh` (it lands in `.claude/settings.local.json`), or add it by hand there (or via the `/update-config` skill):

```json
{
  "hooks": {
    "Stop": [
      { "hooks": [ { "type": "command",
        "command": "talaka/memory/tools/tick.sh >/dev/null 2>&1 || true" } ] }
    ]
  }
}
```

**Option 2 — cron (Linux / macOS / Windows Git Bash / WSL).** `crontab -e`, then (adjust the path to your project):

```cron
# Daily at 03:00 — memory promote + rollover
0 3 * * *  cd /path/to/your-project && talaka/memory/tools/tick.sh >> .tlk/memory/tick.log 2>&1
```

**Option 3 — macOS `launchd`** (if you prefer it to cron). Create `~/Library/LaunchAgents/dev.talaka.tick.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>dev.talaka.tick</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string><string>-lc</string>
    <string>cd /path/to/your-project &amp;&amp; talaka/memory/tools/tick.sh</string>
  </array>
  <key>StartCalendarInterval</key><dict><key>Hour</key><integer>3</integer><key>Minute</key><integer>0</integer></dict>
</dict></plist>
```

Then `launchctl load ~/Library/LaunchAgents/dev.talaka.tick.plist`.

**Option 4 — Windows Task Scheduler** (runs `tick.sh` through Git Bash). In an elevated PowerShell:

```powershell
$bash = "C:\Program Files\Git\bin\bash.exe"
$proj = "C:\path\to\your-project"
schtasks /Create /SC DAILY /ST 03:00 /TN "Talaka tick" `
  /TR "`"$bash`" -lc 'cd \"$proj\" && talaka/memory/tools/tick.sh'"
```

> Cron/launchd/Task Scheduler run with a minimal environment — always `cd` into the project root first (as shown) so relative paths like `.tlk/` resolve, and use the **absolute** path to `bash` on Windows.

#### Scheduling AutoResearch (optional, advanced)

Unlike the memory tick, **`autoresearch/run.sh` is not a good fit for a frequent unattended schedule** and is intentionally left off the default list:

- It makes **LLM calls** (mutation, then per eval entry and per variant a generation and LLM-as-judge) — real token cost per round. Generations and verdicts are cached, so an unchanged baseline is not paid for twice.
- It **mutates your installed agent/skill files** (L0). The ratchet only accepts non-regressing changes, but it still rewrites files unattended.
- It needs a non-empty **eval-set** (built from archived features) to have anything to score against.

By design it runs **after a Zlydni archive** (auto, 2 rounds) or **manually** (`talaka/autoresearch/run.sh --rounds=N`). That event-driven model is usually what you want. If you nonetheless want a periodic run, schedule it **infrequently** (e.g. weekly, off-hours), capture logs, and review the accepted mutations:

```cron
# Sundays at 04:00 — 3 self-tuning rounds, logged (review the diffs afterwards)
0 4 * * 0  cd /path/to/your-project && talaka/autoresearch/run.sh --rounds=3 >> .tlk/autoresearch/runs/cron.log 2>&1
```

The same launchd / Windows Task Scheduler / Claude-hook mechanisms above work too — just point them at `autoresearch/run.sh --rounds=N` instead of `tick.sh`, and prefer a **weekly** cadence. (A `Stop` hook would fire it far too often.) `run.sh` no-ops cleanly when the eval-set is empty, so a scheduled run before you've archived any features does no harm.

> **Relocate the artefacts directory.** Install with `init.sh --artefacts-dir=<dir>` (default `.tlk`). The choice is saved as `ARTEFACTS_DIR` in `.claude/settings.local.json` → `env`. Claude Code passes that to every agent tool call, hook and the statusline, and `kit.sh`, `init.sh`, `update.sh`, `teardown.sh`, `validate-config.sh` and `bump-version.sh` read it even when the variable is unset. The CLAUDE.md / AGENTS.md block tells agents to read `.tlk/` in their prompts as `<dir>/`. In a terminal, call other scripts through `kit.sh` or with the variable set (e.g. `ARTEFACTS_DIR=.ai/talaka talaka/memory/tools/search.sh "auth"`). To move an existing install, `mv` the folder first and re-run `init.sh --artefacts-dir=<new>`. Without that move, `init.sh` refuses to start a second tree. `teardown.sh` forgets the saved location only once the folder is gone.

**Initialise AutoResearch:**

```bash
talaka/autoresearch/run.sh --init
```

This builds `talaka/autoresearch/eval-set/*.md` from existing archived features. Without an eval-set Veles cannot ratchet (it has no evidence). Cmok and Bagnik append per-run cost+accuracy to `.tlk/features/<f>/metrics.jsonl` and `talaka/autoresearch/runs/cost.jsonl` via `autoresearch/tools/record-metrics.sh` — the data Veles uses to compute the composite.

**How a round is scored.** Each eval entry holds the acceptance criteria (`## Requirements`), the task the agent was given (`## Input`: the archived `spec.md`, between `<!-- tlk:input:… -->` markers) and the build's QA evidence (`## Reference output`, for people only). For the baseline and then the proposal, `autoresearch/tools/generate.sh` runs the variant headless on each entry's input and writes a candidate to `.tlk/autoresearch/variants/<round>/outputs/<variant>/`. `judge.sh` then scores that candidate against the requirements. The reference output is never scored: it does not depend on the variant, so scoring it measured only judge noise (#21). Entries built before `## Input` existed use their requirements as the task.

The default generator is `claude -p --output-format json` with read-only tools (`Read`, `Grep`, `Glob`) and `--model` from the variant's front-matter, so a model swap is really tested. Its JSON carries the CLI's own `total_cost_usd`, which becomes the measured cost term: the mean cost per entry, divided by the p95 of measured runs in `runs/cost.jsonl` (or by the round's dearer variant when there is no history), capped at 1. A generator that prints plain text has no measured cost, and then the cost term is dropped for both variants (invariant 10); it is never estimated.

```markdown
- **Generator command:** `claude -p --output-format json --allowedTools Read,Grep,Glob`   # stdin prompt → text or Claude JSON
```

**Override the judge model** in `.tlk/PROJECT.md`:

```markdown
- **Judge command:** `claude -p --allowedTools ''`   # default (Haiku-class)
```

Set this to any CLI that accepts the prompt on stdin and emits a single `0` or `1` to stdout (e.g. `gemini -p`).

**The verdict is sampled, so the judge asks more than once.** A model can answer `0` then `1` on byte-identical inputs. `judge.sh` therefore asks the judge **N times (default 3)** and returns `1` only if **every** sample says `1`. Disagreement between samples is uncertainty, and `judge.md` rule 5 makes uncertainty a `0`. The first `0` ends the run, so a failing pair costs one call. Verdicts are cached in `.tlk/autoresearch/judge-cache/`, keyed on the full prompt (`judge.md` + requirement + output), the judge command and N, so identical inputs return an identical verdict and an unchanged baseline is not paid for twice. `--no-cache` bypasses the cache; `--json` prints the votes (`{"verdict":0,"votes":[1,1,0],"samples":3,"cached":false}`).

```markdown
- **Judge samples:** `3`   # 1..15; --samples N overrides per call
```

N lives in `PROJECT.md` next to the judge command rather than in `settings.json` `"env"`: that env reaches only Claude's own tool calls, so a ratchet run from a terminal would score with a different N than the same run from an agent.

## Knowledge wiki (knowledge-curating)

`/knowledge-curating` maintains an LLM-owned wiki at **`wiki/`** (project root) — [Karpathy's LLM-wiki pattern](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f): instead of re-reading raw documents at every query, the model incrementally builds a persistent, interlinked markdown wiki that sits between you and the sources, so knowledge **compounds** across sessions.

Three layers: `sources/` (raw, immutable), `pages/` + `index.md` + `log.md` (LLM-owned), `SCHEMA.md` (conventions — amendable per project). Three operations:

```
/knowledge-curating ingest <file|url>     # land the source, write/update 10-15 cross-linked pages, update index + log
/knowledge-curating query "<question>"    # answer from the wiki with citations; persist nontrivial synthesis as a page
/knowledge-curating lint                  # contradictions, stale claims, orphans, broken wikilinks, index drift
```

Bootstrap with `.claude/skills/knowledge-curating/new-wiki.sh`. The wiki lives at the **project root** (`wiki/`), deliberately outside the per-developer, git-ignored `.tlk/` tree — it is **committed** knowledge, kept under ~100k tokens so direct reading beats retrieval machinery (no vector DB). Memory holds facts about *the project*; the wiki holds knowledge distilled from *sources*. (Override its location with `TALAKA_WIKI_DIR`.)

## CLI factory (cli-designing)

`/cli-designing <api-name|spec|url>` designs an **agent-native CLI** for any API, following the [CLI Printing Press](https://github.com/mvanhorn/cli-printing-press) methodology: find the API's **Non-Obvious Insight** (its secret identity beyond the marketed purpose), absorb the feature set of every competing tool (table stakes are Priority 1 — the anti-gaming rule), classify the domain archetype, and design ~10–15 deep commands instead of a wrapper per endpoint — including local persistence (SQLite + FTS for high-gravity resources) and compound insight commands (`sync`, `search`, `stale`, `health`, …).

The skill is design-only and plugs into the normal pipeline: it bootstraps `.tlk/features/YYYY-MM-DD-cli-<slug>/` (via `.claude/skills/cli-designing/new-cli.sh`) with `research-brief.md`, `design.md` (the agent-native contract: typed exit codes `0/2/3/4/5/7`, `--json`/`--compact`/`--dry-run`/`--stdin`, auto-JSON when piped, bounded output), and `scorecard.md` — a two-tier 100-point QA contract. Then it hands off to `/architecture-planning`; **Bagnik gates code QA at ≥85/100** with mechanical verification layers (scorecard → dogfood → proof-of-behaviour → optional read-only live smoke test).

## Goal loop (`/loop` + `.claude/loop.md`)

The feature pipeline answers *build this thing*. The goal loop answers everything else the kit can do and rarely gets asked to — and that gap is the point: mapping, drift audits, assumption challenges, pre-planning research and the Veles ratchet are the techniques that sit unused because no one thinks to invoke them by name.

The entry point is Claude Code's bundled **`/loop`**. Given no prompt — `/loop` (self-paced) or `/loop 30m` (fixed interval) — it runs **`.claude/loop.md`** on every iteration; `/loop <prompt>` ignores the file. `init.sh` installs only that protocol file and defines no `/loop` or `/goal` command of its own, so the built-ins are never shadowed. (`/goal <condition>` is a separate built-in: it keeps a session working until a condition holds and does not read `loop.md`.) The loop first settles which goal to work: it resumes the one open goal under `.tlk/goals/` — one with no `summary.md`, or whose `summary.md` says `Status: paused` (a stall, a spent budget or a blocker stops the loop without finishing the goal; only `Status: done` closes it) — asks which one when there are several, and asks for an objective when there are none (*improve this codebase — nothing above P2 left in the audit*, *find the architecture gaps, stop at a plan*, *ratchet the agents — one Veles round, then report*). One goal in, many iterations out; each iteration is *assess → pick ONE technique → invoke it → read the return entry → log → decide*. Artifacts land in `.tlk/goals/<date>-<slug>/` (`goal.md`, `handoff-log.md`, `summary.md`, `metrics.jsonl`), which `.tlk/.gitignore` already covers.

It obeys the same routing rule as the pipeline — the coordinator invokes, workers return — and it cannot write code except through `@cmok` → `@bagnik` → `@zlydni`. Stop conditions are explicit: definition of done met, budget spent, two iterations with nothing new, or the same finding failing twice.

It is safe to leave running. `/loop 8h` over an open goal runs read-only and self-improving techniques only — never a build, never a commit — and leaves a log rather than a surprise. A nightly wake refreshes `pricing.json`, reads `analyze-metrics.sh --report`, and hands Veles the costliest prompt with accuracy headroom. `/loop` fires only while the session is open, and a recurring loop expires after seven days. Use a Desktop scheduled task when the session will not stay open.

## Kit issues (field reports)

The agents running the kit are the only ones who see it misbehave in a real project: a hook that takes a minute on Git Bash, a tool that cannot measure and leaves a number to be guessed, an artifact written one directory off. Every worker prompt, and `.tlk/PIPELINE.md` → *Kit issues*, tells them to **report it instead of working around it in silence**:

```bash
talaka/shared/feedback/tools/kit-issue.sh add --kind slow --title "log.sh takes ~40s per write" \
  --what "…" --expected "…" --evidence "time: 41.2s, 40.8s" --by cmok
```

Entries land in `.tlk/kit-issues.md` (git-ignored). Repeats bump a `Seen:` count instead of duplicating. `slow` and `hang` reports are refused without a measured `--evidence`. Paths under the project root and `$HOME` are redacted.

A proposal is not a defect, so it has its own kind: `add --kind idea --title … --problem … --proposal … [--acceptance …]` needs no `--what`/`--expected` and no evidence, and is filed as `[idea] <title>` with Problem / Proposal / Acceptance sections, so maintainers can triage ideas apart from field reports. An `--evidence-file` keeps the end of an error log or the start of an idea's write-up, and says how much it left out.

Nothing leaves the machine on its own. When a pipeline stops or ends, the coordinator lists pending entries and asks you once whether to file them. `kit-issue.sh sync` fetches every kit issue, open and closed, so a report already filed from another session or clone is linked rather than filed again, and `add`/`list` flag likely duplicates by key words. `kit-issue.sh submit KI-001` previews the exact issue body and any similar existing issues. Only `submit KI-001 --confirm`, after you approve, runs `gh issue create` on `github.com/bthos/talaka` (override with `TALAKA_ISSUES_REPO`). `dismiss` and `link` cover "not a kit problem" and "filed by hand / commented on an existing issue". The `kit.sh` menu lists them under *Kit issues*.

## Feature artifacts

All feature work lives under `.tlk/`:

```
.tlk/
├── features/
│   └── YYYY-MM-DD-feature-name/   ← active feature (spec, UX, tech plan, handoffs)
└── archive/
    ├── features/
    │   └── YYYY-MM-DD-feature-name/   ← completed features (moved by Zlydni after commit)
    └── debug/
        └── YYYY-MM-DD-slug/           ← closed investigations (moved by Yaga)
```

The archive keeps one folder per kind, and the kit's tools read only this layout. Features archived before it, directly under `.tlk/archive/`, are moved into `archive/features/` by migration `001-archive-features` on the next `update.sh` (or one run of `init.sh`). A name that already exists under `features/` is left in place with a warning, never merged or overwritten.

requirements-eliciting creates the feature folder automatically when starting a new spec.

## Side-tasks

A small bug raised mid-feature, a stale test, a chore, a live-session investigation: work too small for a spec, too real to do silently inside whatever feature is open. Done inside the active feature, it was misattributed, archived with an unrelated feature (root cause and known gaps included), invisible to `feature-status.sh`, and ambiguous for Bagnik and Zlydni. A side-task gives it a lane of its own:

```
.tlk/
├── side-tasks/
│   ├── INDEX.md                       ← regenerated: id, status, kind, related feature, open gaps
│   └── YYYY-MM-DD-slug/               ← ST-NNN
│       ├── brief.md                   ← one screen: kind, status, trigger, scope, acceptance, non-goals
│       ├── handoff-log.md             ← the pipeline's entry format
│       └── outcome.md                 ← root cause, verification, known gaps — required to close
└── archive/side-tasks/YYYY-MM-DD-slug/   ← closed or promoted; never inside a feature
```

- **Intake.** When you ask for something unrelated to the active feature, the coordinator opens a side-task before acting and says so in one line. The feature's log gets at most a one-line pointer.
- **Route.** `@cmok` (focused tests, writes root cause and known gaps) → `@bagnik` *side-task gate* (build plus **one** full-suite run for a whole batch of side-tasks, verdict recorded on each) → `@zlydni` (one commit per side-task, staging only its Scope, `ST-NNN` in the message) → `close`. No spec, UX or architecture phase: the brief replaces them.
- **Close** refuses until the task is committed (or `--no-commit` for an investigation) and `outcome.md` has a root cause, a verification and a known-gaps section.
- **Promotion.** A side-task that changes a contract, needs UX, or outgrows the **Side-task promotion** thresholds in `PROJECT.md` (default `files=5 areas=2 gaps=3`) becomes a feature with `side-task.sh promote ST-NNN <slug>`, seeded with the brief, outcome and log.
- **Visibility.** `side-task.sh status` (also `kit.sh` → *Side-tasks*) lists open and verified-but-uncommitted tasks and every open known gap, closed tasks included. The statusline shows `ST: 2 open · 1 uncommitted`, and `feature-status.sh` says when side-tasks are in flight. A side-task path is a valid `record-metrics.sh --feature`, so its cost is measured.

Full protocol: `.tlk/PIPELINE.md` → *Side-tasks*.

## Invocation reference

| What | How |
|------|-----|
| Work a goal in iterations (not a build) | `/loop` or `/loop <interval>` — no prompt, so it runs `.claude/loop.md` |
| Write or update spec | `/requirements-eliciting` |
| Design UX | `/ux-designing` |
| Create UX mockups | `/mockups-creating` |
| Build the design system from code / Figma / brand assets | `/design-generating` |
| Generate a Storybook for `/design-sync` (Claude Design) | `/storybook-generating` |
| … and make every story a test the suite runs | `/storybook-generating --with-tests` |
| Visual regression check / accept screenshot diffs | `/screenshots-testing` (`setup`, `check`, `accept <ids>`) |
| Set up data mocks fitted to the stack (MSW, WireMock, Prism, mockd, …) | `/data-mocking` |
| … recommend the tool only, install nothing | `/data-mocking --plan` |
| Set up an E2E harness / add E2E specs / audit one | `/e2e-testing` (`setup`, `add <flows \| ACs>`, `audit`) |
| Architecture & tests | `/architecture-planning` |
| Run test gate or code QA | `@bagnik` |
| Build | `@cmok` |
| Write docs | `@mokash` |
| Investigate a hard bug (hypothesis) | `/bugs-diagnosing` |
| Investigate a hard bug (instrument + observe + strip) | `@yaga` |
| Ingest / query / lint the knowledge wiki | `/knowledge-curating` |
| Design an agent-native CLI for an API | `/cli-designing` |
| Map an unfamiliar codebase | `/codebase-mapping` |
| Audit a file corpus for consistency drift | `/consistency-auditing` |
| Adapt an external pattern into the project | `/patterns-adapting` |
| Research a task before planning it | `/research-briefing` |
| Build or improve an agent/skill prompt | `/prompts-building` |
| Stress-test an approach / challenge assumptions | `/assumptions-challenging` |
| Same, from several angles in parallel (hard-to-reverse decisions) | `/assumptions-challenging lenses` |
| Audit new docs for stock LLM phrasing (list, no rewrite) | `/prose-auditing [base \| files]` |
| Commit | `@zlydni` |

These are **coordinator vocabulary**: you type them to start a step, and the coordinator uses them to route. Agents never invoke each other — when one names `@cmok` in its output it is recommending, not calling.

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
| `.claude/skills/research-briefing/new-research.sh <slug>` | research-briefing | Creates `.tlk/features/YYYY-MM-DD-research-<slug>/` with `research-brief.md` (verified findings + single recommended approach) and `handoff-log.md` |

### Shared tools

| Script | What it does |
|--------|-------------|
| `talaka/shared/project/tools/bump-version.sh patch\|minor` | Bumps version in all files listed in `.tlk/PROJECT.md` (Cmok uses `patch`, Zlydni uses `minor`) — run from project root |
| `talaka/shared/project/tools/validate-config.sh` | Checks `.tlk/PROJECT.md` for unfilled `<placeholder>` values — run after `init.sh` |
| `talaka/shared/project/tools/feature-status.sh` | Shows pipeline status for active features in `.tlk/features/` |
| `talaka/shared/side-tasks/tools/side-task.sh new\|status\|set\|close\|promote\|path\|index` | Side-tasks — small tracked work outside any feature in `.tlk/side-tasks/`. See *Side-tasks* above. |
| `talaka/dashboard/tools/snapshot.sh [--open] [--full] [--quiet]` | Writes the dashboard snapshot to `.tlk/dashboard/` (incremental; `--full` rewrites every chunk) and optionally opens it. See *Dashboard* above. |
| `talaka/statusline/tools/pace.sh [--delay]` | Usage-limit pace for the coordinator: `mode=speed-up\|normal\|slow-down\|stop` from the snapshot the statusline writes (`.tlk/usage.env`); `--delay` prints a `/loop` wake delay for that mode. Exit 4 = not measured, run at normal. See `PIPELINE.md` → *Pace*. |
| `talaka/shared/feedback/tools/kit-issue.sh add\|list\|show\|submit\|link\|dismiss` | Field reports about the kit itself: agents record slow/hanging scripts, fabrication pressure, misplaced artifacts in `.tlk/kit-issues.md`; `submit` previews, `submit --confirm` files a GitHub issue after the user agrees. See *Kit issues* above. |
| `talaka/shared/debug/tools/debug-log-server.py` | Local debug log server (Python 3 stdlib, loopback only). Captures runtime probes from instrumented code into `<investigation>/runtime.jsonl`. Endpoints: `/log`, `/console`, `/network`, `/tail`, `/stream`, `/shutdown`. |
| `talaka/shared/debug/tools/debug-log-server.sh` | Degraded `nc`-based fallback when `python3` is unavailable. Same investigation contract, no SSE. |
| `talaka/shared/debug/tools/debug-strip.sh <id>` | Removes every line carrying the `DEBUG:<id>` sentinel. Self-blocks (non-zero exit) if residue remains. |

### Lifecycle scripts

| Script | What it does |
|--------|-------------|
| `kit.sh` | **Recommended human entry point.** Stage-aware interactive launcher. Detects install state (not installed / needs config / ready) and surfaces only actions that make sense at the current stage: `init`, `probe`, edit + `validate` `PROJECT.md`, `update`, `teardown`, feature `status`, the `dashboard`, memory `search`, version `bump`, memory `rollover` / `promote`, `distill` lessons, apply `patches`. Press `h` inside the menu for one-line descriptions. |
| `shared/lifecycle/tools/init.sh` | Sets up `.tlk/`; copies agents to `.claude/agents/` and skills to `.claude/skills/`; manages include blocks in `CLAUDE.md` and `AGENTS.md`; writes `.tlk/.gitignore` and `.claude/.gitignore`; maintains **`.tlk/.talaka.files`**. |
| `shared/lifecycle/tools/doctor.sh` | Checks the tools the kit needs: bash ≥ 4, git, sha256sum/shasum (required), jq (recommended), and python3, gh, claude (optional). `--install [TOOL…]` installs missing ones through the system package manager without ever prompting for a password. `--allow-download` adds a fallback that downloads jq's official binary, checked against a pinned SHA-256, into a user bin dir. Exit 4 means the user has to run the printed command. Also `kit.sh doctor`. |
| `shared/lifecycle/tools/update.sh` | `git submodule update --remote` for the kit, then re-runs `shared/lifecycle/tools/init.sh` with the same arguments you pass (optional `--no-pull` to skip the fetch). Warns once if `.cursor/` or `.github/` copies from a pre-Claude-only install are still present (it does not remove them — see [Leftovers from old installs](#leftovers-from-old-installs)). Warns if `templates/PIPELINE.md.template` drifted since last init. |
| `shared/lifecycle/tools/teardown.sh` | Strips managed include blocks from `CLAUDE.md` and `AGENTS.md`; strips the `.claude/.gitignore` block; removes kit-installed copies when SHA-256 matches **`.tlk/.talaka.files`**. `--full-clean` also removes `.tlk/PROJECT.md`, `.tlk/.talaka.cfg`, and `.tlk/scratch/`; `--remove-submodule` deinits git. |
| `shared/lifecycle/tools/install-cli.sh` | Installs the `tlk` launcher (`shared/lifecycle/tools/tlk.sh`) into a user bin dir — on Windows plus `tlk.cmd` and a user-`PATH` entry for PowerShell / cmd; `--remove`, `--status`, `--no-path`, `--dry-run`. Run by `init.sh` unless `--no-cli`. |
| `shared/sync/tools/sync.sh` | Artefact sync between your devices — `tlk sync [status\|enable\|disable\|run\|resolve\|continue\|hooks]`. See [Your artefacts on several devices](#your-artefacts-on-several-devices). |
| `talaka/shared/lifecycle/tools/lib.sh` | Shared helpers (colors, paths, managed blocks, `.gitignore` renderer) — sourced by `shared/lifecycle/tools/init.sh`, `shared/lifecycle/tools/update.sh`, `shared/lifecycle/tools/teardown.sh`, and some tools; not run directly. |

## Coordinator protocol

See `.tlk/PIPELINE.md` (Coordinator Protocol section) — referenced from `CLAUDE.md` and `AGENTS.md` via the managed include block — for the worker contract, both log entry formats (progress and return), the coordinator's routing table, loop-breaking rules, the test-scope split between Cmok and Bagnik, and the per-worker invocation checklists.

## Team use

Talaka is a **per-developer** tool — it does not assume your teammates use it, and it commits none of its own working state. All of `.tlk/` (including `PIPELINE.md` and `PROJECT.md`) is git-ignored: each developer who wants the kit runs `init.sh` to regenerate it locally.

What you *can* commit is a small, deliberate surface that is harmless to non-kit teammates:

```bash
git add talaka .gitmodules            # pin the kit version for those who opt in
git add CLAUDE.md AGENTS.md                # include block; a no-op when .tlk/PIPELINE.md is absent
git add wiki/                              # knowledge-curating's committed knowledge (if you use it)
git commit -m "chore: add talaka submodule"
```

Everything else — `.tlk/**`, the kit-installed `.claude/agents|skills` copies, `.talaka.cfg` / `.talaka.files` — is per-developer and stays out of git via the kit's own `.gitignore` files, which hide themselves too. A teammate who does not use the kit sees only the dangling (no-op) include and the submodule pointer.

Kit users clone with `git clone --recurse-submodules` (or `git submodule update --init`), then run `talaka/shared/lifecycle/tools/init.sh`.

## Your artefacts on several devices

`.tlk/` stays out of the project's repo so that one developer's working files never mix with another's. To have **your own** memory, features and `PROJECT.md` on every machine you work on, let the kit make `.tlk/` a git repo of its own and push it somewhere that is yours:

```bash
tlk sync            # off: a short wizard; on: commit, pull, push
```

The wizard asks only what it cannot work out:

1. **Where** — *a private repo of yours* (recommended: only you can read it; one branch per project, named after the project's `origin`, e.g. `acme/app`), or *branch `tlk/<you>` in this project's own repo* (nothing to create, but everyone with access to the repo can read it).
2. **The repo**, for the first choice — if `gh` is signed in it offers to create a private `talaka-state` for you; otherwise paste a URL. The URL is checked (`git ls-remote`) before anything is changed.
3. **Automatic sync** (default yes) — Claude Code hooks in `.claude/settings.local.json` pull when a session starts, commit after each turn and push at most every 10 minutes (`TALAKA_SYNC_PUSH_INTERVAL`) and when the session ends. They need jq; without it, run `tlk sync` yourself.
4. **Remember for all projects** — saves `talaka.sync.mode` / `.remote` in `git config --global`. From then on `init.sh` connects every project by itself, in agent mode too: on a new device, `git clone --recurse-submodules …` then `init.sh` pulls your `.tlk/` down **before** it writes anything, so `PROJECT.md`, memory and features arrive from your other devices instead of from the templates.

No wizard, for agents and scripts:

```bash
tlk sync enable --mode=personal --remote=git@github.com:me/talaka-state.git --global -y
tlk sync enable --mode=personal --create-remote -y      # create the private repo with gh
tlk sync enable --mode=project -y                       # branch tlk/<you> in origin
talaka/shared/lifecycle/tools/init.sh -n --sync=personal --sync-remote=URL
git config --global talaka.sync.mode personal           # what the wizard's last question saves
git config --global talaka.sync.remote URL
```

**Where the settings come from**, most specific first: flags; an existing `.tlk/.git` (its remote and branch are the truth — `git -C .tlk remote set-url` is picked up); `TALAKA_SYNC` / `TALAKA_SYNC_REMOTE`; `git config talaka.sync.{mode,remote,branch,auto}` — the project's `.git/config` first, so `git config talaka.sync.mode off` opts one project out of a global default.

**What travels and what does not.** Everything in `.tlk/` syncs except what describes *this* checkout: `.talaka.cfg`, `.talaka.files`, `.migrations`, `.base/`, `.conflicts/` (another device's would corrupt its 3-way merges and migration ledger), `PIPELINE.md` (a copy of this kit version's template — each device writes its own), and caches (`dashboard/`, `scratch/`, `usage.env`, `.sync/`). They are listed in `.tlk/.gitignore`, which the synced repo tracks.

**Nothing is overwritten.** Changes from two devices are merged by git. When both changed the same lines, the sync stops, keeps both, and says so — in the terminal, in the statusline (`sync:conflict`), and to Claude at the next session start:

```bash
tlk sync resolve --ours      # keep this device's version of the overlapping lines
tlk sync resolve --theirs    # take the remote's
tlk sync resolve --manual    # conflict markers; fix them, then: tlk sync continue
```

The same goes for connecting a device that already has its own `.tlk/` to a branch that already has content: both are merged. Before every push, files that changed are checked for strings shaped like credentials (GitHub / AWS / Slack / OpenAI-style tokens, private keys); a match holds the push back (`sync:held`) until you remove it or push with `--allow-secrets`. Network calls never wait for a password and time out instead; an unreachable remote leaves the changes committed locally for the next sync (`sync:offline`).

`tlk sync status` shows the remote, branch, unpushed and incoming commits, the last push and whether the hooks are on. `tlk sync disable` stops syncing and keeps your files and history; `--purge` also drops `.tlk/.git` and puts back the plain `*` `.gitignore`. The remote is never touched.

# Setup, updates and removal

Everything about getting the kit into a project, keeping it current and taking it out again.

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

> **`.tlk/PROJECT.md` is never part of this prompt.** It holds *your* project config and is *meant* to diverge from the template, so init/update always **keep it** silently — there's no sensible "overwrite?" question to ask. Reset it from the template only with an explicit `--force` / `--overwrite-all`. If a kit update changes `PROJECT.md.template` (e.g. adds a new config field), the old template is parked at `.tlk/.conflicts/.tlk/PROJECT.md.oldtemplate` and the next action asks your agent to bring the `diff -u` into your copy, keeping your values, then delete the parked file. Until it is deleted, every run asks again — and one diff covers every template change since.

`--non-interactive` / `-n` is the recommended flag for agents and CI (aliases: `--yes`, `-y`): it skips existing files and suppresses all Y/n prompts.

### The next action

Some of what an install or update leaves behind needs judgement, not a script: filling a fresh `.tlk/PROJECT.md`, bringing a `PROJECT.md.template` change into your copy, merging a kit update into a file you edited (anything waiting in `.tlk/.conflicts/`, or left with `<<<<<<<` markers). `init.sh` and `update.sh` collect these and end with one **`[AGENT ACTION REQUIRED]`** prompt between two `-------- 8< --------` lines — in every mode, interactive or not.

- **An agent ran the script:** it reads the prompt and does the work with its own tools (Read / Glob / Edit).
- **You ran it in a shell:** paste the text between the scissor lines into your coding agent's chat.

Every item is worked out from the files on disk — `PROJECT.md` failing `validate-config.sh`, a parked `PROJECT.md.oldtemplate`, a `.newkit` in `.tlk/.conflicts/`, `<<<<<<<` markers in an installed kit file — so it stays until the work is actually done, and nothing is lost when an agent skips it:

- **`tlk next`** (`kit.sh next`) prints the prompt again at any time; nothing when all is done.
- **`tlk status`** and other actions refused at the *needs config* stage print it instead of just refusing; the `kit.sh` menu header says how many are left.
- **The statusline** shows `setup: N left → tlk next`.
- **The managed block in `CLAUDE.md` / `AGENTS.md`** tells every agent session to run `kit.sh next` and do it first when the statusline or a kit command says setup is unfinished.
- **`--strict`** (on `init.sh` or `update.sh`) exits 4 while anything is left — for CI, where no agent reads the prompt. The install itself still happens.

The kit never spawns an agent CLI for this, so it works with whichever agent you use. For a fresh `PROJECT.md` the prompt lists the test/build commands and version files `probe-project.sh --commands` detects, with their evidence, as hints; init never writes them into `PROJECT.md`, because a wrong guess would pass `validate-config.sh` and then run the wrong thing. A run with nothing left to do prints no prompt.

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
│   ├── goals/ debug/ audits/ maps/ research/ ← other work, one <date>-<slug>/ each; archived the same way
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

When `.tlk/` is [synced between your devices](sync.md#your-artefacts-on-several-devices), `.tlk/` is a git repo of its own: the project repo skips it through a line in `.git/info/exclude` (personal, never committed), and `.tlk/.gitignore` changes to the list of what stays on each device.

The one deliberate exception is **knowledge-curating's `wiki/`**, which lives at the **project root** (outside `.tlk/`) precisely so it *can* be committed — it is curated, shareable knowledge rather than per-developer scratch.

## What `init.sh` does

1. Creates `.tlk/` and copies the canonical pipeline doc + project config:
   - `.tlk/PIPELINE.md` ← from `talaka/templates/PIPELINE.md.template` (kit-managed; refreshed on `--force`)
   - `.tlk/PROJECT.md` ← from `talaka/templates/PROJECT.md.template` (your edits preserved unless `--force`)
2. Writes the per-directory `.gitignore` files described above — `.tlk/.gitignore` ignores **all of `.tlk/`** (the kit commits nothing), `.claude/.gitignore` the kit-installed `.claude/agents|skills` copies. knowledge-curating's root-level `wiki/` is intentionally left tracked.
3. Ends with the **next action** when the run left work that needs judgement — see [The next action](#the-next-action) below. It never runs an agent CLI itself.
4. Copies `agents/*.md` → `.claude/agents/` (records SHA-256 in **`.tlk/.talaka.files`**).
5. Copies `skills/*/` → `.claude/skills/` (same).
6. Copies `templates/loop.md.template` → `.claude/loop.md` — the goal-loop protocol, which Claude Code's bundled `/loop` runs when given no prompt (same SHA tracking). The kit ships no `/goal` or `/loop` command of its own, so the built-ins are never shadowed.
7. Sets `"outputStyle": "Concise"` in `.claude/settings.local.json`, but **only when the key is unset** there and in `.claude/settings.json` — a style you or your team chose is never overwritten. Undo with `talaka/shared/lifecycle/tools/install-output-style.sh --remove`, or toggle it in `kit.sh` → *Manage components*.
8. Adds the kit's settings to `"env"` in `.claude/settings.local.json` with their defaults — see [Environment variables](reference.md#environment-variables). **Only missing keys are added**; a value you changed is kept on every re-init. `teardown.sh` removes the `TALAKA_*` keys again. Toggle in `kit.sh` → *Manage components*, or run `talaka/shared/lifecycle/tools/install-env.sh [--remove]`.
9. Adds the managed include block to `CLAUDE.md` and `AGENTS.md` (creates a stub if absent; appends to existing file if present).

Every Claude Code setting the kit writes (steps 7–8, the statusline, the opt-in memory hook) goes into **`.claude/settings.local.json`** — Claude Code's per-developer settings file, which overrides `.claude/settings.json` and is git-ignored by `.claude/.gitignore`. The team's `.claude/settings.json` is only read: a `statusLine` or `outputStyle` set there is respected rather than shadowed, and kit entries an older kit wrote there are moved to `settings.local.json` on the next `init.sh` / `update.sh` (`TALAKA_*` values you changed come along).

**`.tlk/.talaka.files`** records SHA-256 per kit-managed path (paths are relative to the **project root**, e.g. `.claude/agents/bagnik.md`). It sits beside `.tlk/.talaka.cfg` and is covered by `.tlk/.gitignore` so it stays local to each checkout.

Shared scripts live under **`talaka/shared/<category>/tools/`** (lifecycle, project, learning, debug, deferred, audit), and component scripts under their component (e.g. `talaka/memory/tools/`, `talaka/statusline/tools/`) — run them from the **project root**, for example `talaka/shared/project/tools/validate-config.sh`.

The script is **idempotent** — existing kit-managed files prompt for overwrite (or **s** / **o** / **a** / **r** as above). The managed blocks in `CLAUDE.md`, `AGENTS.md` and the `.gitignore` files never prompt: what sits between their markers is the kit's, so an identical block is left alone and a changed one is replaced in place, with the content around it untouched. For CI or scripts, use **`--force`** / **`--overwrite-all`** or **`--skip`** / **`--skip-all`** so nothing blocks on prompts. Each installed path's content hash is tracked in **`.tlk/.talaka.files`** for **`teardown.sh`** (remove only if unchanged). Managed include blocks are tracked with `block:<sha>` (block-only entries) or `stub:<sha>` (whole-file stubs we created from scratch).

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
- **Locally-improved agents/skills are 3-way merged, not clobbered.** `init.sh` snapshots the kit version it installs as a merge base under **`.tlk/.base/`**; on the next update it merges `local ⨝ base ⨝ new-kit`, so your local edits — Veles autoresearch ratchets, `apply-patches.sh` blocks, hand tweaks — are carried forward and combined with the incoming kit changes. Non-overlapping changes merge silently; a genuine overlap surfaces as a conflict (interactive: `[k]eep-merged / take-[o]urs / take-[t]heirs`; under `--skip`/`--non-interactive` the local copy is kept and the incoming kit is dropped to `.tlk/.conflicts/…`; settle those with `tlk update --resolve`, see below). `--force`/`--overwrite-all` still takes the kit version outright. All comparisons are CR-normalized, so a CRLF-vs-LF mismatch no longer shows a one-line change as a whole-file diff.
- Scripts under `talaka/shared/` and the component `tools/` dirs — they ship with the submodule; `git submodule update` brings new versions
- **Your `.tlk/` layout.** When a kit version changes where something lives under `.tlk/`, it ships a migration in `shared/lifecycle/migrations/NNN-<slug>.sh`. `init.sh`, `update.sh` and `teardown.sh` (not `--dry-run`) each run the ones not yet applied first, in order, and records them in `.tlk/.migrations`; each runs once. A migration that fails is reported, left unrecorded and retried on the next run, and the ones after it wait. Kit tools read only the current layout, so a project is migrated rather than read both ways. `000-root-state-into-artefacts` moves `.talaka.cfg` / `.talaka.files` from the project root of very old installs into `.tlk/`; `001-archive-features` moves features archived directly under `.tlk/archive/` into `.tlk/archive/features/`.
- `.tlk/PIPELINE.md` — 3-way merged like the agents and skills; a genuine overlap with your edits lands in `.tlk/.conflicts/` and becomes part of the next action
- The managed blocks in `CLAUDE.md` and `AGENTS.md` — refreshed in place; everything outside the markers is preserved

**Settling update conflicts.** `tlk update --resolve` goes through the kit versions waiting in `.tlk/.conflicts/`. For each it shows what you changed and what the kit changed, then asks: **o**urs (your copy as it is now), **t**heirs (the kit's), **e**dit the merge in `$EDITOR`, or **l**eave it. Once settled, the next update merges from that kit version and does not raise the same conflict again. So after a merge by hand, or by your agent (`tlk next` prints the prompt), record it with `--resolve --ours <path>` instead of deleting the parked file. `--list`, `--diff <path>`, `--ours <path>` and `--theirs <path>` work without a terminal.

**What does NOT update automatically:**
- `.tlk/PROJECT.md` — project-specific config, never touched (use `--force` to reset from the template). A change to its template is handed to your agent as the next action instead.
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
- **`.tlk/{memory,archive,proposed-patches}/` and the work folders** (`features`, `side-tasks`, `goals`, `debug`, `audits`, `maps`, `research`) — never touched by teardown. They are your project's runtime state.
- **`.tlk/scratch/`** — swept by `--full-clean`. Pure ephemera (commit messages, PR bodies, large request payloads) with no user state.
- **`.tlk/dashboard/`** — swept by `--full-clean`. A snapshot of the rest of the tree, rebuilt by one command.
- **Synced `.tlk/`** — the sync hooks are removed; `.tlk/.git` (your synced history) and its `.git/info/exclude` line stay, and so does `PROJECT.md` even with `--full-clean` — deleting it here would delete it on your other devices at the next sync. `tlk sync disable --purge` stops syncing for good.
- **The `tlk` launcher** — kept: it serves every project on the machine. `install-cli.sh --remove` deletes it.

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

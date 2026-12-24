# Changelog

All notable changes to **Talaka** are documented here. The kit is consumed
as a git submodule, so downstream projects pin a specific commit — this log is
how you tell which behaviors changed between pinned revisions.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and
this project adheres to a loose semantic-versioning intent (no formal version
tags yet — entries are dated and grouped by submodule HEAD).

## [Unreleased]

### Added — the pipeline state as JSON, for kit tools (#109)

- `feature-status.sh --json` prints what `tlk watch` shows, for every item in flight, plus today's
  measured spend. `--watch` reads the same functions. It is internal: its shape may change in any update.

### Added — a model ladder (#91)

- **On by default:** when Bagnik fails a build, Cmok's next run is on Opus instead of Sonnet. The first
  run stays on Sonnet. Fix rounds cost more per token; `Model ladder` = `off` in `PROJECT.md` turns it
  off, and a `cmok.md` with another model of your own is left alone.
- `Model ladder` also sets other rungs, workers and starts (`cmok=haiku>sonnet>opus@sonnet`). The rung
  is read from the handoff log and written into each metrics row. `model-ladder.sh --suggest` proposes
  a lower or higher start once your last five features agree.

### Added — a second judge for Veles (#93)

- `Second judge command` in `PROJECT.md` names a judge from another model family. A prompt change is
  accepted only when both judges agree. Off by default; it needs its own CLI and key.
- A disagreement keeps the baseline and waits in `.tlk/autoresearch/disputes/` until you settle it with
  `tlk ratchet disputes`.

### Added — settle update conflicts in the terminal (#106)

- `tlk update --resolve` shows, for each kit update that met a local edit, what you changed and
  what the kit changed, and takes *ours*, *theirs* or a merge edited in `$EDITOR`. `--list`,
  `--diff`, `--ours` and `--theirs <path>` work without a terminal.
- **A settled conflict stays settled.** Deleting the parked `.newkit` left the merge base behind, so
  the next update could raise the same conflict again. `--resolve` moves the base, and the `tlk next`
  prompt now ends with `--resolve --ours <path>` instead of a delete.
- Conflict markers name their sides: *your copy*, *kit, before*, *kit, now*.

### Added — lessons for every project (#98)

- `tlk lessons` carries patterns, anti-patterns, tools and libraries between your own projects,
  through `~/.config/talaka/lessons.md`, which `tlk sync` syncs with your prices. You name each one.
- A lesson arrives with `confidence: low` and never replaces what a project learned itself.
  `promote.sh` raises it once the project sees the same thing.

### Added — spend on the timeline, worker colours (#107, #113)

- An item's Timeline in the dashboard draws its measured spend over the log and shows the total at
  each return; tooltips in Work → Timeline say what was spent by then.
- `tlk status` and `tlk watch` show worker names in their dashboard colours on a terminal.

### Changed — `.tlk/` work folders (#127, #128, #129)

- **Research has its own folder.** `/research-briefing` opens `.tlk/research/<date>-<slug>/`, not
  a feature folder. Migration `004-research-folder` moves existing `features/<date>-research-<slug>/`
  folders that hold research only; one where a feature grew stays.
- **CLI designs and adaptations stay features**, and status no longer asks them for a spec: the
  next step it names is `/architecture-planning`.
- **Closed goals are archived.** A bare `/loop` moves goals with `Status: done` to
  `.tlk/archive/goals/`. The coordinator archives finished audits, maps and research.
- `PIPELINE.md` → *Artefact folders* is the one table of folders. `status --waiting`, `watch`,
  `replay`, `estimate.sh` and `record-metrics.sh` read every folder in it, archived ones too.

### Added — checks before work starts (#94, #95)

- **Workers check their input.** Each worker with a checklist in `PIPELINE.md` returns `blocked`,
  naming the missing item, instead of guessing. Write `N/A: <reason>` for what does not apply.
- **New specs are compared with other specs.** `spec-candidates.sh` finds open and recent specs
  about the same things; the same entity under a different rule becomes an open question.

### Fixed — `tlk update` in Git Bash and agent shells (#141, #143)

- An update with nothing to change starts about a third fewer processes (955 → 604).
- Without a terminal it no longer waits on an open stdin.
- A skill folder is copied aside and renamed into place, so an interrupted update leaves no
  half-copied skill.
- **A stuck update ends.** Without a terminal, `tlk update` stops with exit code 124 when it prints
  nothing for 120 s (`TALAKA_UPDATE_TIMEOUT`, 0 = no limit) and says to run it again. A Git Bash
  process that failed to start could keep it waiting forever.
- A copy or merge that fails no longer moves the merge base, so the next update does it again
  instead of taking the old text for your edit. A file that cannot be merged (binary) is parked as
  a conflict.

### Fixed — `wall_ms` shorter than the run (#142)

- `record-metrics.sh` replaces a `--wall-ms` shorter than the time since the start mark.

### Fixed — reports from Windows projects

- **No endless loop from a subfolder (#145).** `session.sh`, `log.sh` and `tlk` stop at the
  drive when `$PWD` is a Windows path. Run `tlk update` to refresh the installed `tlk`.
- **Settings installers work where jq cannot open the shell's path (#144).** They read
  `.claude/settings.local.json` on stdin. The init/update summary says `failed` for a
  component whose installer failed.
- **A version file without a version is reported (#138).** `validate-config.sh` warns about it
  and `bump-version.sh` says how to fix the setting.
- **`collect-deferred.sh` also reads archived features (#132)** and files with CRLF endings.
  The first run after this update may list decisions deferred long ago.

### Changed — the receipt reads like a receipt (#140)

- `estimate.sh --receipt` prints one label and value per line in a 44-character column, with
  rules between cost, estimate, time, quality, limits and row counts. `--json` is unchanged.

### Added — `log.sh --supersedes mem_<id>` (#131)

- Replaces a decision without editing `decisions.md` by hand: the id is carried into L3 and the
  old entry is tagged.

### Fixed — kit scripts that only worked with GNU tools

- **`collect-deferred.sh` marks decisions as collected on macOS.** Its `sed -i` failed there.
- **`bump-version.sh` bumps TOML files on macOS.** It reported the new version and left the
  file unchanged.
- **`fetch-pricing.sh --check` reads the price table's age on macOS** instead of always
  calling it stale, and `analyze-metrics.sh` shows that age.
- **`lean-claude.sh`** no longer needs `grep -P`, and no longer divides by zero without logs.

### Changed — tests run in parallel

- **`tests/run.sh`** runs one test file per CPU core at a time. Output keeps its order.
  `-j N` sets the number; `-j 1` runs them one after another, as before.

### Changed — one reader per thing (no change in use)

- `PROJECT.md` settings are read by one function (`shared/project/tools/project-md.sh`) in
  `tlk config`, the judge, the generator, side-tasks and pace. A `Generator command` or
  `Judge command` written without backticks now works, as `tlk config` already showed it;
  before, the whole line was run as the command.
- Artefact paths, the "is this copy untouched" check and eval-entry parsing each live in one
  file. Unused helpers in `lib.sh` and unused CSS in the dashboard are gone.

### Fixed — memory promotion on Windows; archiving a folder that is held open

- **A superseded decision stays superseded (#134).** `promote.sh` no longer curates an
  entry again once its text carries the `[superseded by …]` tag or was edited in L3. The
  next run removes the duplicates already written: two blocks with one id and the same
  text become one. `MEMORY.md` no longer lists superseded entries as current, and its
  high-confidence lists show each entry's id.
- **`supersedes:` works without python (#133).** With the Windows Store `python3` stub the
  step wrote nothing and still reported `Superseded: 2`. It now runs in awk, and the
  number counts entries actually tagged.
- **CRLF memory files are curated like LF ones (#135)**, and hashing ids no longer turns
  LF files into CRLF on Windows.
- **Closing work survives a folder that is held open (#136).** The new
  `shared/project/tools/archive-move.sh` retries the rename, then copies, compares and
  deletes. `side-task.sh` and Zlydni use it. A `close` that still cannot archive leaves
  the status and log unchanged, so it can be run again.
- **No vertical scrollbar on the dashboard drawer's tabs.**

### Fixed — commits never discard work; field reports never leak a path

- **Zlydni can no longer throw away uncommitted work (#130).** After an `index.lock`
  error, a commit agent ran `git reset --hard` and destroyed files that had just passed
  QA. Zlydni's prompt now says to stop and return `blocked` on a lock, a failed
  `git add` or unexpected staged files, and `PIPELINE.md` sets the same rule for every
  agent. A hook in Zlydni's frontmatter (`shared/project/tools/git-guard.sh`) blocks
  `reset --hard`, `checkout`/`restore` of paths, `clean`, `stash drop` and deleting
  `index.lock`. Claude Code runs agent hooks only in a trusted workspace.
- **Filed kit issues no longer show the project's absolute path (#137).** On a Windows
  bash whose `$PWD` has backslashes, `SUBMODULE_DIR` was the whole path instead of the
  kit's folder name, in every tool. Without `cygpath`, `kit-issue.sh` now also redacts
  all three spellings of a drive path (`D:\x`, `D:/x`, `/d/x`).

### Fixed — dashboard detail drawer: one view, flags that open their tab

- **The drawer's tab bar no longer disappears.** On an item whose timeline, files or
  deferred list was taller than the drawer, the tab bar shrank to zero height, so the
  same detail view looked like a different, tab-less one depending on where it was
  opened. Children of the drawer body no longer shrink.
- **Flags open the tab that explains them**, on the board cards, the Work lists, the
  Today inbox and in the drawer itself: `■ STOP` and `⛔ blocked` open the timeline
  scrolled to that entry, `↻ N FAIL` marks every Bagnik FAIL, `⚠ N DD` opens
  *Deferred*, `N gaps` opens *Gaps*, and the size chip, `⚠ over estimate` and the new
  `⛔ estimate gate` flag open *Estimate*. Inside an open drawer a flag only switches
  the tab.
- **No summary row above the tabs.** Spend, returns, start and last entry repeated
  what the tabs show; returns, start and last entry now open the *Timeline* tab, spend
  stays in *Cost* (and *Estimate*). `↻ N FAIL` is amber at any count: a failed QA
  round is not a blocker.
- **Drawer tabs follow the left rail:** Timeline, then Goal / Side-task, Deferred,
  Gaps, UAT (the work and what is still open about it), then Cost, Estimate, Memory,
  and Files last.
- **Side-task gaps are visible in the detail view:** a *Gaps* tab lists the open known
  gaps from `outcome.md`, and a *Side-task* tab shows id, kind, status, the related
  feature and the feature it was promoted to, each linked.
- **Finished work hides the same way in every Work list.** Side-tasks say *archived*
  (closed and promoted both move to `archive/side-tasks/`), audits, maps and
  investigations get a *Show N archived* toggle, and goals a *Show N done* toggle
  (the loop never moves a goal; `Status: done` ends it in place). Goal cards and
  these lists carry the same flags as feature cards; an archived audit or
  investigation says so in the drawer header.

### Added — requirement → test traceability, checked at the test gate (#96)

- **`tlk trace <feature>`** (`shared/project/tools/trace.sh`) checks the feature's
  acceptance criteria in `spec.md` against architecture-planning's AC-to-test map in
  `tech-plan.md`. For each `written` row, it checks that the test file exists and
  that every part of the test name is in it. A criterion is *covered*, *manual*
  (`manual (UAT)`: only a person can check it), or *UNCOVERED* (missing from the
  map, still `pending`, or pointing at a test that does not exist). Map rows that
  name no criterion get a warning. Exits 1 while any criterion is uncovered.
- **Bagnik's test gate fails on it** and lists the manual criteria for UAT.
  architecture-planning runs it before returning. The map's first column now
  carries the criterion's id, and `manual (UAT)` is a third status.
- **Specs number their criteria:** `- [ ] AC1: …`, never renumbered. A spec without
  ids is numbered by position, with a warning.

### Added — Today: keyboard triage and a plan to paste (#104)

- In the dashboard's *Needs you*, `j`/`k` move between items, `x` adds the focused item
  to the **Plan**, `Enter` opens it, and `c` copies the plan. The plan is a numbered
  list in the order you picked: what each item is, why it is there, and the command
  to start with. You paste it into your session as is. `Shift+J`/`K` reorder it.
- `z` snoozes an item for a day; `d` dismisses it until it changes. STOPs and fix
  loops cannot be snoozed or dismissed.
- All of this is stored in this browser's `localStorage`, per project. Nothing is
  written to `.tlk/`.

### Added — `tlk config`: one way into every setting (#120)

- **`tlk config`** lists every setting you can change, its value here and where that
  value comes from: the default, `.claude/settings.local.json` (or the team's
  `settings.json`), `PROJECT.md`, `program.md`, or an export in your shell. It
  warns when an export hides the file's value. `--all` also lists command-line
  defaults and the values fixed in the kit; `--changed` lists only what differs
  from the default.
- **`tlk config set <name> <value>`** writes the value where it is read: one key in
  `settings.local.json` → `env`, the setting's one line in `PROJECT.md` (nothing
  else moves, and a note after the value stays), or the `λ` line in `program.md`.
  It first checks the value against the registry's unit: whole numbers, decimals,
  `owner/repo`, or one of the listed modes. **`unset`** goes back to the default;
  **`get`** and **`show`** read a single setting. Install-time exports, flags and
  values fixed in the kit say how to change them instead. Token prices stay with
  `tlk price`.
- **`TALAKA_WATCH_INTERVAL` and `TALAKA_SYNC`, `_REMOTE`, `_USER_LAYER`,
  `_PUSH_INTERVAL` are read from `settings.local.json` → `env`** when you run
  `tlk watch` or `tlk sync` from a terminal, so you get the value agents get. An
  export in your shell still overrides it for that shell.
- `shared/config/parameters.tsv`: the unit of each mode setting now lists its
  values (`0|1`, `on|off`, `off|desktop|bell`, `personal|project|off`).
- Dashboard **Settings**: each setting you can change has a Copy button with its
  `tlk config set …` command.

### Changed — one commit trailer for the whole pipeline (#83)

- **`Commit trailer`** in `.tlk/PROJECT.md` (default `Co-Authored-By: Talaka <commit@talaka.cc>`)
  ends every commit message and PR body the pipeline writes, in place of the per-model line
  the harness adds. Zlydni runs on Haiku, so its commits used to credit Haiku for work done
  by the coordinator, Cmok and the others. `harness` keeps the old behaviour; `none` writes
  no trailer. A `PROJECT.md` without the field gets the default.

### Changed — metrics and estimates are on by default (#123)

- **`init.sh` installs `.tlk/autoresearch/tools/`** (`record-metrics.sh`, `estimate.sh`,
  `collect-usage.sh`, prices, …) on every install and update whenever `jq` is present —
  AutoResearch (Veles) is no longer needed for it. Agent prompts call these tools on every
  feature; before, a project without `--with-autoresearch` measured nothing and got no
  estimates or receipts.
- **`--no-metrics`** turns them off: it deletes the copies the kit shipped unchanged, keeps
  any you edited, and records `METRICS=off` in `.tlk/.talaka.cfg` so later updates leave
  them out. `--with-metrics` turns them back on. Ignored while AutoResearch is set up,
  which needs them. Also in `kit.sh components` as *Metrics & estimates*.
- **`autoresearch/install-tools.sh`** (`--remove`, `--status`) is the one installer;
  `run.sh --init` calls it.

### Added — `tlk ratchet`: the prompt ratchet driven by your coding agent

- **`autoresearch/step.sh`** (`tlk ratchet start --rounds=N | step | status [--done] | stop`)
  runs Veles rounds without a model CLI. Every mutator, generator and judge call becomes a
  task file in `.tlk/autoresearch/agent/tasks/` with its role (`autoresearch/roles/`), a
  model hint, the prompt and an answer file. `step` ends with an `[AGENT ACTION REQUIRED]`
  prompt: one **fresh subagent** per task, then `step` again. Works with any harness.
- **Isolation and blindness kept.** Subagents, not the session agent, answer, so the
  generator sees only its variant and the judge only one criterion and one output; no task
  names its variant (tested). The eval set, caches, invariant hashes, composite and
  accept-or-revert are `run.sh`'s own code: `agent-call.sh` stands in for the model CLI
  under `TLK_AGENT_DRIVER`, answering from disk or queuing a task (exit 75).
  `generate.sh`, `judge.sh`, `mutate-agent.sh` and `ratchet.sh` treat 75 as "queued": the
  ratchet queues both variants in one pass and keeps the baseline live meanwhile; the judge
  queues every sample of every criterion at once, and a `0` already known decides.
- **omp:** judge tasks go to the `judge` model role (eval `judge()`, `P(yes) ≥ 0.7`).
  `start` prints a loop for each harness: Claude Code `/loop 15m …`, omp
  `/loop N --until 'tlk ratchet status --done' …` (omp's loop has a count, not an interval).
- **Trade-offs:** needs a live session (keep `run.sh` for cron/CI); no measured cost, so the
  cost term is dropped as for any plain-text generator.

### Changed — init and update end with a next action for any agent, not `claude -p`

- **No agent CLI is spawned.** `init.sh` no longer asks "Fill in PROJECT.md automatically
  using Claude?" and runs `claude -p`. Work that needs judgement is collected during the
  run and printed last, in every mode, as one **`[AGENT ACTION REQUIRED]`** prompt between
  two `-------- 8< --------` lines. An agent that ran the script does it with its own
  tools; a user in a shell pastes it into whichever coding agent they use.
- **Template changes are applied, not just warned about.** When `PROJECT.md.template`
  changes, the old template is parked at `.tlk/.conflicts/.tlk/PROJECT.md.oldtemplate`
  (a snapshot now kept under `.tlk/.base/`) and the next action asks the agent to bring
  the `diff -u` into `PROJECT.md`, keeping its values, then delete the parked file. It
  stays pending until then; one diff covers every unapplied change. Installs from before
  this compare against the whole template once.
- **Kit updates that met a local edit** (`.tlk/.conflicts/*.newkit`, including
  `PIPELINE.md`, agents and skills, or `<<<<<<<` markers left by *keep-merged*) are part
  of the next action too, until resolved.
- The "PIPELINE.md.template has changed since last init" warnings in `init.sh` and
  `update.sh` are gone: `PIPELINE.md` is 3-way merged, and an overlap is a next action.
- `update.sh` prints the legacy `.cursor/`/`.github/` notice before running init, so the
  next action is the last thing on screen.
- **The next action is worked out from disk, so it is not lost when skipped.** New
  `shared/lifecycle/tools/next.sh` (`tlk next`) builds the prompt from what is there:
  `PROJECT.md` failing `validate-config.sh` (with the fields still missing), a parked
  `PROJECT.md.oldtemplate`, `.newkit` files in `.tlk/.conflicts/`, `<<<<<<<` markers in an
  installed kit file. An item disappears exactly when its work is done. `init.sh` ends with
  it; `--count` prints only the number.
- **It surfaces where people and agents look:** an action refused at the *needs config*
  stage (`tlk status`) prints the prompt instead of only "requires stage >= 2"; the
  `kit.sh` menu header says how many are left; the statusline shows
  `setup: N left → tlk next`; the managed block in `CLAUDE.md` / `AGENTS.md` tells every
  agent session to run `kit.sh next` first when setup is unfinished.
- **`--strict`** on `init.sh` / `update.sh` (and `next.sh`) exits 4 while anything is left,
  for CI with no agent. The install itself still happens. `update.sh` without a TTY now adds
  `--non-interactive` unless the flags already pick a mode, so `update.sh --strict` works
  there too.

### Changed — the judge asks one question per acceptance criterion

- **`judge.sh` splits the requirement into its acceptance criteria** (the top-level list
  items of the *Acceptance…* section, or of the whole text when there is none) and asks
  about each one separately, with the whole requirement as context. The verdict is `1` only
  when every criterion is met; the first unmet one ends the run and is named on stderr.
  A requirement with no list is one question, as before. The split is deterministic text
  processing, no model.
- **Why:** a judge weighs a whole spec loosely, and a decision model (omp's `judge` role,
  TypeSafe Jev) only answers one explicit question about one observable fact. This is the
  shape such a judge needs.
- **`judge.md`** now has a `{{criterion}}` placeholder; rule 4 says to judge only that
  criterion. Stricter, not looser: a spec passes only criterion by criterion.
- **Cache and `--json`:** verdicts are cached per criterion; `--json` adds `criteria` and
  `failed`. Old cache entries no longer match and are simply not used. Scores before and
  after this change are not comparable; Veles compares within a round, so ratchets are
  unaffected.
- **Doctor test** no longer hangs where a wrapper heading PATH (a hosted session's `rm`
  guard) hands off to the next one on PATH: the sandbox takes basic utilities from
  `/usr/bin` or `/bin`.

### Fixed — field reports: metrics, estimates, memory writes, the judge

- **Estimates and metrics without AutoResearch (#123).** `PIPELINE.md` called
  `estimate.sh` at the estimate gate whether or not AutoResearch was set up, and it is
  opt-in. Now the coordinator skips estimates, model trials, metrics and the pace
  look-ahead when `.tlk/autoresearch/tools/estimate.sh` is absent, and says once how
  to turn it on (`init.sh --with-autoresearch`) instead of reporting a kit error.
- **A second row of one run is measured (#85).** `record-metrics.sh` removed the start
  mark with the first row, so a worker recording two features got `wall_ms: null` on the
  second. The mark now moves on to the row's end (`<epoch> continued <run start>`); the
  next `--mark-start` replaces it.
- **The right subagent transcript (#85).** `collect-usage.sh --agent` took the newest
  subagent file holding the agent's `--mark-start`, even one from an earlier run, and
  then found "no usage rows in range". The mark must now be no older than the run's
  start (`--since`, or the new `--run-start` for a continued mark).
- **`TLK_TRANSCRIPT` (#70).** Names the transcript to measure for a harness
  `collect-usage.sh` does not find itself; `record-metrics.sh`, which agents call with no
  transcript argument, passes it on.
- **Faster `record-metrics.sh` (#76).** Only transcript lines with a `"usage"` key are
  parsed — transcripts are mostly tool output — and a line cut off mid-write is skipped
  instead of failing the whole read.
- **`log.sh` returns before the full promotion (#76).** The interval-triggered
  `promote.sh` run (10–25 s on Git Bash) goes to the background; a high-confidence entry
  still reaches L3 before the command returns. `promote.sh` takes a lock
  (`.tlk/memory/.promote.lock`), so the background run, the Stop hook and `tick.sh` never
  rewrite L3 at once. `TALAKA_MEMORY_PROMOTE_BG=0` keeps it in the foreground; `--promote`
  always is.
- **The judge runs from inside a session (#66).** `judge.sh` and `mutate-agent.sh` unset
  `CLAUDECODE` for their `claude -p` call: under Bagnik the shell carries it, and claude
  refuses to start nested — exit 1, nothing printed, on every sample. A judge that fails
  without printing anything now says what to run by hand. `mutate-agent.sh` also moves
  from `--allowedTools 'none'` (which restricted nothing) to `--tools ""`.

### Added — `contradictions-resolving`: inventive problem solving (TRIZ)

- **A new side-loop skill** for the moment a worker is about to pick A over B and pay for it.
  It finds the contradiction that makes the choice look forced and resolves it instead
  of compromising: function → model → technical and physical contradiction → ideal final
  result → resources → separation → principles → at least five concept cards. It recommends
  one or two; the stuck worker chooses. Never decides, never builds, never invokes.
- **Built against the model's pull to the obvious answer:** sections are filled in order
  (concepts before the PC and the IFR are discarded), a *compromise detector* sets aside
  "tune the threshold / make it configurable / add capacity", and a *stop rule* returns at
  once when there is no contradiction rather than inventing one.
- **Modes:** `quick` (default), `full` (ARIZ-85V, adapted), `predict` (laws and trends of
  system evolution), `subvert` (anti-TRIZ: "how would I make it fail?").
- **References, read when their step comes:** the 40 principles with software readings,
  separation, resources, ARIZ, the 76 standards read as interactions, evolution trends,
  operators against psychological inertia (size-time-cost, smart little people, nine windows).
- **`new-session.sh <slug> [feature-path]`** writes `triz-<slug>.md` into the feature, or
  creates `.tlk/features/YYYY-MM-DD-triz-<slug>/` when run standalone.
- **Evals:** six hand-written cases in `evals/` (five with a known inventive answer and a
  tempting compromise, one with no contradiction), run with `run-evals.sh` through the kit's
  generator and judge. They stay out of Veles' eval-set, which scores every agent.
- **Coordinator:** offers it in one line when a return reports a forced trade-off or a fix
  loop trades the same two failures; routes the cards back to the worker that was stuck.

### Changed — `tlk price` (was `tlk prices`)

- The command is `tlk price`, and its scripts are `price.sh` and `price.jq`
  (were `prices.sh`, `prices.jq`). No alias: the old name is gone. The data
  files `prices.json` and `pricing.json` keep their names.
- Migration 003 removes the old installed copies from
  `.tlk/autoresearch/tools/` on the next `update.sh` when they are untouched;
  an edited copy is kept with a warning, for you to carry your edits over.

### Added — your prices for every project, synced (#121)

- **`~/.config/talaka/prices.json`**: your token prices for all your projects
  (`$XDG_CONFIG_HOME/talaka`, or `TALAKA_USER_DIR`). The lookup is now *this project's
  `prices.json` → yours → the kit's `pricing.json`*; a project overrides only the models it
  names. Rows priced from it record `price_source: "global"`.
- **`price.sh set | unset | alias | unalias` write your table for every project by default**;
  `--project` writes this project's. *Behaviour change:* before, they wrote the project's.
- **`price.sh promote [<model>…]`** moves this project's entries into your table. One your table
  prices differently stays in the project and is named (exit 1); nothing is overwritten.
- `price.sh show` prints both tables; `which` says which one a price comes from. The dashboard
  reads your table too (Cost → Prices).
- **`tlk sync` syncs it between your devices** on branch **`me`** of the same repo, in personal
  mode: every project sync (command, hooks, `init.sh`) syncs it too, and a new device gets your
  prices with its first project. The branch appears only once there is something on it. A
  conflict there never stops the project's sync: `tlk sync status` names it, `tlk sync --me
  resolve …` settles it. Project mode keeps it on each device. `TALAKA_SYNC_USER_LAYER=off`
  turns it off.

### Changed — `tlk` actions, described plainly

- Every action's label and description rewritten: what it is in a few words, then one sentence
  on what you get and the arguments it takes. No internals (memory layers, hashes, script names).
  Keys are unchanged.
- A new **Reports** group (`replay`, `diet`, `prices`, `issues`) out of *Maintenance & memory*,
  now just *Maintenance*. `components` moves to *Setup*.
- **`tlk help`** (also `--help`) lists every action with its description, grouped, instead of
  bare labels.
- `tlk replay <slug>` replays that feature (it ran `--all` and ignored the slug); `tlk price
  --all` lists every model and its price (`price.sh missing --all` = `price.sh used`).

### Added — every model in use, and the command that prices it

- **`price.sh used [--json]`**: every provider/model in measured rows, unpriced first, with its
  tokens, today's price and the table it comes from. `price.sh missing` now prints the
  `price.sh set <model> --input N --output N` line for each unpriced model.
- **Cost → Prices → Models in use** replaces *Unpriced models*: every model, where its price came
  from, and a Copy button with the `price.sh set` command on each unpriced one. A model priced
  since its rows were written (in `prices.json` or a newer `pricing.json`) no longer shows as
  unpriced. `prices.json` is still written only by `price.sh`, never automatically: an
  empty entry would price a model at $0 instead of warning about it.

### Added — estimate calibration chart (#112)

- **Cost → Estimates vs actual** plots every closed estimate: the typical estimate across, the
  tokens the feature actually took up, on log scales, with the on-target diagonal and a ×1.5
  band. Hover names the feature and its usual range; a click opens its Estimate tab. Hidden
  below three closed estimates.
- A new figure beside it: **in the usual range** — how many features landed inside the
  estimate's p25–p75. A well-calibrated estimate lands there about half the time.
- `estimate.sh --close` now keeps `est_p25_tokens` and `est_p75_tokens` in
  `runs/estimates.jsonl`. Older rows take the range from the feature's own `estimate.json`.

### Added — context diet (#99)

- **`diet.sh` / `tlk diet [--features N] [--json]`** lists what the project carries and never
  uses, for you to decide on: skills and agents with no run in the last N features (default 10)
  — no `cost.jsonl` row and no Skill call, subagent launch or slash command in the project's
  Claude Code transcripts — and curated (L3) memory entries no search returned. Without
  transcripts, a skill that records no metrics of its own is listed as *unknown* rather than
  unused. Nothing is removed. Skills correlated with gate failures (the idea's third list) are
  left out: correlation over a handful of features would mislead more than it helps.
- **`memory/tools/search.sh` logs its L3 hits** to `.tlk/memory/search-hits.tsv` (time, then the
  ids it returned), both backends, last 10000 searches. `TALAKA_SEARCH_LOG=0` turns it off. The
  dashboard does not read it.

### Added — `tlk watch` (#102)

- **`feature-status.sh --watch [--interval N] [--once]`**: a live view for a second terminal or
  a tmux pane. It shows the item in flight (the most recently written log), who is working on
  it and for how long, what waits for you, its measured spend, the usage-limit pace, the latest
  log entries, and the other work in flight. It redraws every 3 s (`TALAKA_WATCH_INTERVAL`) on
  the terminal's alternate screen; `q` quits. Read-only. Off a terminal it prints one frame. It
  reads the log with `replay.sh`'s parser, so there is no third one.

### Added — delta UAT (#105)

- **`uat.sh diff <feature> [--names]`** shows what changed since the last verdict, before the
  user gives the next one: documents and mockups changed, new and removed (by content hash),
  then a unified diff of `spec.md` and `ux-design.md` against the copies kept at that round.
  The coordinator runs it when it presents a repeat round.
- **Dashboard → feature → UAT tab**: every round's verdict and reason, the files written since
  the last one, and the spec and UX diff — only the changes, or *Show all*.

### Added — coordinator conformance report (#90)

- **`shared/project/tools/replay.sh <feature> | --all`** replays a handoff-log against the
  Routing Table in the project's own `PIPELINE.md`, offline. Every return entry gets a verdict:
  `ok`, `stop`, `judgement`, `explained` (a `[Coordinator]` note gives the reason), `recommended`
  (the worker's `Recommend:` was followed instead), `deviation`, `no-stop`, `open` or `unknown`.
  Mokash's parallel entries are not steps. `--tsv` for scripts; `tlk replay` runs `--all`.
- The table is parsed, not copied: a test fails when a Routing Table row cannot be read, and
  another when a return-header example in the kit's prompts does not give a worker, context
  and status.

### Added — your own price table (#118)

- **`.tlk/autoresearch/prices.json` is yours; `tools/pricing.json` is the kit's.** Price any
  model there — GPT, Gemini or a local model under omp, a partner's or gateway's negotiated
  rate, a provider glob (`elitea-*`), an alias for a gateway's id (`my-gw/sonnet` →
  `claude-sonnet-5-5`). It wins over the kit's table, and the kit never writes it.
- **One lookup, `prices.jq`, shared by `collect-usage.sh` and `estimate.sh`**: your provider +
  model → your model → kit provider → kit model → the harness's own figure (when > 0) → the
  default rate, with a warning. `price_source: user` marks a row your table priced.
  `analyze-metrics.sh` reads the same kit table. The undocumented
  `.tlk/autoresearch/pricing.json` override is no longer read.
- **`prices.sh set | unset | alias | unalias | which | missing | show`.** `missing` lists the
  models no table prices, with their token totals, most first.
- **`update.sh` refreshes the kit's table** even after you edited it: the edited copy is kept
  as `pricing.json.bak`, and a table `fetch-pricing.sh` wrote after the kit's seed is kept.
  Migration `002-user-prices` first moves your providers, the models the kit does not list and
  your changed list prices into `prices.json`, and retires the stray override as `.bak`.
- **Dashboard → Cost → Prices**: where each measured token's price came from, and the
  unpriced models with the command that prices the first one.

### Fixed — field reports

- **Gateway-served models are priced, and a harness $0 is not a price** (#88). Model ids lose any
  inference-profile or gateway prefix (`global.anthropic.`, `anthropic-claude-…`) before the
  price lookup. `pricing.json` gains `claude-opus-5-5`, `claude-sonnet-5-5` and `claude-fable-5-2`.
  An omp cost of 0 for nonzero tokens (a gateway with no configured rate) now falls through to
  the default rate with a warning instead of being recorded as a measured $0. `estimate.sh`
  re-prices old rows from their per-kind token counts, so earlier zeros stop counting there.
- **`estimate.sh` works where the shell has a `resolve` builtin** (#82). Its function is now
  `feature_dir` (and `sync.sh`'s `sync_resolve`); a lint test keeps the name out.
- **`pace.sh` always prints its mode line** (#87). Running in-process with `$0=bash` used to
  print nothing and exit 0. Library use is now explicit: `PACE_LIB_ONLY=1 . pace.sh`.
- **`session.sh` and `log.sh` find the project's `.tlk/` from a subfolder** (#84) instead of
  creating a second one under the current directory.
- **`DS.mount` callbacks may use hooks** (#86). `ds-preview.js` renders the callback as a
  component, so an interactive UI kit no longer renders blank with "Invalid hook call".

### Added — risk tiers and up-front triage

- **Tiers** (#101). Side-tasks are T3, the pipeline T2. T1 is a feature whose mistake is hard to
  undo (schema or migration, auth, payments, deleting data, a public contract):
  requirements-eliciting writes `Tier:` into the spec, and the coordinator runs a lenses
  challenge of the spec and UX before architecture. Raising a tier is free; only the user lowers
  a T1. Bagnik's gate does not change with the tier.
- **Triage before anything is opened** (#64). `side-task.sh new --triage "files=N areas=N
  contract=yes|no ux=yes|no designs=N"` refuses (exit 3) when a signal is over the Side-task
  promotion limits, a contract changes, UX is needed or there is more than one design, and says
  which; `--force` overrides. The triage line is kept in `brief.md`. The coordinator triages each
  mid-feature request itself and asks only when the signals disagree.
- **`side-task.sh scope ST-NNN <path>…`** adds files found to belong after the build to the
  brief's Scope, with a log line.

### Added — the kit tells you when it waits for you

- **STOP notifications** (#108). `shared/notify/tools/notify.sh run`, called by the memory Stop
  hook (`tick.sh`), sends a notification for each new stop: the feature, who stopped, the reason
  and a dashboard link. Once per stop; a stop that clears and comes back is new. Off by default:
  `TALAKA_NOTIFY=desktop` (osascript, notify-send, a Windows balloon, else the terminal bell) or
  `bell`; `TALAKA_NOTIFY_CMD` routes it through your own command. The kit makes no network call.
- **`feature-status.sh --waiting [--tsv]`** lists what waits for the user. One rule, shared with
  the dashboard's Today view: the last routing event (a return entry, or a coordinator note) is a
  STOP. Progress entries do not count.
- **The coordinator logs its own stops** as `## <date> <time> [Coordinator] STOP — why` (loop
  breaking, the estimate gate, pace, Yaga authorisation). Before, only workers' STOP returns
  reached Today.
- **Dashboard deep links** (#114): `index.html#item/<dir>`, `#fact/<mem_id>` and `#file/<path>`
  open that object; the coordinator ends a STOP question with one. Two empty states that named no
  command now do (#115).

### Added — `tlk why`

- **`memory/tools/why.sh <what>`** (`tlk why`) shows how a decision came to be (#100): curated
  memory entries matching an entity, file, word or `mem_` id, each with its whole `supersedes`
  chain newest first (when, from which feature, what it replaced), then the archived
  handoff-log `Result:`/`Why:` lines that mention it. With no argument, the latest changes of
  mind. Read-only; exit 1 when nothing was recorded. PIPELINE.md lists it for agents about to
  reverse a decision.

### Changed — a Yaga bug ends as a regression test

- Yaga's findings and return entry gain `Repro:` — the smallest steps that trigger the bug, or
  `not testable — why` (#97). The coordinator routes a confirmed root cause to
  `/architecture-planning` (context *regression test*: one red-first test, `--expect-red`)
  before `@cmok`, and Bagnik's code QA of a Yaga-originated fix fails without that test, red
  before the fix and green after it. Yaga still writes no tests; the role boundary is unchanged.

### Added — UAT verdicts are recorded

- **`shared/project/tools/uat.sh accept|reject|reject-scope <feature> ["why"]`** records the user's
  verdict at the mockups stop (#92): a `[User] → Coordinator [UAT] pass|fail` return entry the
  routing table now has rows for (a rejection goes back to mockups, or to UX or the spec with
  `--back`; a scope change to the spec), a `uat.jsonl` row with a hash of every document and
  mockup, and `uat/round-N/` copies of the spec and UX. From round 2 it prints the files changed
  since the last round. `status` lists the rounds.
- **Quality rejections reach Veles.** `build-eval-set.sh` adds each `reject` reason to the eval
  entry's requirements, so the skills above UAT are scored against what the user turned down.
  `reject-scope` never counts.
- mockups-creating reads the last rejection before a new round; the dashboard shows the user's
  entries as *You*.

### Added — the cost of a step, and of a feature, where decisions are made

- **`estimate.sh --receipt <feature>` prints what a feature cost, as it happened** (#110):
  measured cost and tokens per worker, wall time from the first to the last dated handoff entry,
  fix loops (Bagnik FAILs), UAT rounds and rejections, limit points, and the estimate beside the
  actual. Estimated and unmeasured rows are counted and named, never priced. Needs no history.
  `--write` saves `receipt.md`; Zlydni writes it before archiving and hands it to the coordinator.
- **`estimate.sh <feature> --agent <next> --line`** prints one line for the coordinator's routing
  message: what that step cost in similar features (typical, bad case, n) and what this feature
  has spent so far (#103). Empty when the similar features never ran the step; exit 3 below the
  history minimum, as before. The estimate JSON gains `by_agent_cost` and `step.cost_usd`.

### Added — estimates from past work, pace look-ahead, model efficiency

- **`estimate.sh` estimates a feature from what similar features in this project measurably
  cost.** It matches on acceptance criteria, spec and plan size, files named and kind of work,
  then reports tokens and cost as typical, usual range and bad case (the 50th, 25th–75th and
  90th percentiles; cost re-priced at today's prices), an S/M/L/XL size
  from this project's own quartiles, per-agent ranges, the provider/model mix, and the features
  it rests on. Below 5 measured past features it exits 3 instead of guessing. `--write` saves
  `estimate.json` in the feature folder; the coordinator runs it after `/architecture-planning`.
  `--agent NAME` alone estimates one run of that worker from the cost log.
- **Calibration.** Zlydni runs `estimate.sh --close` before archiving: actual ÷ the first
  estimate goes to `runs/estimates.jsonl`. After three closed estimates, the median ratio scales
  new estimates (per kind once a kind has three); the unadjusted typical figure is kept beside it.
  `estimate.sh --calibration --report` shows the record.
- **Overrun and budget gate.** `overrun` is set once a feature has spent more than the bad case of
  similar ones. `Estimate gate` in `.tlk/PROJECT.md` (`cost=10 size=XL`) makes a large estimate
  a stop for the user before `@cmok`.
- **Limit points per model.** When the statusline keeps `.tlk/usage.env` fresh, measured rows
  record the points of the 5h and 7d windows each run took (`"limits"`); `estimate.sh` learns
  points per token for each provider/model pair (after 3 runs) and `--need` prints what the
  next step should take.
- **`pace.sh --need "5h=N 7d=M"` looks ahead.** It adds `fits=yes|no|unknown`: `no` when the
  step would push a window to its stop threshold partway, with the wait until the reset in the
  reason and from `--delay`. Without `--need`, output is unchanged.
- **`analyze-metrics.sh --report --by-model`** compares, per agent, the provider/model pairs it
  ran on: tokens and cost per run, accuracy, and a verdict against the agent's most-used pair,
  only with ≥ 3 runs on each side. Veles reads it to pick model-swap trials, recorded as
  `--variant model:<provider>/<model>`.
- **Dashboard.** A feature with an estimate shows its size on the card and gets an *Estimate*
  tab: the range as a bar, with spent or actual against it, per-worker ranges, the provider/model
  mix, and the past features it rests on (linked). A feature past its bad case gets an "over
  estimate" badge and an Inbox item, as does one stopped by the estimate gate. The Cost view
  gains a *Models* table (per worker and provider/model: runs, tokens and $ per run, accuracy,
  verdict vs the most-used pair) and *Estimates vs actual* (median actual ÷ estimate, open
  estimates, the last closed ones).
- **Fair model comparisons.** Comparing models on the work they happened to get is biased: a
  model picked for the hard features looks expensive. Two fixes, shown before the raw table in
  `analyze-metrics.sh --by-model`, the dashboard and Veles' reading order:
  - *Adjusted for feature size*: `estimate.sh --close` records, per worker, its provider/model,
    tokens ÷ what the estimate expected of it, and cost per 1M expected tokens. Models are
    compared on that.
  - *Model trials* (opt-in, `Model trials` in PROJECT.md, e.g. `cmok=sonnet rate=10`):
    `model-trial.sh` flips a weighted coin once per feature and worker (sticky, in
    `<feature>/trials.json`), and the coordinator runs the worker on the trial model when it
    says so. Rows are tagged `model:<model>` / `trial-control`, and trial vs control is compared
    on cost per unit of expected work. Bagnik and Zlydni are never trialled.
- **Percentiles in words.** Reports and the dashboard say *typical* (p50), *usual range*
  (p25–p75) and *bad case* (p90: only 1 in 10 cost more), with hover hints; the JSON keys are
  unchanged.
- New settings: `Model trials`, `Estimate gate`, `TALAKA_ESTIMATE_K`, `TALAKA_ESTIMATE_MIN_HISTORY`,
  `TALAKA_ESTIMATE_MIN_POINTS`, `TALAKA_MODEL_MIN_RUNS`, `TLK_PROVIDER`.

### Added — metrics rows record provider/model pairs

- **Every measured row in `metrics.jsonl` and `runs/cost.jsonl` now carries `"models"`**: one entry
  per provider/model pair the run used, with its `tokens`, `cost_usd` and `price_source`. The
  same model costs different money, and uses up limits at a different rate, depending on who
  serves it, so cost can now be compared per model and per provider. This is the groundwork for
  estimating new work from what similar past work cost. Rows from `--tokens` (a caller's guess)
  get `"models":null`: a guess cannot say which model it was.
- **`collect-usage.sh` works out the provider for each turn.** omp writes it on every turn;
  otherwise a Bedrock (`us.anthropic.claude-…-v1:0`) or Vertex (`claude-…@date`) model id names
  it, and failing that the harness settings do (`CLAUDE_CODE_USE_BEDROCK` / `_VERTEX` /
  `_FOUNDRY`, or a non-Anthropic `ANTHROPIC_BASE_URL`, which counts as `gateway`). `TLK_PROVIDER`
  overrides. `--json` gains `by_pair`; `by_model` is unchanged.
- **Prices per provider.** `pricing.json` can hold `providers.<name>.models`, which wins over the
  list prices for that provider. A partner provider priced at the list price is now named on
  stderr instead of passing silently.

### Fixed — Live mode on the dashboard reads the right project (#77)

- Dashboards of different projects opened from one origin shared one saved folder, one folder
  picker id and one "Live is on" flag, so Live mode re-attached the first project's folder
  everywhere. All three are now keyed by the snapshot's project, and a picked or saved folder
  whose name is not that project's is refused rather than attached.

### Fixed — model ids with a date or partner prefix are priced as their model

- A dated id (`claude-haiku-4-5-20251001`), a Bedrock id or a Vertex id was missing from the price
  table and fell to the default model's rate. Prices are now looked up by the bare model id.

### Fixed — side-tasks on the dashboard; a shorter Archived column

- **Side-tasks show on the Work view.** The snapshot never collected `.tlk/side-tasks/`, so live
  side-tasks never reached the page, and archived ones (`archive/side-tasks/`) fell through to
  "archived feature" and padded the board's Archived column. They are now their own kind: a
  Side-tasks table (id, title, kind, status, open known gaps, last entry, spend) with closed and
  promoted ones behind a toggle, a detail page, command-palette entries, and blocked or STOP
  side-tasks in the inbox. An archive folder of an unknown kind is skipped rather than
  shown as a feature.
- **The Archived column shows the latest 6**, with "Show all N" (remembered per browser) expanding
  it into a scrolling list, so a long history no longer stretches every column of the board.
- **The current step's ring is no longer clipped** at the top of a feature's stepper.
- **The page uses the full window width** (it stopped at 1440px), and **the theme button shows the
  mode it is in**: a half-filled circle for Auto, a sun for Light, a moon for Dark. The old sun was
  missing two rays and its others were clipped at the icon's edge.
- **`tests/dashboard/coverage.test.sh`** fails when the kit writes a `.tlk/<dir>/` the snapshot does
  not collect, when the viewer parses a kind the snapshot does not collect (or the reverse), or when
  the kit archives a kind the viewer does not know, unless the folder is listed as deliberately
  not shown, with a reason.

### Added — measured tokens and cost under omp (#70)

- **`collect-usage.sh` reads omp transcripts.** Under omp it reads the transcript omp names in
  `PI_SESSION_FILE`; otherwise it searches omp's sessions dir (`~/.omp/agent/sessions/`, honouring
  `PI_CODING_AGENT_DIR`, `$XDG_DATA_HOME/omp`, `OMP_PROFILE`) by the `cwd` in each file's header.
  It sums assistant `usage` (input, output, cacheRead, cacheWrite with its 5m/1h split) across the
  session and its nested subagent files, and `--agent` narrows to one subagent and what it spawned.
  When both harnesses have transcripts for the project it takes the one this command runs under,
  else the one written last. `--harness claude|omp` (or `TLK_HARNESS`) forces one; `--transcript
  <file>` reads any file. A model `pricing.json` does not list (omp runs any provider's models) is
  priced from omp's own per-turn cost rather than the default Claude rate, and stderr says so. The
  JSON output gains `harness`, `harness_cost_usd` and `harness_priced_models`. `record-metrics.sh`
  needs no change: rows recorded under omp come out `"source":"measured"` instead of `none`.

### Changed — a short README; the details moved to `docs/`

- **README.md** went from about 1,060 lines to about 110: what the kit is, how the pipeline works,
  install, everyday use, sync, update/remove, team use. The rest moved verbatim into `docs/`:
  `install-for-agents.md` (the agent install steps), `setup.md`, `pipeline.md`, `sync.md`,
  `self-improvement.md`, `reference.md` (flags, environment variables, scripts). Links between the
  moved sections point to their new files; the scripts that cited README sections cite `docs/` now.

### Added — a start entry at the top of every run (#60)

- **Workers log when they start**, not only at checkpoints and on return: the first progress entry of
  a run has `Result: started — …`. The dashboard took the stage from the last entry with a context,
  so a phase that had begun (UX after the spec) showed the previous one until its first checkpoint.
  PIPELINE.md's worker contract and invocation template, every agent and the four phase skills say
  so; the dashboard badges such an entry `started`. A lint test keeps the instruction in place.

### Changed — `claude -p --tools ""` for the kit's tool-less calls (#66)

- The judge (`judge.sh`), `probe-project.sh` enrichment and `distill-lessons.sh` ran
  `claude -p --allowedTools none`. `--allowedTools` only pre-approves tools — `none` named a tool
  that does not exist and restricted nothing. `--tools ""` is the CLI's way to offer no built-in
  tools. A judge result cached under the old command is not reused (the command is part of the key).

### Fixed — field reports #59, #65, #67, #68, #69, #71, #72, #73, #74, #75

- **PROJECT.md values are read verbatim** (`bump-version.sh`, `validate-config.sh`,
  `check-coverage.sh`). One `md_field` parser replaces `tr -d '`*' | xargs`: a CRLF `PROJECT.md`
  no longer makes `Version files:` end in a CR (`SKIP package.json — file not found`, #69/#71), a
  `*` survives (`chrome.*`, `tests/*.test.js`, #59), an apostrophe no longer aborts the check
  (#59), and nothing execs `xargs` with a large Git Bash environment (#68).
- **`check-coverage.sh` progress entries** carry `YYYY-MM-DD HH:MM` and only the runner's count
  lines — no stack frames or assertion dumps (#65).
- **`tlk sync` breaks a lock left by a dead run.** The lock holds its pid; when that process is gone
  the next sync takes over at once instead of reporting `another sync is running` for 10 minutes.
  INT/TERM/HUP now run the EXIT trap too (#72).
- **Sync branch names from a local-path `origin`** (`D:\Repo\teach-me`, `/d/Repo/teach-me`,
  `file:///…`) or no `origin` at all are the folder's name, not the whole path (#73).
- **`init.sh` summary** prints component text with `%s`; a `C:\Users\…` path no longer hits
  `printf: missing unicode digit for \U` (#74).
- **`doctor.sh` and the python3 callers** treat the Windows Store `python3` alias as missing: they
  check `python3 -c ''`, not `command -v` (#75).
- **PIPELINE.md template**: the large-JSON row no longer shows a literal pipe into `curl`, which LLM
  gateway content filters refuse (#67); a lint test keeps such pipes out of shipped prompts.

### Fixed — synced `.tlk/` is LF on every device, whatever `core.autocrlf` says

- **`tlk sync` keeps a managed `.gitattributes` (`* text=auto eol=lf`) in the artefacts repo.** Git for
  Windows installs with `core.autocrlf=true`, so a synced `.tlk/` was checked out as CRLF, every
  `tlk sync` printed one `LF will be replaced by CRLF` warning per file, and an edit made on one
  device could show up as an all-lines diff on another. The attribute travels with the repo and
  outranks `autocrlf`, so no device needs a git-config change. A dir synced by an older kit picks
  it up on its next sync: CRLF already committed is renormalised, and files on disk are rewritten
  to LF (only on a clean tree, right after the sync commit). `tlk sync disable --purge` removes it.
  The sync's own git calls also run with `core.safecrlf=false`, so the warnings are gone at once.

### Added — a flags reference and Claude cloud setup docs

- **README: *Claude cloud environment* and *Flags reference*** — the setup-script lines for a cloud container (jq, submodule, `init.sh --sync=…`), and every flag of `init`, `update`, `teardown`, `doctor`, the `install-*` scripts, `sync` and `kit.sh` in one place.

### Added — `e2e-testing` skill

- **`/e2e-testing`** builds and checks end-to-end suites against the artifact that ships: a web
  app's production build behind its own preview server, an unpacked browser extension, or a
  packaged Electron app. Modes `setup`, `add <flows | ACs>` and `audit`. The runner already in the
  project wins; otherwise Playwright.
- Fixtures replace the world at a seam chosen in order: network interception (reusing
  `/data-mocking`'s handlers), or a test-only entry point outside the source tree that passes
  fixture providers to the production composition root. Never a runtime flag in shipped code.
  Injected providers carry no default, because a default value is a static import the bundler keeps.
- The test build shares the production bundler options, is built once per run into staging and
  swapped in, and fails loudly on a missing asset. New `bundle-leaks.sh` checks both directions:
  fixtures absent from production, real endpoints absent from the test build.
- Templates: a Playwright config (`retries: 0`, pinned locale and timezone), shared fixtures that
  seal the network and fail any test whose page logs a console error or throws, an MV3 extension
  fixture (bundled Chromium, id read from the service worker, DNS sealed with
  `--host-resolver-rules`), and `harness.spec.ts`, where the harness tests its own seal and guard.
- Every spec is seen red for the reason it exists before it is kept. `test:all` becomes the
  gate's Test command only after a green local run; the focused test command stays unit-only.
- `architecture-planning` recommends `/e2e-testing setup` when an AC needs a real browser and no
  harness exists. The skill is distilled from a real MV3 extension harness: a missing icon that
  looked like a headless limit, a 34k-line test bundle pulled in by default parameters, and
  fixture dates that aged out of a 30-day cache window.
- Generic beyond its first project: the gate uses the project's own entry points (npm scripts, make
  targets, tox envs), another runner keeps its tool and ports the template properties, extensions
  are Chromium-only under Playwright (Firefox/Safari get a smoke check with their own tooling), and
  a console error names the resource it came from, so a sealed request says which URL to mock.

### Added — `tlk`, and `.tlk/` synced between your own devices

- **The `tlk` command.** `init.sh` installs a launcher into `~/.local/bin` (`~/bin` on Git Bash):
  `tlk <action> [args…]` is `talaka/kit.sh <action> [args…]`, from any folder of any project with
  the kit — it finds the kit from the current folder upwards. On by default, `--non-interactive`
  included; `--no-cli` skips it. A `tlk` that is not the kit's is never overwritten (the launcher
  goes in as `talaka`). New `shared/lifecycle/tools/{tlk.sh,install-cli.sh}`; *Manage components*
  → `cli`. `teardown.sh` leaves it: it serves every project on the machine.
  - **Windows:** `tlk.cmd` beside it runs the launcher through Git for Windows' `bash.exe`, and
    the bin dir is added to the user `PATH` (registry value kept unexpanded), so `tlk` works in
    PowerShell and cmd too. `--no-path` skips the `PATH` change; `install-cli.sh --remove` undoes
    both, the `PATH` entry only when the kit added it.
- **`kit.sh <action> [args…]`** passes everything after the action to its tool:
  `kit.sh memory "query"`, `kit.sh sync status`, `kit.sh init --tune`.
- **Artefact sync — `tlk sync`** (`shared/sync/tools/sync.sh`). `.tlk/` can become a git repo of
  its own, pushed to a private repo of yours (one branch per project, named after its `origin`) or
  to branch `tlk/<you>` of the project's origin. A wizard on a TTY (it can create the private repo
  with `gh`); `tlk sync enable --mode=… --remote=… -y` and `init.sh --sync=… --sync-remote=…` for
  agents. `git config --global talaka.sync.{mode,remote}` makes every project connect on its next
  `init.sh`; on a new device the synced files come down before init writes anything.
  - The project repo skips the synced dir through `.git/info/exclude`; `.tlk/.gitignore` becomes
    the list of what stays per device (install bookkeeping, `PIPELINE.md`, caches). No layout
    change, so no migration.
  - Nothing is overwritten: two devices' changes are merged by git, and a clash stops with
    `tlk sync resolve --ours | --theirs | --manual`. Pushes are held back when a changed file holds
    something shaped like a credential (`--allow-secrets` to override).
  - Optional Claude Code hooks (need jq): pull at session start, commit after each turn, push at
    most every `TALAKA_SYNC_PUSH_INTERVAL` (600 s) and at session end. The statusline shows
    `sync:conflict`, `sync:held` and `sync:offline`.
  - `teardown.sh` removes the hooks but keeps `.tlk/.git`, and keeps `PROJECT.md` of a synced
    `.tlk/` even with `--full-clean`; `tlk sync disable [--purge]` stops syncing.

### Added — install hints from `probe-project.sh` (#54)

- **`probe-project.sh --commands`** prints the detected test command, build command and version
  files as `KIND<TAB>VALUE<TAB>EVIDENCE` lines and writes nothing.
- **`init.sh --non-interactive`** lists them in its `[AGENT ACTION REQUIRED]` block as hints, each
  with the file it was read from, and asks the agent to confirm each before using it. They are
  never written into `PROJECT.md`: the kit executes these values, and a wrong guess would pass
  `validate-config.sh`.
- **Fewer wrong guesses:** `pytest` is suggested only when `pytest.ini` exists or a project file
  names pytest (no longer for any `pyproject.toml`); a `Makefile` `test` / `build` / `all` target
  is now detected; version files come from a `version` field in `package.json`, `pyproject.toml`
  or `Cargo.toml`.

### Changed — every layout change is a numbered migration

- `kit_migrate_legacy_root_state` (lib.sh) is gone: moving `.talaka.cfg` / `.talaka.files` from the
  project root into `.tlk/` is now migration `000-root-state-into-artefacts`, and a root copy that
  clashes with an existing `.tlk/` one is left in place with a warning.
- `update.sh` and `teardown.sh` run the migrations first, as `init.sh` already did, so each finds
  the current layout before reading the cfg or manifest. `teardown.sh --dry-run` runs none, and
  `--help` no longer touches the project.

### Changed — `tasks-researching` is now `research-briefing`

- The skill is named for what it produces, `research-brief.md`, and starts with "research".
  Invoke it as `/research-briefing`; the bootstrap is
  `.claude/skills/research-briefing/new-research.sh`. Metrics rows and log entries written under
  the old name keep it.
- **Renamed kit copies are cleaned up.** `init.sh` / `update.sh` remove an installed copy under an
  old name when it is still exactly what the kit installed (manifest SHA-256), and keep an edited
  one with a warning naming the new path; `teardown.sh` does the same. Renames are listed in
  `KIT_RENAMED_COPIES` in `shared/lifecycle/tools/lib.sh`.

### Added — `prose-auditing`: optional phrasing audit for docs (#51)

- **New skill `/prose-auditing`:** audit-only pass over a docs diff (or named files). Lists
  stock LLM phrasing — canned openers, announcing, recap endings, inflated and hollow adjectives,
  hedges, sign-offs — each with the smallest quoted excerpt and a suggested fix. It never
  rewrites, scores, or guesses authorship, and drops candidates where the word does real work.
- **`scan-prose.sh`** lists the mechanical candidates from `patterns.tsv` (skips fenced and
  inline code); `--diff [BASE]` scans only the docs lines added since BASE plus untracked docs.
  The pattern list is adapted from human-speak (MIT, github.com/nateherkai/human-speak), not
  copied. The skill reads for what a pattern cannot match (rule of three, uniform rhythm).
- **Off by default**, per developer: `.tlk/PROJECT.md` → `Prose audit: on` makes the coordinator
  run it after `@mokash` returns; findings wait for the user's next stop, and `@mokash` applies
  only the ones they pick. Registered in `parameters.tsv` (dashboard Settings).

### Added — contact sheets for `screenshots-testing` diffs (#52)

- **`contact-sheet.sh`**: after a check run, one sheet per changed or new story in
  `test-results/visual/_sheets/<story>.sheet.png` — a row per mode (named from the visual
  config's projects), expected | actual | diff side by side — so the reviewer sees every mode
  at once before accepting anything. The approach follows scroll-craft's sheet (MIT,
  github.com/nateherkai/scroll-craft).
- **No new dependency:** rendered by Playwright, which the suite already pins, inside the same
  container (`in-container.sh --node SCRIPT` runs a Node script in that image); host `node`
  is the fallback, and the HTML sheets remain when neither can render.
- **Review aid only:** the accept/reject rule, baselines and the container are unchanged.

### Added — lenses mode for `assumptions-challenging` (#53)

- **Opt-in:** the user asks for `/assumptions-challenging lenses`; the coordinator may offer it
  for a hard-to-reverse decision but never runs it unasked.
- **Flow:** one brief → one seat per lens in parallel (default `reversibility`, `operability`,
  `security`, `cost`; at most five) → one `cruxes:` pass that names the 1–3 disagreements
  between the cards → routed back to the challenged worker. Each seat returns a four-line card.
- **Still advisory:** every seat keeps the read-only, no-verdict, no-invocation guardrails, and
  the coordinator stays the only router. The structure (brief, parallel seats, cruxes) follows
  Roast Room (MIT, github.com/nateherkai/roast-room); its personas are not used.
- **Pace:** parallel in `speed-up` and `normal`; a single-voice challenge in `slow-down`.
- **`PIPELINE.md`:** routing rows for the seats and the cruxes pass; the parallel-work rules name
  the exception.

### Changed — a feature whose tools are missing is never enabled

- **`shared/lifecycle/tools/features.sh`**: one table of what each optional feature needs,
  shared by `init.sh`, `kit.sh components` and `doctor.sh`.
  - **jq:** statusline, output style, kit env, memory hook, and a custom artefacts location.
  - **jq and claude:** AutoResearch.
- **`init.sh`** leaves such a feature off whatever the flags say.
  - **Up front:** one notice names the missing tools and the features they rule out.
  - **Explicit requests:** an explicit `--with-hook` or `--with-autoresearch` gets a "not
    enabled — needs X" warning.
  - **Summary:** marks the feature **needs X** with the install command. A feature the user
    turned off with a `--no-*` flag is still reported as their choice.
  - **Before:** the installers half-ran and suggested adding settings by hand, including a
    statusline that cannot work without jq.
- **`kit.sh components`** shows `[needs jq]` instead of `[off]` and refuses to install such a
  component.
- **`doctor.sh`** gains a *Features* section listing what is unavailable on this machine and why.
- **README agent install:** a *Needs* column in the components table. The agent doesn't offer
  an unavailable component as available, and reports any that stayed off for a missing tool.

### Added — `doctor.sh`: check and install the tools the kit needs

- **`shared/lifecycle/tools/doctor.sh`** (also `kit.sh doctor`, from stage 0) checks:
  - **required:** bash ≥ 4, git, and sha256sum or shasum;
  - **recommended:** jq — the statusline and every Claude Code setting the kit writes need it;
  - **optional:** python3, gh and the claude CLI.

  It changes nothing unless `--install` is given.
- **`--install [TOOL…]`** installs missing tools (jq, python3, gh, or bash on macOS) through the
  system package manager: brew; apt-get, dnf, yum, apk, pacman or zypper; winget, scoop or
  choco. Linux package managers need root or password-less `sudo -n`, and it never prompts for
  a password. When it can't install something it exits 4 and prints the command for the user
  to run.
- **`--allow-download`** adds a fallback for jq: the official jq 1.7.1 static binary,
  downloaded into a user bin dir with no root and checked against a SHA-256 pinned in the
  script. Opt-in only.
- **`init.sh`** warns up front when jq is missing, and refuses `--artefacts-dir` without jq.
  Without jq the location could not be saved, so the next session would quietly go back to
  `.tlk/`.
- **README agent install:** add the kit, run `doctor.sh`, then ask the user one question
  covering the location, the components and installing missing tools, with a download offered
  only when no package manager can do it. The agent passes on `doctor.sh`'s printed command
  rather than improvising (no password `sudo`, no piped install scripts).

### Added — agent install asks first: artefacts location and optional components

- **The README's agent install now starts with questions.** The agent checks for an existing
  install first, which turns the run into an update. Otherwise it asks the user, in one
  message, where kit state should live and which optional components to install, with
  defaults shown and "defaults" accepted as an answer. It turns the answers into `init.sh`
  flags, checks `init.sh`'s new *Optional components* summary against them, and reports the
  result.
- **`init.sh --artefacts-dir=NAME`: a relocated install that works end to end.** Before this,
  `ARTEFACTS_DIR` was only an environment variable, so every later call fell back to `.tlk/`.
  - **Saved:** the choice is saved as `env.ARTEFACTS_DIR` in `.claude/settings.local.json`,
    which Claude Code passes to agent tool calls, hooks and the statusline.
  - **Read back:** the new `shared/lifecycle/tools/artefacts-dir.sh` reads it back when the
    variable is unset. `lib.sh` (so `init`, `update` and `teardown`), `kit.sh`,
    `validate-config.sh`, `bump-version.sh` and both statuslines use it.
  - **Agents told:** the CLAUDE.md / AGENTS.md block tells agents that `.tlk/` in their
    prompts means the chosen folder, and a fresh `PROJECT.md` gets the real *Artifacts
    directory*.
  - **Guarded:** a path outside the project, or inside `.git/`, `.claude/` or the kit, is
    refused. `init.sh` also refuses to start a second tree while kit state lives elsewhere
    and prints the `mv` command to move it.
  - **Teardown:** the saved location is forgotten only once the folder is gone.
- **`--no-statusline`, `--no-output-style`, `--no-env`** skip the add-ons that are on by default.
  They only skip the install; removing an existing add-on is still done from
  `kit.sh components`.
- **`init.sh` ends with an *Optional components* list** showing what is on and off: statusline,
  output style, env, memory hook, AutoResearch, project profile.

### Fixed — agent installs: `kit.sh init -n` installs, and "configured" means one thing (#54, #55)

- **`kit.sh init --non-interactive` installed nothing and exited 0** (#55). kit.sh accepted `-n`
  but dropped it, then ran `init.sh` bare. With no TTY, `init.sh` only printed its help. Now
  kit.sh forwards `-n` to `init` and `update`, and also uses agent mode for them when stdin is
  not a TTY. `update.sh` run bare without a TTY passes `--non-interactive` to `init.sh` too.
- **`init.sh` run bare without a TTY exits 2**, not 0. It still prints its help, plus a line
  saying nothing was installed.
- **One definition of "configured"** (#54). kit.sh's stage used to grep for any placeholder in
  `PROJECT.md`, so the optional fields (Judge command, Generator command, Pace thresholds) kept
  it at *needs config* after `validate-config.sh` had passed. The stage is now
  `validate-config.sh --quiet`'s exit code. `validate-config.sh` gains `--quiet` and reports an
  absent field line as `MISSING`, where it used to abort silently.
- **`judge.sh` ignores an unfilled `Judge command:` placeholder**, as `generate.sh` and
  `pace.sh` already did. It used to run the placeholder text as the judge command.
- **The `[AGENT ACTION REQUIRED]` block** now says the install is unfinished until
  `validate-config.sh` passes, and what to write when a project has no tests (`true` or a real
  syntax check), no build (`true`) or no version files (`none`).
- **README: "Install (for an LLM agent)"**: the first install instructions in the README.
  Ordered steps an agent can follow from the repo URL alone: add the submodule, run init in
  agent mode, fill `PROJECT.md`, verify with `validate-config.sh` and `kit.sh status`, then
  report what to commit.

### Added — dashboard *Settings*: every parameter and built-in assumption in one place

- **The problem.** The kit's knobs were spread over environment variables, `PROJECT.md` fields,
  values in other files and thresholds fixed in code — some documented in README, some only in a
  script's header, some nowhere (`PACE_SNAPSHOT_REFRESH`, STUCK after 48 h, L2 compaction after 7
  days). Nothing showed what was actually in effect in a project.
- **`shared/config/parameters.tsv`** — one registry: name, kind (`env`, `project`, `file`,
  `flag`, `constant`), default, unit, area, where to change it, what reads it, effect.
- **Settings view** in the dashboard: grouped by area, the value in effect and where it comes
  from, the default, a *changed* mark, where to change it and what reads it; filter all /
  changeable / changed / fixed, and search.
- **`snapshot.sh`** writes `params.js`: the registry plus the values of registered environment
  settings found in `.claude/settings.local.json`, `.claude/settings.json` or the snapshot's
  environment — registered names only, so no other key from those files reaches the page.
  `PROJECT.md` and `program.md` values are read by the page, live in Live mode.
- **`tests/lint/parameters.test.sh`** fails when the code reads a `TALAKA_*` setting, or
  `PROJECT.md` gains a configuration field, that the registry does not list — and when a
  registered environment setting is no longer read anywhere.

### Added — side-tasks: a tracked lane for small work outside any feature (#45)

- **The problem.** A small bug raised mid-feature, a stale test, a chore or a live-session
  investigation had no home. It was done inside the active feature and logged, if at all, in that
  feature's handoff-log: misattributed, archived with an unrelated feature (root cause and known
  gaps included), invisible to `feature-status.sh`, and ambiguous for Bagnik and Zlydni.
- **`shared/side-tasks/tools/side-task.sh`** — `new`, `status`, `set`, `close`, `promote`, `path`,
  `index`. A side-task is `.tlk/side-tasks/<date>-<slug>/` with an `ST-NNN` id, a one-screen
  `brief.md` (kind, status, trigger, related feature, scope, acceptance, non-goals), a
  `handoff-log.md` in the pipeline's entry format, and an `outcome.md` (root cause, verification,
  known gaps). `INDEX.md` is regenerated on every change.
- **Close** refuses until the task is committed (`--no-commit` for an investigation or ops task)
  and all three outcome sections are written. Closed and promoted tasks move to
  `.tlk/archive/side-tasks/`, never into a feature, so archiving a feature moves none of them;
  `status` keeps listing a closed task's open known gaps.
- **Promote** creates a feature with `new-feature.sh` seeded with the brief, outcome and log, and
  archives the side-task with a `Promoted to:` link. Thresholds: **Side-task promotion** in
  `PROJECT.md` (default `files=5 areas=2 gaps=3`); contract changes and UX needs promote regardless.
- **Pipeline.** PIPELINE.md gains *Side-tasks*: the intake rule (open a side-task before acting on
  an unrelated mid-feature request), routing rows, Bagnik's *side-task gate* (one full run per
  batch, verdict on each), Zlydni's *side-task commit* (scope-only staging, `ST-NNN` in the
  message, then close). Bagnik, Cmok and Zlydni prompts say how.
- **Visibility.** Statusline badge `ST: 2 open · 1 uncommitted` (bash and PowerShell),
  `feature-status.sh` notes side-tasks in flight, `kit.sh` → *Side-tasks*, and `record-metrics.sh`
  resolves side-task paths (live, archived, bare slug) so their cost is measured.
- Choices on the issue's open questions: ids are `ST-NNN` per project; `investigation` is a kind;
  known gaps stay in `outcome.md` (deferred decisions in `deferred.md` belong to
  requirements-eliciting and are decisions, not defects).

### Changed — the kit no longer edits the project's root `.gitignore` or `settings.json`

- **Each directory the kit writes into carries its own `.gitignore`** instead of one managed
  block in the root `.gitignore`. The root file is tracked and team-owned, so editing it was the
  one change the "commits nothing" kit still pushed onto the repo. Now:
  - `.tlk/.gitignore` holds `*` — all of `.tlk/`, the `.gitignore` itself included. It also
    works for any `ARTEFACTS_DIR`, with no path to keep in sync.
  - `.claude/.gitignore` lists the kit-installed `agents/*`, `skills/*` and `loop.md` copies by
    name. When the kit creates the file it also lists `/.gitignore`, so it hides itself; when
    the team already has one, the block is appended and the file stays theirs.
  Git honours an untracked `.gitignore`, so nothing the kit wrote under `.tlk/` or `.claude/`
  shows up in `git status`.
- **Migration:** `init.sh` / `update.sh` strip the old block from the root `.gitignore` (and remove
  the file if the block was all it held). Commit that change.
- **`teardown.sh`** strips the `.claude/.gitignore` block (removing the file when the kit created
  it), still strips a legacy root block, and keeps `.tlk/.gitignore` — what stays in `.tlk/` is
  still personal state. `--full-clean` removes it with the directory.
- **Kit settings move to `.claude/settings.local.json`.** statusLine, `outputStyle: Concise`, the
  `TALAKA_*` env and the opt-in memory hook were merged into the team's `.claude/settings.json` —
  a tracked file, so every developer's install showed up as a diff. They now go into Claude
  Code's per-developer `settings.local.json` (git-ignored by `.claude/.gitignore`). The team's
  `settings.json` is only read: a `statusLine` or `outputStyle` set there is respected rather
  than shadowed (`--force` overrides it locally), and entries an older kit wrote there are moved
  out on the next `init.sh` / `update.sh` — `TALAKA_*` values you changed come along. A settings
  file left as `{}` after removing kit entries is deleted. `--remove` / `teardown.sh` clean both
  files.
- **Internal lib API:** `talaka_gitignore_render` now takes a scope (`artefacts` | `claude`) and
  whether the kit owns the whole file; new `talaka_gitignore_owns_file`. New
  `KIT_SETTINGS_FILE` / `KIT_SETTINGS_SHARED` and `kit_settings_jq` / `kit_settings_update` /
  `kit_settings_get` for the settings writers.

### Added — dashboard: one page over everything the agents write down

- **`dashboard/viewer.html`** — a single static page that reads `.tlk/` and `wiki/` and shows it:
  what needs the user (STOP returns, non-converging fix loops, blockers, open deferred decisions,
  proposed patches, update conflicts, paused goals, a stale price table, unfiled kit issues — each
  with the command that resolves it), features as a board or a timeline, goals, cost (measured rows
  only), memory as a graph / timeline / list with the promotion funnel, AutoResearch rounds, the wiki
  link graph and reader, a canvas map of how features, decisions, agents and wiki pages connect, and
  every file unparsed. Read-only, no network requests, no build step.
- **`dashboard/tools/snapshot.sh`** writes `.tlk/dashboard/`: the page, `manifest.js` and one
  `data/c<N>.js` per text file holding the file verbatim — a page opened from disk can load scripts
  but not read files. Incremental (size + mtime), lossless (no truncation; >32 KB files escaped with
  one `sed`), locked against concurrent runs. `--open`, `--full`, `--quiet`, `--out`.
- **Kept current**: `memory/tools/tick.sh` refreshes the snapshot once it exists, so the memory Stop
  hook updates it after every session; the open page re-reads it every 30 s. In Chrome and Edge a
  Live mode reads the project folder directly (File System Access API) every 5 s.
- `kit.sh dashboard` opens it; `teardown.sh --full-clean` sweeps `.tlk/dashboard/`.
- Older logs and memory are still read: a header without a date gets it from the log's mtime
  (marked `≈`), and a fact curated with `entities: []` gets its entities and source back from the
  originating L2 entry.

### Added — `kit-issue.sh` has an `idea` kind for proposals (#46)

- `add --kind idea --title … --problem … --proposal … [--acceptance …]`: no `--what`/`--expected`
  (an idea has no "what the kit did", so reporters had to invent one) and no evidence. Ideas are
  previewed and filed as `[idea] <title>` with Problem / Proposal / Acceptance, not as
  `[field report] Idea: …`; `sync` links either prefix, and the duplicate check ignores both.
  Defect kinds keep their rules; existing `other` entries titled "Idea: …" are left as they are.
- `--evidence-file` no longer cuts silently: a log keeps its last 60 lines, an idea's write-up its
  first 200, and the entry says how many lines were left out.
- PIPELINE.md lists the kind, and the coordinator's end-of-session offer counts ideas apart from
  defects.

### Fixed — the statusline names the active feature, not the newest one (#44)

- `statusline.sh` and `statusline.ps1` tested SESSION-STATE.md's *Active feature* as a path, but
  `session.sh feature` records a slug, so the bar always fell back to the newest folder under
  `.tlk/features/` — with that folder's stage and STUCK alert. The value is now resolved as a path
  (as given or relative to the project), a folder name under `features/`, or the folder ending in
  `-<slug>`; only with no match does the newest folder win. The template's `_(none — …)_`
  placeholder now reads as unset for both *Active feature* and *Active agent*.

### Added — layout migrations; the archive keeps one folder per kind (#47)

- **Migrations.** A kit change that moves something under a project's `.tlk/` now ships a
  `shared/lifecycle/migrations/NNN-<slug>.sh`. `init.sh` — so every `update.sh` — runs the ones not
  yet applied, in order, each in its own bash process with `set -e`, and records them in
  `.tlk/.migrations`. A failing migration is reported, not recorded, retried on the next run, and
  holds back the ones after it. `teardown.sh --full-clean` removes the ledger with `.talaka.cfg`.
- **`001-archive-features`**: features archived directly under `.tlk/archive/<slug>/` move to
  `.tlk/archive/features/<slug>/`, beside Yaga's `archive/debug/`. A name already taken there stays
  put with a warning. Zlydni archives into `archive/features/`; `build-eval-set.sh`,
  `distill-lessons.sh`, `feature-status.sh`, `record-metrics.sh` (archive-race fallback and bare-slug
  lookup) and the dashboard read only that. PIPELINE.md, README and the memory templates say the same.
- The dashboard no longer counts closed investigations (`archive/debug/`) as archived features.

### Fixed — curated memory keeps what the agent logged; handoff headers carry the date

- **`promote.sh` no longer drops fields when curating to L3.** It wrote every curated fact with
  `entities: []`, `decided:` set to the day of curation and `source:` replaced by a pointer into the
  daily file — so a fact lost what it was about and where it came from the moment it became a rule.
  It now copies `decided`, `entities` and `source` from the L2 entry and keeps the pointer as
  `curated_from:` (an entry with no source of its own still gets the pointer as its source).
- **2-strike promotions store the text verbatim.** They stored the normalised dedupe key — lowercased,
  whitespace collapsed — as the fact. The first sighting's text is kept now; the entities are the
  union of all sightings, `decided` the earliest, `source` the first real one.
- `list_entries` writes `-` for an empty field: tab is IFS whitespace, so an empty `entity_type` or
  text used to collapse and shift every later field of the row.
- **Handoff headers start with the date**: `## YYYY-MM-DD HH:MM Worker → Coordinator [context] status`,
  in `PIPELINE.md` and every agent, skill and template. A bare `HH:MM` could not be placed on a
  timeline once a feature's log spanned days.

### Fixed — memory writes and `defer.sh` no longer take 10–25 s on Git Bash (#8)

- **`log.sh --confidence high` no longer runs a full `promote.sh`** (~30 processes) on every write.
  It runs `promote.sh --single-shot <today's file>`: step 2a (high-confidence → L3) for that one
  file and nothing else, no id hashing, 2-strike pass, supersedes, L4 index or run stamp. The L3
  entry comes from the same code as every other, so a later full run sees it is already there.
  A full `promote.sh` now runs at most once per `TALAKA_MEMORY_PROMOTE_INTERVAL` whatever the
  confidence; only the L4 index (`MEMORY.md`) waits for it. A high-confidence write went from ~30
  forks to ~11. `append_l3` indents with a loop instead of `| sed`, one fork fewer per L3 entry.
- **`lib.sh` resolves its paths without forking**, so every kit tool that sources it starts
  faster: `cd` there and back in the sourcing shell instead of `$(cd … && pwd)`, `dirname` and
  `basename`. The caller's cwd and `OLDPWD` are kept, and `CDPATH` is ignored.
- **`defer.sh`** reads the last `DD-NNN` with a bash loop instead of `tr | sed | awk`, and takes the
  date and slug from builtins. `defer.sh --help` went from 9 forks to 2, an append from 19 to 3.

### Fixed — kit scripts run through `bash`; red-first tests pass the gate (#39, #40, #41)

- **Every command a prompt runs now starts with `bash`** (#39, #41). Agents, skills and templates
  wrote `talaka/memory/tools/session.sh agent …` and `.tlk/autoresearch/tools/record-metrics.sh
  --mark-start …` as bare commands. A harness whose shell tool execs the command line as a process
  cannot run a `.sh` on Windows (os error 193, exit 126), and `2>/dev/null || true` hid it: no start
  mark, so metrics rows came out with `tokens` and `wall_ms` null. Run hints that the scripts print
  (`Run: talaka/memory/tools/init.sh`, the `deferred.md` header, and others) say `bash` too. A lint
  test (`prompts_run_kit_scripts_through_bash`) fails on a bare invocation.
- **`check-coverage.sh --expect-red`** (#40). A bug-fix pass asks architecture-planning for tests that
  fail before the build, but the script exited non-zero on any red suite and Bagnik's test gate
  blocked on it. With `--expect-red`, a red suite is logged as *red as designed* and exits 0, and a
  green one exits 1, because tests that already pass cannot catch the missing behaviour. The worker
  lists the tests under *Expected red:* in its return. Bagnik's test gate passes when only those
  fail, each for the missing behaviour. Cmok's build is done when they pass.

### Added — `data-mocking` skill

- **`/data-mocking`** sets up data mocks that fit the project instead of one tool for every stack.
  A bundled `detect-stack.sh` reads the manifests and files: languages, UI, test runners, API
  clients, protocols, API contracts, and the mock tools already present. The skill then maps each
  boundary the code calls to one tool: MSW (with `@mswjs/data` for stateful fakes) for JS front
  ends, MirageJS where it is already used, json-server for throwaway prototypes, Prism for
  contract-first OpenAPI servers, WireMock for backend integration, MockServer when a recording
  proxy is needed, mockd for gRPC / WebSocket / MQTT / SSE / SOAP in one binary, Mountebank for raw
  TCP, or an in-process library (nock, respx, httptest, WebMock) for unit tests.
- A tool already in the project wins its boundary; a candidate with no recent release is skipped.
  Fixtures are shared across dev, tests and Storybook, typed from the contract, seeded, with named
  `default` / `empty` / `error` / `slow` scenarios. Mocks sit behind an opt-in switch, and the
  skill checks the production build carries none of them.
- `/data-mocking --plan` recommends without installing; `--tool <name>` takes the user's choice.

### Added — `screenshots-testing` skill

- **`/screenshots-testing`** is visual regression testing in the manner of Chromatic, built from
  tools the project owns. A Playwright spec shoots every story in the built Storybook's `index.json`
  (or pages listed in `tests/visual/pages.json`) once per mode: viewports, and themes passed as
  Storybook `globals`. Baselines are PNGs committed to git, so they follow branches and show up in
  the PR diff.
- **Same pixels everywhere.** `in-container.sh` runs the suite in the official Playwright image
  whose tag matches the installed `@playwright/test`, and the CI template uses the same image. The
  spec disables animations and the caret, fixes the clock, seeds `Math.random`, waits for fonts and
  images, and fails a story that shows Storybook's error overlay. No retries and no widened
  thresholds: a flaky shot is fixed at its cause.
- **Review, not auto-accept.** `diff-summary.sh` lists `changed` and `new` shots from the run's
  output; the skill shows each expected / actual / diff and the user accepts or rejects it. Only
  accepted story ids are updated. The config sets `updateSnapshots: 'none'`, so a new story's first
  shot is not quietly written as its baseline.
- **Only what changed.** `changed-stories.sh` (TurboSnap-like) follows a change through importers to
  the stories it can reach, and answers `ALL` when a global file changed or the base is unknown. CI
  always runs the full suite.
- Coordinator routing: `pass` continues, `changes` stops for the user, `fail` goes to `@cmok`.

### Fixed — metrics rows measured for subagents and on Windows; stale tool copies refreshed (#27, #31, #34)

- **The problem.** Three things made nearly every row `"source":"none"`. `run.sh --init` never
  overwrote `.tlk/autoresearch/tools/`, so a project installed before `--mark-start` kept a copy that
  rejected it, while the refreshed prompts called it with `2>/dev/null`. On Windows, Git Bash's
  `/c/…` never matched the `C:\…` Claude Code records, so no transcript was found. And a subagent's
  usage lives in `<session>/subagents/*.jsonl`, which was never read.
- **Now** `--init` refreshes a tool copy that is still exactly what an earlier kit shipped (recorded
  in `.kit-blobs`, or any version in the kit's history) and keeps one the project edited.
  `collect-usage.sh` normalises Windows paths, reads subagent transcripts, and with `--agent` (which
  `record-metrics.sh` passes) counts only the subagent that made that agent's `--mark-start` call.
  `record-metrics.sh` warns when there is no start mark and prints why the collector could not measure.

### Fixed — `defer.sh` no longer reuses a DD id (#28)

- `DD-013` was read as octal, so the next id collided with an existing one (and `008`/`009` failed).
  The next id is now the base-10 maximum across every `## DD-` heading form, plus one.

### Fixed — `/loop` resumes a paused goal (#30)

- `summary.md` starts with `Status: done | paused`. Only `done` closes a goal; a loop that stopped
  on a stall, a blocker or the budget stays open and resumes from its `Resume point:`.

### Changed — `kit-issue.sh` finds duplicates by key words, open and closed (#29)

- `submit` compares key words against every kit issue instead of an exact-title search. New `sync`
  caches all issues in `.tlk/kit-issues-remote.tsv` and links a pending entry already filed
  verbatim; `add` and `list` flag likely duplicates, local or on GitHub.

### Fixed — docs

- `requirements-eliciting` and `architecture-planning` give their scripts as
  `.claude/skills/<name>/…`, not a non-existent `/skills/…` (#25).
- `design-generating` explains that the design tool's `_adherence.oxlintrc.json` uses ESLint-only
  rules oxlint cannot run, and how to enforce it with ESLint instead (#26).

### Added — `storybook-generating` runs story tests, and adds them on request

- **Stories rot silently.** When a component's props change, its story breaks and the next
  `/design-sync` imports a blank render. Run as tests, stories catch that at Bagnik's gate.
- **Already wired** (`@storybook/addon-vitest`, `@storybook/test-runner`): the skill now runs it, and
  every story it wrote must pass. It never adds a second runner beside it.
- **Not wired:** it adds nothing. The return names "stories run by no test" as a caveat.
- **`/storybook-generating --with-tests`** adds the runner that fits the stack: the Vitest addon on a
  Vite Storybook, else the test runner. It proposes the new Test command rather than editing
  `.tlk/PROJECT.md`, because that command is Bagnik's gate.
- Test runners catch stories that throw or fail their `play`. They cannot see an unstyled render
  or identical variants, so every story is still screenshotted.

### Fixed — `usage.env.tmp.<pid>` files no longer pile up in `.tlk/`

- **The problem.** The statusline writes `.tlk/usage.env` through a temp file and a rename, so the
  coordinator never reads a half-written number. Claude Code cancels a render that is still running
  when the next one starts, and a render killed between the write and the rename left its
  `usage.env.tmp.<pid>` behind. Each has a new pid, so nothing ever reused or removed them.
- **Now** the snapshot is rewritten only when the numbers change, or every 30 s to keep
  `captured_at` fresh (`PACE_SNAPSHOT_REFRESH`), so most renders write nothing. Each write first
  sweeps this snapshot's temp files older than a minute, which also clears the ones already there.
  A TERM / INT / HUP during the bash write removes its temp file. The PowerShell statusline does the
  first two; a killed PowerShell process runs no handler.

### Added — `storybook-generating` skill

- **`/storybook-generating`** gives a React codebase a Storybook that the user's `/design-sync` can
  import into Claude Design and sync back. It writes CSF3 stories next to each component, one per
  variant and state the props actually support, with real product copy. The stories render through
  the app's own global CSS, fonts, providers and theme, which it wires into `.storybook/preview`.
  Foundation stories read the tokens at render time. The skill then builds the Storybook and looks at
  every story, aiming at the three things `/design-sync` rejects: blank or unstyled renders,
  components with a single story, and variants that render the same. It extends an existing
  Storybook rather than replacing it, never edits component source, and leaves `/design-sync` to
  the user.
- Two bundled scripts: `stories-coverage.sh` lists components with and without stories;
  `check-index.sh` reads the built `index.json` and flags components with a single story.

### Fixed — init no longer asks before refreshing its own managed blocks

- **The problem.** Every re-run of `init.sh` / `update.sh` asked
  `exists CLAUDE.md — [s]kip [o]verwrite …` for the managed blocks in `CLAUDE.md`, `AGENTS.md` and
  `.gitignore`. The text between the markers is the kit's, so there was nothing for the user to
  decide. Under `--skip` / `--non-interactive` the answer was always "skip", so the blocks went
  stale even though `update.sh` promises to refresh them in place.
- **Now** an identical block is reported `managed block up to date`, and a changed one is replaced
  **where it stands**. It is no longer stripped and re-appended at the end of the file, so the
  content above and below it keeps its place. Line endings are ignored in the comparison, so a
  CRLF checkout is not rewritten on every run. A start marker with no end marker leaves the file
  untouched and prints a warning.

### Fixed — the pace marker replaces a bar cell instead of adding one

- The elapsed-time marker was inserted between cells, so a limit bar grew to 9 columns. It now
  takes the place of the cell the elapsed share falls into, so every bar is 8 cells wide. The glyph
  is `┆` instead of `│`, so it no longer reads as the ` | ` segment separator:
  `5h ▓▓▓░┆░░░ 30%`, `7d ▓▓▓┆▓░░░ 60%`.
- The fill uses the context bar's `▓` / `░` and rounds **up** to whole cells: the eighth-block
  partials (`▏▎▍▌▋▊▉`) are gone. Any use at all shows at least one cell, and the exact figure is
  the percentage beside the bar.

### Fixed — `↻` no longer overlaps the time-to-reset

- In many terminal fonts `↻` renders wider than one cell and ran into the digits after it
  (`↻30m` read as `↻80m`). The statusline now prints `↻ 30m` (`statusline.sh` and `statusline.ps1`).

### Fixed — the ratchet scores what each variant produces, not a static reference (#21)

- **The problem.** `ratchet.sh` judged every eval entry's stored *Reference output* for both the
  baseline and the proposal. Nothing it scored depended on the variant, and both cost terms were
  hard-coded `0`, so `composite_proposal − composite_baseline` was judge noise: mutations were
  accepted or rejected at random. With the #11 verdict cache every round would tie.
- **Generator → Evaluator.** New `autoresearch/tools/generate.sh` runs the variant on the entry's
  task and writes a candidate to `variants/<round>/outputs/<variant>/<entry>.md`; `judge.sh`
  scores that. Default generator: read-only `claude -p --output-format json` with the variant's
  front-matter `model:`, so a model swap is really tested. `Generator command` in
  `.tlk/PROJECT.md` overrides it. Outputs are cached like verdicts, so an unchanged baseline is not
  paid for twice. A failing or empty generator aborts the round (exit 3), like a broken judge.
- **Task.** `build-eval-set.sh` now writes `## Input` — the archived `spec.md`, between
  `<!-- tlk:input:… -->` markers. Existing entries are not rewritten (the eval-set is read-only);
  their requirements serve as the task.
- **Kit law.** `autoresearch/generate.md` is the generator prompt. The ratchet hashes it with
  `judge.md` and `program.md`, and a change mid-round is an invariant violation.
- **Measured cost.** The cost term is the CLI's own `total_cost_usd`: the mean per entry, divided
  by the p95 of measured rows in `runs/cost.jsonl` (or by the round's dearer variant with no
  history), capped at 1. A plain-text generator has no measured cost, and then the term is dropped
  for both variants (invariant 10) and logged as `"cost":"unmeasured"`. Ratchet and reject rows
  now carry both accuracies and costs.

### Fixed — judge.sh verdicts are stable on identical inputs (#11)

- **The problem.** `judge.sh` asked the model once. A sampled answer flips on borderline pairs,
  so two runs on byte-identical inputs returned `0` then `1`, both exit 0 — and Veles ratchets
  on that number.
- **Strict sampling.** The judge is asked N times (`--samples N`, else `.tlk/PROJECT.md` →
  `Judge samples`, else 3) and the verdict is `1` only if every sample says `1` — judge.md
  rule 5, uncertainty is failure. The first `0` stops the run. `--self-test` must pass on all
  N samples.
- **Cache.** Verdicts are cached in `.tlk/autoresearch/judge-cache/`, keyed on the full prompt,
  the judge command and N. Broken runs and the self-test are never cached; `--no-cache`
  bypasses it.
- **`--json`** prints `{"verdict":…,"votes":[…],"samples":N,"cached":…}` — the variance signal
  the report asked for. Plain stdout stays a bare `0`/`1`.
- **Found along the way:** the ratchet scores both variants on the same static reference
  outputs, so its accuracy delta measures nothing but judge noise (#21, not fixed here).

### Added — coordinator paces itself by the usage limits (#14)

- **The problem.** The coordinator ran every step at one pace. With plenty of headroom it
  parallelised too little; close to the limit it still started full-suite reruns, parallel agents
  and optional sweeps, and got cut off mid-step instead of stopping cleanly.
- **`statusline/tools/pace.sh`.** One set of rules for the statusline and the coordinator. Prints
  `mode=speed-up|normal|slow-down|stop` with the deciding window and the measured numbers;
  `--delay` prints a `/loop` `ScheduleWakeup` delay for the mode. Exit `4` when nothing is
  measured (no snapshot, older than 10 min, no windows) — the caller runs at `normal`.
- **Measured, never estimated.** Only the statusline receives Claude Code's `rate_limits`, so
  `statusline.sh` / `statusline.ps1` now write them to `.tlk/usage.env` (atomic, `KEY=integer`,
  parsed rather than sourced) on every render.
- **Thresholds** in `.tlk/PROJECT.md` → `Pace thresholds` (`slow5h slow7d push5h push7d stop5h
  stop7d`). `stop` now fires at 90 % of 5h / 95 % of 7d so a running step can finish.
- **Protocol.** `PIPELINE.md` → *Pace*: the coordinator reads the pace before each routing
  decision. `speed-up` allows independent read-only steps in parallel and re-gates, never two
  builds; `slow-down` starts no new epic, runs one full suite per gate, no parallel agents, and
  defers optional steps; `stop` writes a progress entry with the exact resume point. Only mode
  switches are logged. `loop.md` uses the same modes and `--delay` for dynamic `/loop` wakes.

### Changed — statusline limits render as bars with a pace marker

- `▼ slow:7d 5h 26%→3h 7d 20%→6d` is now
  `▼ slow-down·7d | 5h ██░│░░░░░ 26% ↻3h | 7d █│▌░░░░░░ 20% ↻6d`. The fill is quota used; the
  `│` marks how much of the window has elapsed, so fill past it means spending faster than the
  window refills. Badge names match the coordinator modes (`push`→`speed-up`, `steady`→`normal`,
  `slow`→`slow-down`, `wait`→`stop`).

### Removed — the legacy Cursor / Copilot sweep

- `update.sh` and `teardown.sh` no longer scan for or delete `.cursor/{agents,skills,rules}/`,
  `.github/{agents,instructions}/` or the managed block in `.github/copilot-instructions.md` left by
  pre-Claude-only installs. All installs are expected to be on the Claude-only layout (#16).
- `update.sh` prints one warning when such a directory is still present, pointing at
  README → *Leftovers from old installs*, which gives the manual cleanup steps.

### Added — kit settings live in settings.json "env", under a TALAKA_ prefix

- **The problem.** Kit settings were bare environment variables (`MEMORY_PROMOTE_INTERVAL`,
  `MAX_RUN_SECONDS`, `COST_PER_TOKEN`, `BELUN_WIKI_DIR`, …) with no documented place to set them.
  Agents run kit scripts in separate shell calls, so an `export` never reached the next call.
- **Prefix.** They are now `TALAKA_MEMORY_PROMOTE_INTERVAL`, `TALAKA_METRICS_MAX_RUN`,
  `TALAKA_COST_PER_TOKEN`, `TALAKA_COST_PER_MIN` and `TALAKA_WIKI_DIR`. `COST_PER_TOKEN`,
  `COST_PER_MIN` and `BELUN_WIKI_DIR` are still honoured.
- **`shared/lifecycle/tools/install-env.sh`**, run by `init.sh`, adds the settings that change agent
  tool calls to `"env"` in `.claude/settings.json` with their defaults. Only missing keys are
  added; a value you changed is kept. `teardown.sh` and `kit.sh` → *Manage components* remove
  them again.
- **README → *Environment variables*** documents every setting, its default and who reads it.

### Added — kit issues: agents report what the kit got wrong

- **The problem.** Installed kits fail in ways only the running model sees: a per-write script that
  takes 40 s on Git Bash, a metrics tool with nothing to measure so a number gets guessed, a row
  written to a directory nothing reads. The model worked around these and moved on, so the same
  defect shipped to every project and maintainers heard about it only by accident.
- **`shared/feedback/tools/kit-issue.sh`.** `add` records a structured field report (kind, command,
  observed vs expected, evidence, kit version, platform) in `.tlk/kit-issues.md`. A repeat title
  bumps `Seen:` instead of duplicating. `slow`/`hang` require measured `--evidence`. Project-root
  and `$HOME` paths are redacted, including `D:/…` and `D:\…` forms. `submit` previews the
  issue body and searches for similar issues. `submit --confirm` runs `gh issue create` on
  `bthos/talaka` (`TALAKA_ISSUES_REPO` overrides). `link` and `dismiss` close the loop.
- **Prompts.** `PIPELINE.md` gains *Kit issues — report what the kit got wrong*: what counts, the
  command, and the rules (never fabricate to get past it, never edit `talaka/`, never file without
  the user). The coordinator offers pending entries to the user once per session at STOP/END.
  Every agent and skill carries a short *Kit issues* block, guarded by
  `tests/lint/structure.test.sh`.
- **`kit.sh`** lists them under *Kit issues (field reports)*.

### Fixed — `promote.sh` no longer spawns a subprocess per file and per entry

- **The Stop hook stalled for minutes on Windows/Git-Bash.** `promote.sh` runs after every memory
  write (`log.sh`) and on session exit (`tick.sh`), and its cost was dominated by process count, not
  data. A tree with 44 daily L2 files (~860 lines) cost 150–250 spawns per run; an MSYS fork costs
  ~1 s there (fork emulation plus per-exec antivirus scanning) with only ~12 % of that being real
  work, so runs took 2–5 minutes and grew linearly with the number of daily files. Downstream:
  `log.sh` appeared to hang, agents skipped memory logging, session exit stalled.
- **What changed.** `list_entries` now takes many files and walks them in **one** `awk` process,
  and steps 2a (single-shot high-confidence) and 2b (2-strike) share that one buffer instead of
  re-walking the tree once each. Step 1 batches its probe into a single `grep -l` and rewrites every
  pending id in a single `python3` process. Step 3 resolves `supersedes:` with one `awk` per L3 file
  instead of a `grep`/`sed`/`grep`/`grep`/`awk` chain per link. The per-entry helpers `norm_key`
  (was `normalise_key`) and `l3_target_for_type` return through a global rather than `$(...)`, which
  forked a subshell on every single L2 entry.
- **Result.** Output is byte-identical — same promotions, same ids, same `source:` spans, same L4
  index. Measured on the reporter's class of machine: a 15-file tree went 84 s → 11 s, and a
  no-op steady-state run over 28 daily files went 103 s → 9 s. Cost is now flat in the number of
  daily files; per-promotion spawns are paid only when something is actually promoted.
- **A performance contract now heads the file** so the next edit does not quietly reintroduce a
  per-file walk, and `tests/memory/promote.test.sh` gains guards for the single-pass parse
  (file-boundary flush, end-of-input flush, per-file line numbers, headerless daily files).

### Fixed — `judge.sh` distinguishes a broken judge from a failing score

- **Every failure mode collapsed into a clean-looking `0`, exit `0`.** Missing auth, a timeout, an
  error page, or any output that was not a bare digit fell through to `*) echo "0"` — so a broken
  environment produced plausible metrics instead of noise. Recorded `accuracy` was `0` across the
  board and agents stopped trusting the number.
- **Exit `3` now means "the judge did not judge."** It is reported with the tail of the judge's
  stdout and stderr, and callers are told not to record it as accuracy 0. Exit `0` still means a
  real verdict on stdout; `2` stays usage error. `program.md` rule 5 (uncertainty = failure) is
  unchanged — it governs the *model's* answer, and was never a licence to launder tool failures.
- **Parsing survives prose wrappers.** `head -c 1` turned `**0** — the output …`, `Verdict: 1`, and
  a digit on its own line after a preamble into `0` regardless of what the judge decided. Extraction
  now tries, in order: a bare digit, a standalone digit line (markdown decoration allowed), a
  labelled verdict, then a leading digit followed by punctuation. A digit buried in prose
  (`1 error occurred: …`) is deliberately **not** accepted — that is reported as broken.
- **`judge.sh --self-test`** scores one trivially-satisfiable pair and fails loudly if the pipeline
  cannot produce `1`, turning silent rot into an immediate setup error.
- **`ratchet.sh` aborts the round** when the judge fails instead of scoring every eval entry 0 for
  both variants and "deciding" on noise; the live file is reverted to baseline and nothing is
  logged. Bagnik and Veles are instructed not to record accuracy on a non-zero judge exit.

### Fixed — `record-metrics.sh` no longer creates the directory it was pointed at

- **`mkdir -p "$feature"` trusted the caller completely,** so an unprefixed slug
  (`--feature 2026-08-10-club-invite-link`) created `./<slug>/metrics.jsonl` at the current working
  directory. The row was silently missing from the live feature's `metrics.jsonl` and Veles' fleet
  view undercounted the run; it was found only because a commit agent noticed untracked files.
- **`--feature` is now resolved against something that exists** — the path as given, its `/archive/`
  counterpart (the archive race), or a bare slug looked up under `.tlk/{features,archive,audits}`.
  Unresolvable input exits 2 and writes nothing, neither the per-feature row nor the fleet-wide cost
  row. The confirmation line names the resolved path, and the recorded `"feature"` field carries it
  too, so an auto-prefixed slug aggregates with the paths agents pass.

### Added — progress entries in `handoff-log.md` (partial results survive the run)

- **Every worker now logs mid-run, not only on the way out.** The handoff log takes two kinds of
  entry: a **progress** entry at each meaningful checkpoint, and the single **return** entry that
  ends the run. Progress entries use `## HH:MM [Worker] [context] progress` with `Result:`,
  `Artifacts:`, `Next:` — deliberately **no `→ Coordinator` arrow** (the arrow means "I have
  returned") and **no `Recommend:` line** (nothing is being handed over, so there is nothing to
  route).
- **Why.** A worker's context dies when it returns, so anything that did not fit the one-line
  `Result:` is lost — including results that are genuinely valuable but not hand-off-ready: a build
  that compiles with no tests run yet, a suite that produced three failures nobody has diagnosed,
  an autoresearch round that was rejected. A run that is interrupted now still leaves evidence.
- **Triggers documented per agent.** Cmok logs the build-green-but-untested state, focused-test
  results, tech-plan divergences, and each chunk of a long-running build. Bagnik logs suite results
  before diagnosing them, the security/PII sweep, and the spec-compliance tally. Yaga logs
  hypotheses written, probes injected (instrumentation is now live in the tree), and every
  hypothesis confirmed *or eliminated*. Zlydni logs before the commit and before the irreversible
  archive move. Veles logs per round. Mokash logs per document. The in-pipeline skills
  (requirements-eliciting, ux-designing, mockups-creating, architecture-planning) and the
  artifact-producing side skills (cli-designing, patterns-adapting, tasks-researching,
  codebase-mapping, consistency-auditing, bugs-diagnosing) carry the same instruction, tuned to
  their own phase boundaries — including the negative results (an approach eliminated, a pattern
  deliberately not ported) that never survive into a return entry.
- **Coordinator behaviour is unchanged.** It routes on the last **return** entry; progress entries
  are read for status, for a run that died mid-way, and to see whether a fix loop is converging.
  Routing Table gains an explicit `progress → invoke nothing` row.
- **Bootstrap headers updated** — `new-feature.sh`, `new-cli.sh`, and the five
  `skills/*/templates/handoff-log.md` templates document both entry kinds.
- **Enforced by tests.** `tests/lint/structure.test.sh` gains
  `every_agent_documents_progress_entries` and `progress_entry_format_has_no_arrow_or_recommend`.
- **Veles invariant added** (`templates/autoresearch/program.md` #9): a mutation that removes or
  weakens a prompt's logging instructions is rejected regardless of composite. Logging costs tokens,
  so the cost term will always argue for deleting it — that trade is not the ratchet's to make.

### Changed — Cmok runs focused tests; full regression stays Bagnik's

- **Cmok no longer runs the full test suite.** During a build it runs only the tests covering what
  it changed — the feature's own tests plus tests for the files it touched — and in a fix loop it
  re-runs the exact tests Bagnik reported failing plus that focused set. Two exceptions where it
  still runs everything: a cross-cutting change (shared config, build tooling, dependency bump,
  wide rename) with no meaningful subset, or an explicit request in the invocation prompt.
- **Why.** Full regression on every build *and* every fix-loop iteration was the pipeline's largest
  avoidable cost, and it bought nothing: Bagnik re-runs the whole suite immediately afterwards, so
  the gate's verdict was never based on Cmok's run.
- **New optional config field** — `Focused test command:` in `PROJECT.md.template`, warn-only in
  `validate-config.sh`. Cmok appends a path/pattern to it. Left as a placeholder, Cmok filters the
  full test command itself. Bagnik must never substitute it for the gate.
- **Cmok's return entry names what it ran** (`Tests run: focused — <pattern>. Full regression: not
  run`), and Bagnik's prompt states that a Cmok "done" never means regression is green.
- **Enforced by tests.** `cmok_does_not_run_full_regression` and `bagnik_owns_full_regression` in
  `tests/lint/structure.test.sh`. Backed by `program.md` invariant #10 — Veles may reword the rule
  but must not flip which worker runs what.
- **Migration:** none required — `Focused test command:` is optional and absent copies of
  `.tlk/PROJECT.md` keep working. Add the field to yours if your suite is slow enough to matter.

### Changed — coordinator-driven routing (agents no longer invoke agents)

- **Routing moved out of the agents and into a single coordinator.** Previously each agent decided
  who ran next and launched it via the Agent tool — Bagnik auto-invoked Cmok or Zlydni, Cmok
  auto-invoked Bagnik and Mokash, architecture-planning re-invoked Bagnik, Yaga launched Cmok,
  requirements-eliciting and ux-designing launched their successors, and Zlydni backgrounded
  `autoresearch/run.sh`. Every one of those chains is removed. **No agent and no skill invokes
  another agent.** A worker does its task, appends one return entry to `handoff-log.md`, and
  returns; the coordinator — the main session — reads the log and decides who runs next.
- **Why.** A chained agent sees only its own slice, so it cannot detect a fix loop that is not
  converging, a gate failing twice for the same opaque reason, or two workers recommending each
  other. Nesting also loses context at every hop and removes the user's ability to intervene
  mid-chain. The coordinator holds the whole event track and can do all three.
- **Return entry format** (replaces the old `[From] → [To]` handoff entry):
  `## HH:MM [Worker] → Coordinator [context] [done|pass|fail|blocked]` plus `Result:`,
  `Artifacts:`, `Recommend:`, `Why:`, `Blockers:`. The `→ Coordinator` target is literal.
  Bagnik still writes `PASS`/`FAIL` uppercase in `Result:` — `autoresearch/tools/build-eval-set.sh`
  parses it, and its existing regexes still match the new header.
- **`PIPELINE.md.template` restructured.** *Handoff Protocol* → **Coordinator Protocol**: worker vs
  coordinator roles, the one routing rule, the coordinator loop, the return entry format, a
  **Routing Table** keyed on `(last worker, context, status)`, **Loop breaking** rules (stop after
  three unproductive fix cycles; surface `@yaga` after a second opaque failure), the invocation
  prompt template, and per-worker invocation checklists. The old *Handoff Map* is superseded by the
  Routing Table.
- **Bagnik's role is now assigned, not inferred.** It used to deduce test gate vs code QA from its
  caller; with no caller, the coordinator states the context in the invocation prompt.
- **Zlydni no longer fires autoresearch.** It recommends `@veles` instead of backgrounding
  `run.sh` — starting a mutation loop over installed agent files is a coordinator/user decision,
  not a side effect of a commit.
- **Veles invariant added** (`templates/autoresearch/program.md` #8): a mutation that introduces an
  agent-to-agent invocation is rejected regardless of its composite score.
- **Enforced by tests.** `tests/lint/structure.test.sh` gains two guards: no shipped prompt under
  `agents/`, `skills/`, or `templates/` may contain an invocation imperative (`auto-invoke`,
  `use the Agent tool`, `launch agent …`, `re-invoke @…`), and every agent must state the
  no-invocation rule explicitly so it survives a trimmed context.
- **Migration:** if you have customised installed copies under `.claude/agents/` or `.claude/skills/`,
  the update merge will surface these edits as conflicts. Resolve toward the kit version — a
  customised agent that still auto-invokes will keep chaining and bypass the coordinator's
  loop-breaking.

### Added — 3-way merge on update (autoresearch edits survive kit refreshes)
- **Installed agents/skills are now reconciled with a 3-way merge on update instead of being
  skipped or clobbered.** Previously, once Veles (`autoresearch/tools/ratchet.sh`) ratcheted a
  whole-file improvement into `.claude/agents/*.md` (or `apply-patches.sh` appended a block), the
  next `update.sh`/`init.sh` either skipped the file (kit changes never landed — silent drift) or,
  under `--force`/overwrite, discarded the local improvement. The refresh now merges
  `local ⨝ base ⨝ new-kit`.
- **Merge base snapshot (`.tlk/.base/`).** `install-helpers.sh` snapshots each kit file it installs
  as the merge ancestor. This is mandatory rather than optional: the installed copies are gitignored
  (`talaka_gitignore_render` enumerates them), so git holds no ancestor to recover. `update.sh` also
  seeds the base pre-pull for the first update after adopting this feature. The base store is written
  **only by the installer, only from kit source** — Veles/apply-patches must never touch it (a
  comment in `ratchet.sh` records why).
- **Conflict handling.** Non-overlapping changes merge silently. A true overlap is interactive
  (`[k]eep-merged with markers / take-[o]urs / take-[t]heirs / [d]iff`); under
  `--skip`/`--non-interactive` the local copy is kept and the incoming kit is dropped to
  `.tlk/.conflicts/<path>.newkit` for review (base is *not* advanced, so the next update re-attempts);
  `--force`/`--overwrite-all` takes the kit version.
- **Readable diffs + CRLF fix.** The interactive conflict prompt (`init.sh`) now renders a colored,
  word-level, CR-normalized diff (`git diff --no-index --word-diff`) with a `+adds / -dels` summary
  instead of a plain `diff -u`. All merge/diff/compare paths strip `\r` first, and `*.md` /
  `*.template` are pinned to `eol=lf` in `.gitattributes` — a CRLF-source-vs-LF-copy mismatch (under
  `core.autocrlf=true`) no longer reports a one-line change as a whole-file diff.
- New helpers in `lib.sh`: `kit_base_write`/`kit_base_has`/`kit_base_path`, `kit_strip_cr`,
  `kit_three_way_merge`, `kit_three_way_merge_tree`, `kit_render_diff`, `kit_render_conflict`.
  Covered by `tests/lifecycle/merge_helpers.test.sh` (unit) and
  `tests/lifecycle/merge_on_update.test.sh` (end-to-end).

### Added — three more skills (research, prompt-building, critical-thinking)
- **`tasks-researching`** — pre-planning research. Reads the codebase + external sources, documents
  **only** verified findings (never assumptions), evaluates alternatives, and converges on ONE
  recommended approach in `research-brief.md`. Read-only / design-only; hands off to
  `/architecture-planning`. Talaka-native adaptation of the Microsoft edge-ai *task-researcher* role.
  Bootstrap: `.claude/skills/tasks-researching/new-research.sh <slug>` →
  `.tlk/features/YYYY-MM-DD-research-<slug>/`. Covered by `tests/skills/researching-tasks.test.sh`.
- **`prompts-building`** — prompt engineering. A Builder/Tester loop that authors and validates
  agent/skill prompts against the kit's own conventions (kit tool names, calm imperative voice,
  standard section layout, memory/handoff wiring). Edits prompt files (L0), not application code;
  complements Veles' automated ratchet. Ad-hoc utility — no bootstrap.
- **`assumptions-challenging`** — critical-thinking side-loop. Challenges assumptions and
  stress-tests an approach before it's committed; advisory and read-only (it questions, it doesn't
  edit or decide) and deliberately does **not** claim L1 hot state so it can be invoked mid-pipeline
  without displacing the active agent. Ad-hoc — no bootstrap.
- **Renamed** `thinking-critically` → `assumptions-challenging` to satisfy the skill naming
  convention (noun-first, then gerund). No downstream references existed yet.
- All three are auto-discovered by `init.sh`/`lib.sh` (no registry edits). README and
  `PIPELINE.md.template` updated (skills tables, invocation reference, handoff map).

### Added — `decay-variants.sh` (Навь retention)
- **`autoresearch/tools/decay-variants.sh`** — the one sanctioned way to prune variant
  history (`.tlk/autoresearch/variants/`). Deletes round snapshots older than a retention
  window (`--days`, default 90), records each pruned round in `runs/decay.jsonl` *before*
  removal so the audit trail outlives the snapshot, and supports `--dry-run`. Veles never
  prunes inline during a ratchet round; its guardrail now points at this helper. Covered by
  `tests/autoresearch/decay-variants.test.sh`.

### Added — three new skills (mined from session history)
- **`codebase-mapping`** — codebase onboarding. Produces a structured `map.md` of an unfamiliar
  repo (orientation, tree, entry points, component boundaries, invocation edges, conventions).
  Design-only; hands off to `/architecture-planning` or `/requirements-eliciting`. Bootstrap:
  `.claude/skills/codebase-mapping/new-map.sh <slug>` → `.tlk/maps/YYYY-MM-DD-<slug>/`.
- **`consistency-auditing`** — cross-corpus drift audit. Sweeps a file set (agents, skills,
  scripts, docs, config) for hardcoded values, contradictions, terminology drift, duplication,
  gaps, and platform pitfalls; emits a ranked, located `audit.md` with a recommended fix per
  finding. Hands fixes to `@cmok`. Bootstrap: `.claude/skills/consistency-auditing/new-audit.sh
  <slug>` → `.tlk/audits/YYYY-MM-DD-<slug>/`. Complements the mechanical
  `shared/audit/tools/lean-claude.sh`.
- **`patterns-adapting`** — external pattern → project fit. Researches a gist/repo/tool, names
  the core insight, separates essential mechanics from incidental context, and designs the
  adaptation as a self-contained carrier (skill/agent/tool). Design-only; hands off to
  `/architecture-planning`. Bootstrap: `.claude/skills/patterns-adapting/new-adaptation.sh
  <slug>` → `.tlk/features/YYYY-MM-DD-adapt-<slug>/`.
- All three are auto-discovered by `init.sh`/`lib.sh` (no registry edits), follow the design-only
  + handoff convention, ship `new-*.sh` bootstraps + templates, and are covered by per-skill
  tests under `tests/skills/`. README and `PIPELINE.md.template` updated (skills tables,
  invocation reference, handoff map).

### Changed — BREAKING: renamed to Talaka
- **The kit is renamed from `agentic-kit` to `Talaka`.** Clean break — there is **no
  automatic migration**; existing installs must be torn down with the old version first
  (steps below). Tag this commit as the first major release (`v1.0.0`). Every user-facing
  and structural name moved:
  - **Brand/display:** `agentic-kit` → **Talaka** (menus, banners, docs).
  - **Submodule directory convention:** `agentic-kit/` → `talaka/`.
  - **Artefacts/state directory:** `.akt/` → `.tlk/` (still overridable with `ARTEFACTS_DIR`).
  - **Config + manifest filenames:** `.agentic-kit.cfg` → `.talaka.cfg`, `.agentic-kit.files` → `.talaka.files`.
  - **Managed-block markers** in `CLAUDE.md`/`AGENTS.md`/`.gitignore`:
    `<!-- agentic-kit:start -->`/`:end` → `<!-- talaka:start -->`/`:end`;
    `# >>> agentic-kit (managed) >>>` → `# >>> talaka (managed) >>>`.
  - **Internal lib API:** `agentic_block_*` / `agentic_gitignore_*` → `talaka_block_*` / `talaka_gitignore_*`;
    `AGENTIC_*` constants → `TALAKA_*`.
  - **Single source of truth:** brand now derives from `KIT_BRAND` / `KIT_SLUG`
    (in `kit.sh` and `shared/lifecycle/tools/lib.sh`) — future rebrands change those two values.

  **Migration for existing installs (do this *before* updating the submodule):**
  1. With the **old** version still checked out, run `teardown.sh` to strip the old `.akt/`,
     config files, and managed blocks from `CLAUDE.md`/`AGENTS.md`/`.gitignore`.
  2. Update the submodule and rename its directory to `talaka/`
     (`git mv agentic-kit talaka` and fix the path in `.gitmodules`), or remove and re-add it.
  3. Re-run `talaka/shared/lifecycle/tools/init.sh`.

### Added
- **knowledge-curating (formerly Belun / Белун) — knowledge-wiki skill** (`skills/knowledge-curating/`). Karpathy's LLM-wiki
  pattern built into the kit: an LLM-owned, interlinked markdown wiki at `wiki/`
  sitting between raw sources and queries so knowledge compounds across sessions.
  Three operations (`/knowledge-curating ingest|query|lint`), three layers (immutable `sources/`,
  LLM-owned `pages/` + `index.md` + `log.md`, project-amendable `SCHEMA.md`), and a
  bootstrap script (`new-wiki.sh`, idempotent). The wiki lives at the **project root**,
  outside the per-developer (git-ignored) `.tlk/` tree — it's committed knowledge,
  kept ≤~100k tokens so direct reading beats retrieval machinery (no vector DB).
  Override its home with `BELUN_WIKI_DIR`. Tests: `tests/skills/knowledge-curating.test.sh`.
- **cli-designing (formerly Zhyzhal / Жыжаль) — CLI-factory skill** (`skills/cli-designing/`). The CLI Printing
  Press methodology as a design-only kit skill: find the API's Non-Obvious Insight,
  absorb competitor table stakes (anti-gaming rule: they're Priority 1), classify the
  domain archetype, and design ~10–15 deep commands with local persistence
  (sync/search/sql) under a hard agent-native contract (typed exit codes 0/2/3/4/5/7,
  `--json`/`--compact`/`--dry-run`/`--stdin`, auto-JSON when piped, bounded output).
  `new-cli.sh <slug>` bootstraps a normal feature folder with `research-brief.md`,
  `design.md`, and `scorecard.md` (two-tier 100-point QA contract; Bagnik gates code
  QA at ≥85 via scorecard → dogfood → proof-of-behaviour → optional read-only live
  smoke test), then hands off to `/architecture-planning`. Tests: `tests/skills/cli-designing.test.sh`.
- **Test suite (`tests/`).** Zero-dependency bash harness (`tests/lib.sh`) + runner
  (`tests/run.sh`) covering the lifecycle layer (`lib.sh` managed blocks, manifest,
  SHA-gated teardown, init↔teardown round-trip), memory (init/promote/rollover/
  search + the new writers), autoresearch (build-eval-set, judge, ratchet incl. the
  invariant guard, mutate-agent guards), and structural lint (frontmatter, the
  no-plugin-dependency invariant, `bash -n`). GitHub Actions matrix
  (`.github/workflows/tests.yml`): ubuntu + macos + windows, plus a no-python job.
  `.gitattributes` pins `*.sh`/`*.py` to LF so Windows checkouts don't corrupt shebangs.
- **Memory writer seams.** `memory/tools/log.sh` (append a validated L2 entry and
  auto-run promote) and `memory/tools/session.sh` (write L1 SESSION-STATE: active
  feature/agent/in-flight decisions) replace the old "hand-edit YAML" prose so the
  memory tree actually fills. `memory/tools/tick.sh` runs promote + rollover for
  schedulers.
- **Single-shot curation** in `memory/tools/promote.sh`: a `confidence: high` L2
  entry promotes to L3 immediately (the schema treats `high` as a rule), instead of
  waiting for the 2-strike rule — which previously left L3/L4/L1 perpetually empty.
- **Opt-in memory maintenance hook.** `memory/tools/memory-hook.sh` installs/removes a
  Claude Code `Stop` hook running `tick.sh`; `init.sh` offers it (`--with-hook` /
  `--no-hook`, prompt otherwise) and `teardown.sh` removes it. `statusline/tools/install-statusline.sh`
  gained a matching `--remove`; teardown now strips both kit entries from
  `.claude/settings.json` (preserving user hooks / a custom statusLine).
- **`kit.sh` "Optional components" submenu.** Multi-level menu to install/remove
  opt-in add-ons (statusline, AutoResearch, memory hook) with live `[installed]`/
  `[off]` status — a new add-on is one registry row. The menu now pauses
  (press-Enter) after an action so output isn't scrolled away by the redraw.
- **README scheduling guide.** Per-OS recipes (Claude hook, cron, launchd, Windows
  Task Scheduler) for `tick.sh`, plus a caveated opt-in section for AutoResearch.

### Changed
- **Skills renamed from mythology to purpose-based gerund names** (aligning with
  Anthropic's skill-authoring naming convention — the `name` + `description` drive
  model selection, so the identifier now states the activity). Mapping:
  `vadavik`→`requirements-eliciting`, `lojma`→`ux-designing`, `cmok`→`mockups-creating`,
  `laznik`→`architecture-planning`, `yaga`→`bugs-diagnosing`, `belun`→`knowledge-curating`,
  `zhyzhal`→`cli-designing`. Invocations change accordingly (`/requirements-eliciting`, …).
  The six **agents keep** their mythology names (`bagnik`, `cmok`, `mokash`, `veles`, `yaga`,
  `zlydni`); this resolves the prior `cmok`/`yaga` skill-vs-agent name collision (the build
  agent is still `@cmok`, the debug agent still `@yaga` with its `debug-*` tooling and `DEBUG:`
  sentinel). **Migration:** re-run `update.sh` to install the new skill dirs; if the old
  `.claude/skills/{vadavik,lojma,cmok,laznik,yaga,belun,zhyzhal}` copies were kit-installed,
  remove them by hand (their names are no longer in the manifest).
- **Top-level `tools/` dissolved into components + `shared/<category>/tools/`.** The flat
  `tools/` grab-bag mixed cross-cutting kit plumbing with feature-specific scripts. It is
  removed; scripts now live in one of two homes, matching the convention `memory/tools/` and
  `autoresearch/tools/` already used:
  - **Components own their tools** — `memory/tools/memory-hook.sh`, and the new
    `statusline/tools/{statusline.sh,statusline.ps1,install-statusline.sh}`.
  - **Cross-cutting tools group by category under `shared/`** —
    `shared/lifecycle/tools/{init,update,teardown,lib,install-helpers}.sh`,
    `shared/project/tools/{validate-config,probe-project,feature-status,bump-version}.sh`,
    `shared/learning/tools/{distill-lessons,apply-patches}.sh`,
    `shared/debug/tools/{debug-log-server.py,debug-log-server.sh,debug-strip.sh}`,
    `shared/deferred/tools/{defer,collect-deferred}.sh`,
    `shared/audit/tools/lean-claude.sh`.

  `lib.sh` now derives the kit root three levels up from its new home, so every sourcing
  script resolves paths unchanged. **No shims** — all references across agents, skills,
  templates, `kit.sh`, docs, and tests were rewritten. Update any direct path references in
  CI or scripts (e.g. `talaka/tools/init.sh` → `talaka/shared/lifecycle/tools/init.sh`);
  installed users heal automatically on the next `update.sh`.
- **Agents and skills now actually write L1 SESSION-STATE.** The `session.sh` writer
  seam existed but nothing called it, so `.tlk/SESSION-STATE.md` sat at the init stub
  forever. Every foreground agent/skill now registers itself as the **active agent**
  on entry (`session.sh agent <name>`); feature originators (Vadavik, Zhyzhal) also
  set the **active feature**; and the decision-making agents (Lojma, Laznik, both
  Cmoks, Yaga, Zhyzhal) **record in-flight decisions** as they go (`session.sh
  decision …`), which Zlydni promotes to L2 and clears at feature close. Background /
  parallel agents (Mokash, Veles) deliberately skip the active-agent write so they
  don't clobber the foreground owner of the singular field. The L1 contract is now
  documented in `templates/memory/SCHEMA.md` ("How agents must use memory").
- **`.gitignore` block now treats the kit as per-developer — it commits nothing.**
  Previously the managed block ignored only an enumerated set of "ephemeral" paths
  and deliberately left `.tlk/PIPELINE.md` + `.tlk/PROJECT.md` tracked so a team
  could share them. But Talaka is a per-developer tool (teammates may not use
  it at all), so committing any of its state imposed it on the repo. The block now
  ignores **all of `.tlk/`** (memory, features, PIPELINE.md, PROJECT.md, bookkeeping)
  plus the **kit-installed `.claude/agents|skills` copies** (enumerated by name so a
  team's own `.claude/` content stays tracked; these are per-developer because Veles
  ratchets them in place). The committed `CLAUDE.md`/`AGENTS.md` include is kept — it
  points at `.tlk/PIPELINE.md`, a harmless no-op for anyone who doesn't run the kit.
  A second kit user just re-runs `init.sh` to regenerate everything locally.
- **Belun's wiki moved from `.tlk/wiki/` to the project root `wiki/`.** With all of
  `.tlk/` now git-ignored, the wiki — which is *meant* to be committed — was relocated
  out of the per-developer tree so it stays tracked. `new-wiki.sh` no longer follows
  `ARTEFACTS_DIR`; override the location with `BELUN_WIKI_DIR` instead.
- **Renamed `talaka.sh` → `kit.sh`.** Shorter and no longer repeats the folder
  name (`talaka/kit.sh`). Same interface — interactive menu and single-action
  dispatch (`kit.sh status`, `--list-json`, `--help`).
- **`.tlk/PROJECT.md` is no longer part of the overwrite prompt.** It is meant to
  diverge from the template, so init/update keep it silently and reset it only with
  `--force`. A new `PROJECT_SHA` in `.talaka.cfg` drives a non-noisy notice when
  the *template* itself changes (new config fields). The conflict prompt's `[d]iff`
  option is now documented.

### Fixed
- **AutoResearch ratchet crashed on every run.** `ratchet.sh` and
  `templates/autoresearch/tools/record-metrics.sh` referenced an undefined
  `$ARTEFACTS_ROOT` under `set -u`, aborting before any scoring. Corrected to
  `$ARTEFACTS`.
- **Standalone `memory/tools/init.sh` failed to seed template stubs.** After
  templates were relocated to the kit-root `templates/memory/`, the script still
  resolved its template dir one level too shallow (`memory/templates/memory`),
  so `cp` aborted under `set -e`. The main `init.sh` swallowed this as a
  non-fatal warning, leaving the memory tree without its `SCHEMA.md` and L3
  stubs. The script now resolves the kit root correctly and seeds all stubs.

### Changed
- **Unified directory-path variable names** in the subpackage scripts. `KIT_DIR`
  previously named three different directories depending on the script's
  location (the kit root in `shared/lifecycle/tools/`, but `autoresearch/` and `memory/` in those
  subpackages). Now `KIT_DIR` always means the kit/submodule root; the
  autoresearch scripts use **`PKG_DIR`** for their own package directory.
  `shared/learning/tools/apply-patches.sh` dropped a redundant local recompute in favour of the
  `SCRIPT_DIR` already provided by `lib.sh`, and `talaka.sh` renamed its
  `ROOT` local to `PROJECT_ROOT` to match the rest of the codebase.
- **Unified artefacts-directory variable names** across all shell entry points.
  The codebase previously used three schemes for two concepts. Now: the public
  override env var is **`ARTEFACTS_DIR`** everywhere (unchanged for the
  memory/autoresearch scripts that already used it); the resolved-path local is
  **`ARTEFACTS`**; the dir-name-only local is **`ARTEFACTS_NAME`**. `lib.sh`,
  `init.sh`, `update.sh`, `teardown.sh`, and `talaka.sh` dropped the old
  `ARTEFACTS_DIR_NAME` / `ART` / `ART_NAME` names.
- **BREAKING (minor):** the `ARTEFACTS_DIR_NAME` environment variable is no
  longer honored. It was only ever read by the `lib.sh`-based tools
  (`init`/`update`/`teardown`/launcher); they now read `ARTEFACTS_DIR` like
  every other script. If you exported `ARTEFACTS_DIR_NAME` to relocate the
  artefacts directory, export `ARTEFACTS_DIR` instead. The `.talaka.cfg`
  key remains `ARTEFACTS_DIR` (unchanged).

### Added
- **Yaga (Яга)** — diagnostic side-loop for hard bugs. Ships as both a skill
  (`/bugs-diagnosing`, hypothesis design) and an agent (`@yaga`, instrument → observe →
  hand-to-Cmok → strip). Includes a single-file Python 3 **debug log server**
  (`shared/debug/tools/debug-log-server.py`, loopback-only HTTP, `/log` `/console` `/network`
  `/tail` `/stream` `/shutdown`, JSONL output), a bash/netcat fallback
  (`shared/debug/tools/debug-log-server.sh`), a sentinel-based strip helper
  (`shared/debug/tools/debug-strip.sh`), paste-ready probe snippets for JS/TS, Python, Bash,
  Go, and Java/Kotlin, plus a browser bootstrap that hooks `console.*`,
  `window.onerror`, `unhandledrejection`, `fetch`, and `XMLHttpRequest`.
  Investigations live in `.tlk/debug/YYYY-MM-DD-<slug>/` and archive to
  `.tlk/archive/debug/<slug>/`. Cmok and Bagnik now suggest `@yaga` when the
  same bug recurs or the gate fails twice for non-obvious reasons. Pipeline
  template documents Yaga as a side-loop that splices into the main flow only
  when invoked.

### Removed (BREAKING)
- **`--ide=` flag** and all Cursor / GitHub Copilot generation. Previously
  `init.sh`, `update.sh`, and `teardown.sh` produced and managed three parallel
  install trees (`.claude/`, `.cursor/`, `.github/`). The kit now installs
  **one** Claude-shaped layout. Cursor, GitHub Copilot, Codex, and other
  workspace-aware tools read `AGENTS.md` — the kit writes it alongside
  `CLAUDE.md` with the same managed include block. `init.sh` rejects
  `--ide=*` with exit code 2 and a message pointing at this CHANGELOG.
- **`cursor_rule_name` / `cursor_subagent_name`** YAML keys on agent and skill
  files, and the **`cmok-build`** subagent shim that worked around Cursor's
  namespace clash between the `cmok` skill and `cmok` agent. The build agent
  is just `@cmok` again everywhere.
- `shared/lifecycle/tools/init.sh` lost ~500 lines of Cursor/Copilot helpers
  (`cursor_subagent_*`, `write_cursor_subagent`, `setup_cursor`,
  `write_github_agent`, `write_github_instructions`, `setup_github`,
  `extract_yaml_field`, `escape_yaml_double`, `strip_frontmatter_body`,
  `yaml_truthy_is_background`, and the interactive IDE picker).

### Migration

Run `talaka/shared/lifecycle/tools/update.sh` once. It refreshes the pipeline, agents,
and skills the same way it always has, then sweeps the legacy `.cursor/` and
`.github/` trees. If you edited any of those files locally, they are
preserved with a `[skipped: locally modified]` warning — remove them
manually if no longer needed.

### Added
- **`talaka.sh`** — single stage-aware interactive launcher. Detects install
  state (not installed / needs config / ready) and only offers actions that fit.
  Supports `<action>` positional argument for non-interactive / CI use,
  `--list-json` for machine-readable action registry, and `--help`.
- **`update.sh --help`** and **`teardown.sh --help`** — every top-level entry
  point now prints its own usage instead of falling through to `init.sh`.
- **`teardown.sh`** now accepts `--non-interactive` / `-n` as aliases for
  `--yes` / `-y`, matching `init.sh`'s flag conventions.
- `.github/workflows/shellcheck.yml` — CI lints all shell scripts on push/PR.
- `.shellcheckrc` — repo-level lint configuration with reasoned exclusions.
- `CHANGELOG.md` — this file.
- `shared/project/tools/bump-version.sh` — rejects non-semver versions (`X.Y.Z`, integers only)
  before bumping; previously a malformed `version` field could produce nonsense
  like `1.20.-1`.

### Changed
- `init.sh` — installs both `CLAUDE.md` and `AGENTS.md` with the same managed
  include block. The `talaka_block_*` lib helpers no longer take an
  `ide_label` argument (the embedded comment names talaka instead).
- `update.sh` — automatically sweeps legacy `.cursor/agents/`,
  `.cursor/skills/`, `.cursor/rules/`, `.github/agents/`,
  `.github/instructions/`, and the managed block in
  `.github/copilot-instructions.md` after each refresh. Manifest-SHA safety
  is preserved: only files the kit installed and the user did not edit are
  removed; locally-edited files are skipped with a warning.
- `teardown.sh` — consolidated the old Cursor and GitHub Copilot teardown
  sections into a single "Legacy IDE artefacts" sweep, using the same
  manifest predicate. The dedicated sections were renumbered.
- `shared/lifecycle/tools/lib.sh` — gained `kit_managed_file_remove`, `kit_managed_tree_remove`,
  `kit_include_block_remove`, `kit_rm`, `kit_rm_rf`, `_manifest_drop`
  (lifted from `teardown.sh` so `update.sh` can use them). The last two
  manifest-mismatch branches in the file/tree removers now `return 1` so
  callers can count "skipped" vs "removed" accurately.
- `init.sh` — silent `|| true` after `probe-project.sh` and `memory-init.sh`
  replaced with explicit `warn` messages so failures are audible without
  aborting the install.
- README.md — promoted `talaka.sh` to primary human entry point in
  Quick start; reordered lifecycle scripts table; documented Windows /
  MSYS2 / bash >= 4.0 requirement.

### Security
- `talaka.sh` teardown handler — user-supplied `extra args` are now
  word-split into a bash array and passed as `"${teardown_args[@]}"` instead
  of an unquoted `$extra` expansion. Closes a `; rm -rf …` injection vector
  that required a TTY-typed input but was unsafe in principle.

### Removed
- `kit-menu.sh` (untracked draft) — superseded by `talaka.sh`.
- `init.sh`, `update.sh`, `teardown.sh` moved from kit root to `shared/lifecycle/tools/`
  (`talaka/shared/lifecycle/tools/init.sh`, `shared/lifecycle/tools/update.sh`, `shared/lifecycle/tools/teardown.sh`). No shims
  provided; update any direct path references in CI or scripts.

## Earlier history

Pre-CHANGELOG history is in `git log`. Notable structural moves:

- `lib.sh` -> `tools/lib.sh`
- `PIPELINE.md.template` / `PROJECT.md.template` -> `templates/`
- Mokash agent added (documentation role)
- Memory layered tree (`SCHEMA.md`, L1-L4) introduced
- `.tlk/` adopted as the single home for kit-managed project state

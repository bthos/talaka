# Dashboard, memory and self-improvement

What the kit remembers, how agents get better over time, and the page that shows all of it.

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

**Triage in Today.** In *Needs you*, <kbd>j</kbd> and <kbd>k</kbd> move between items. <kbd>x</kbd> adds the focused item to the **Plan**: a numbered list, in the order you picked, that you paste into your session as is (<kbd>c</kbd> or *Copy plan*). Each entry carries the item, why it is there and the command to start with. <kbd>Shift</kbd>+<kbd>J</kbd>/<kbd>K</kbd> or the arrows reorder the plan. <kbd>z</kbd> snoozes an item for a day. <kbd>d</kbd> dismisses it until it changes: a new deferred decision is a new item. <kbd>Enter</kbd> opens it. STOPs and fix loops can go in the plan but cannot be snoozed or dismissed. Picks, snoozes and dismissals are stored in this browser's `localStorage`, per project. Nothing is written to `.tlk/`, so the dashboard stays read-only, and another browser or device starts clean.

**Deep links.** `index.html#item/features/<slug>` opens that feature's panel over Today (`#item/side-tasks/<dir>`, `#fact/<mem_id>` and `#file/<path>` work too). The coordinator ends its STOP questions with one, and notifications carry one.

**Live mode.** In Chrome or Edge, *Snapshot* in the top bar switches to reading the project folder directly through the File System Access API: pick the project root once, and the page re-reads it every 5 seconds. The folder handle and a text cache keyed by path, size and mtime live in the browser's IndexedDB; both are rebuilt from the files whenever they are missing.

**Where Settings comes from.** The kit's knobs live in one registry, **`shared/config/parameters.tsv`**: name, kind, default, unit, area, where to change it, what reads it, and its effect. `snapshot.sh` writes it to `params.js`, together with the values of its environment settings found in `.claude/settings.local.json`, then `.claude/settings.json`, then the snapshot's own environment. Only registered names are read from those files, so nothing else in them (an API token in `"env"`, say) reaches the page. `PROJECT.md` and `program.md` values are read by the page itself, so they are live in Live mode. A lint test (`tests/lint/parameters.test.sh`) fails when the code reads a `TALAKA_*` setting, or `PROJECT.md` gains a field, that the registry does not list. Each row you can change has a **Copy** button with its `tlk config set …` command. `tlk config` reads the same registry in the terminal and writes the value where it is read.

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
| `collect-usage.sh` | Reads the per-message `usage` blocks out of the session transcript — input, output, 5-minute cache writes, 1-hour cache writes and cache reads, per model. Reads Claude Code (`~/.claude/projects/`) and omp (`~/.omp/agent/sessions/`, or the file omp names in `PI_SESSION_FILE`); `--harness claude\|omp` picks one, `--transcript <file>` reads a given file. Includes the session's subagent transcripts; given `--agent`, counts only the subagent that made that agent's `--mark-start` call. A model the price table lacks is priced from omp's own per-turn cost when the transcript has it. Matches the project on Windows whether the path reads `/c/…` or `C:\…`. Exits 3 rather than return a number it could not measure. |
| `pricing.json` | Prices per model **and per token kind**. The two cache-write TTLs are priced differently (1.25× and 2× input), so folding them together understates a Claude Code session badly. Carries `_source_url`, `_fetched` and `_verified`. |
| `fetch-pricing.sh` | Rewrites `pricing.json` from Anthropic's published price list. Run it before trusting a dollar figure; `--check` exits 4 when the table is stale. |
| `prices.json`, `price.sh` | **Your** price tables: any model the kit does not price (GPT, Gemini, a local model), negotiated partner or gateway rates, provider globs (`elitea-*`) and aliases (`my-gw/sonnet` → `claude-sonnet-5-5`). Two of them: `~/.config/talaka/prices.json`, yours for every project (`TALAKA_USER_DIR` moves it), where `price.sh set \| alias \| unset` write by default; and `.tlk/autoresearch/prices.json`, this project's overrides (`--project`), which win for the models they name. `price.sh promote [model…]` moves a project's entries into yours, keeping any that yours prices differently. The kit never writes either. `pricing.json` stays the kit's and is refreshed on update. One lookup, in `price.jq`, for `collect-usage.sh` and `estimate.sh`: project → yours → kit provider → kit model → the harness's own figure (when > 0) → the default rate, with a warning. `price_source` on each row names which (`user` = the project's, `global` = yours). `tlk price` lists the models no table prices, with the command for each; `tlk price --all` every model and where its price comes from; the dashboard's Cost view shows the same. |
| `record-metrics.sh --mark-start` → `record-metrics.sh` | The first call, on entry, writes the start time to `.tlk/autoresearch/runs/.start-<agent>`; the second reads it as `--since`, derives `--wall-ms`, writes the row and tags it `"source":"measured"`, with `"models"` listing each provider/model pair the run used (`provider`, `model`, `tokens`, `cost_usd`, `price_source`). Without a start the row is `"estimated"` (a caller's assertion) or `"none"` — and only `measured` rows feed the composite. After the row the mark moves on to its end, so a second row in the same run (one worker, two features) measures from there. Under a harness other than Claude Code or omp, `TLK_TRANSCRIPT=<file>` names the transcript. |
| `analyze-metrics.sh` | Reads the rows back. Ranks agents and skills by measured cost against the accuracy it bought, names the one with composite headroom, and prints how old the price table is. Veles runs this before picking a target. |

These tools are copied into `.tlk/autoresearch/tools/` by `autoresearch/install-tools.sh`, which `init.sh` runs on every install and kit update whenever `jq` is present — with or without AutoResearch, since every feature records its cost and gets an estimate (`--no-metrics` turns this off and is remembered; `--with-metrics` turns it back on). It refreshes a copy that is still exactly what an earlier kit shipped, and keeps one the project has edited.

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

**Lessons between your projects.** `tlk lessons` keeps the facts you pick in `~/.config/talaka/lessons.md`, and `tlk sync` takes them to your other devices. `tlk lessons candidates` lists what this project could give; only `share <id>` copies anything. In another project, `take <id>` (or `--stack`, `--all`) adds lessons to curated memory with `confidence: low`: agents find them by search and treat them as reference, not as rules. A lesson never replaces a fact the project learned itself. When the project sees the same thing on its own, `promote.sh` raises the entry to `medium` or `high`.

**Common operations:**

```bash
# Initialise (idempotent; runs automatically inside init.sh)
talaka/memory/tools/init.sh

# Search
talaka/memory/tools/search.sh "auth flow"
talaka/memory/tools/search.sh "auth flow" --layer l3 --top-k 10

# Why is it like this? A decision's history: what replaced what, and when
talaka/memory/tools/why.sh auth            # also: tlk why src/session.ts · tlk why mem_1a2b3c4d
talaka/memory/tools/why.sh                 # the latest changes of mind

# Context diet: skills and agents that never ran in the last 10 features, and
# curated entries no search returned (search.sh logs its L3 hits to
# .tlk/memory/search-hits.tsv; TALAKA_SEARCH_LOG=0 turns that off). Removes nothing.
talaka/shared/project/tools/diet.sh                # tlk diet · --features N · --json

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

**One question per acceptance criterion.** `judge.sh` splits the requirement into its criteria — the top-level list items of its *Acceptance…* section, or of the whole text when it has none; checkboxes and bare `AC1` placeholders dropped, nested items kept with their parent — and asks the judge about each one on its own, with the whole requirement as context. The verdict is `1` only when every criterion gets `1`; the first unmet one ends the run, and stderr names it (`criterion 2 of 5 not met: …`). A judge asked about a whole spec at once weighs it loosely; a decision model (omp's `judge` role, TypeSafe Jev) needs one explicit question about one observable fact. A requirement with no list is one question, as before. The split is plain text processing, no model, so the same requirement always splits the same way.

**The verdict is sampled, so the judge asks more than once.** A model can answer `0` then `1` on byte-identical inputs. `judge.sh` therefore asks the judge **N times (default 3)** and returns `1` only if **every** sample says `1`. Disagreement between samples is uncertainty, and `judge.md` rule 5 makes uncertainty a `0`. The first `0` ends the run, so a failing pair costs one call. Verdicts are cached in `.tlk/autoresearch/judge-cache/`, one file per criterion, keyed on the full prompt (`judge.md` + requirement + criterion + output), the judge command and N, so identical inputs return an identical verdict and an unchanged baseline is not paid for twice. `--no-cache` bypasses the cache; `--json` prints the votes, per criterion too (`{"verdict":0,"votes":[1,1,0],"samples":3,"cached":false,"criteria":[{"verdict":1,"votes":[1,1,1],…},…],"failed":2}`).

```markdown
- **Judge samples:** `3`   # 1..15; --samples N overrides per call
```

N lives in `PROJECT.md` next to the judge command rather than in `settings.json` `"env"`: that env reaches only Claude's own tool calls, so a ratchet run from a terminal would score with a different N than the same run from an agent.

**A second judge, from another model family.** One judge has one set of blind spots, and it is often the same model family that wrote the change. Name a second one, and Veles accepts a change only when both agree:

```markdown
- **Second judge command:** `gemini -p`   # any CLI: prompt on stdin, 0 or 1 on stdout
```

It is asked only about changes the first judge would accept, on the same candidates, so rejected rounds cost nothing extra. It needs its own CLI and key, and its provider bills you. Another Claude model works too (`claude -p --model opus --tools ""`), as a weaker check: the family is the same. Check it with `bash talaka/autoresearch/tools/judge.sh --self-test --second`. Under `tlk ratchet` it still runs as a CLI, never as a subagent.

When the judges disagree, the baseline stays and the case goes to `.tlk/autoresearch/disputes/<round>.md`: both judges' numbers, each verdict and the change. You settle it:

```bash
tlk ratchet disputes                   # list
tlk ratchet disputes show <round>
tlk ratchet disputes accept <round>    # or reject <round>
```

#### Run the ratchet through your coding agent (`tlk ratchet`)

`run.sh` calls a model CLI for every mutation, generation and verdict. **`tlk ratchet`** (`autoresearch/step.sh`) runs the same rounds through the agent in your session instead — Claude Code, omp or any other — so no model CLI or API key is needed:

```bash
tlk ratchet start --rounds=5          # optional --target=.claude/agents/cmok.md
tlk ratchet step                      # advance; prints the tasks for the agent
tlk ratchet status [--done]           # --done exits 0 once the run has ended
tlk ratchet stop
```

Each model call becomes a **task file** in `.tlk/autoresearch/agent/tasks/`. `step` ends with an `[AGENT ACTION REQUIRED]` prompt: hand each task file to a **fresh subagent** ("Read <task file> and do exactly what it says"), in parallel where the harness can, then run `step` again. A task file holds the role (`autoresearch/roles/`: mutator, generator, judge — what the subagent may and may not do), the model to use, the prompt, and the answer file the subagent writes.

**Why subagents, not the agent itself.** The scores mean something only while each call is isolated: the generator sees its variant and nothing else, the judge one criterion and one output, and nobody grades their own mutation. A fresh subagent keeps that; the session agent answering in its own context would not. Task files are **blind**: none says which variant it belongs to (a test checks this), and the orchestrating agent is told not to open them.

**Everything else stays in the scripts.** `step` replays the round from disk: answers found are used (through `agent-call.sh`, which stands in for the model CLI), missing ones are queued, and it stops at the first point that needs the agent. The eval set, caches, the invariant hashes, the composite and accept-or-revert are the same code as `run.sh`; only the transport differs. Between steps the live prompt is always the baseline. A round takes about three steps: the mutation; every generation of both variants; every verdict (all samples of all criteria at once — a `0` already known decides without the rest). Like `run.sh`, a run stops early after three rounds in a row without an accepted mutation.

**Unattended, with a loop.** `start` prints both:

- **Claude Code** — an interval: `/loop 15m Run \`talaka/kit.sh ratchet step\` and do what it prints. Stop the loop when it says the ratchet is finished.`
- **omp** — a count and a stop condition: `/loop <rounds×4+2> --until 'talaka/kit.sh ratchet status --done' Run \`talaka/kit.sh ratchet step\` and do what it prints.` omp's `/loop` has no interval: a duration there (`/loop 2h …`) is a total budget. Set `loop.mode` to `reset` so each iteration starts from a fresh session.

**Roles under omp.** The judge task asks omp to send its prompt to the **`judge` model role** (a decision model such as TypeSafe Jev, through eval's `judge()` with one `bool` question) and to write `1` when `P(yes) ≥ 0.7`. The mutator and generator run as task agents (`memory: false`; the generator read-only). In Claude Code they are ordinary subagents; the generator's model comes from the variant's front-matter, the judge's should be a small, fast one.

**What differs from `run.sh`:**

- **It needs a live session.** For cron or CI, keep `run.sh`.
- **No measured cost.** A subagent's answer carries no `total_cost_usd`, so the cost term is dropped for both variants, as for any plain-text generator (invariant 10). Accuracy alone decides.
- **Model choice is what the harness offers** a subagent (Claude Code's model aliases, omp's model roles), not any `--model` string.
- **Volume.** One round is `entries × 2` generations plus up to `entries × 2 × criteria × samples` verdicts, each a subagent. With a large eval set, set `Judge samples` to `1` in `PROJECT.md` for agent runs.

## Estimates from past work

The same measured rows also answer "what will this cost?". `estimate.sh` works by analogy and never guesses. It finds the archived features that look most like the one at hand: acceptance criteria in `spec.md`, words in its spec and plan, source paths those name, and kind (feature, fix, CLI, side-task). It then reports what those features measurably cost:

- **Range, not a number.** Tokens and cost as *typical* (the middle of the similar features, the 50th percentile or p50), the *usual range* (where the middle half landed, p25–p75) and the *bad case* (only 1 in 10 cost more, p90). Cost is re-priced at today's `pricing.json` from each run's per-kind token counts, so a price change doesn't skew old work.
- **Size.** S / M / L / XL, the quarter of *this project's* features the typical cost falls in.
- **Per agent, per model.** Ranges per agent, and the provider/model mix the similar features ran on.
- **Limit points.** Once runs have recorded how many points of the 5h and 7d windows they took (`"limits"`, written when the statusline keeps `.tlk/usage.env` fresh), tokens convert to points per provider/model pair. Different models use up limits at different rates. `estimate.sh --need` hands that to `pace.sh --need`, which says whether the next step fits before a window hits its stop threshold.
- **Spent, remaining, overrun.** What the feature has spent so far; `overrun` once that passes the bad case.
- **Calibration.** Zlydni closes each estimate after the commit (`estimate.sh --close`): actual ÷ the typical estimate goes to `runs/estimates.jsonl`. After three closed estimates, the median ratio scales later estimates (per kind when there are three of that kind), and the unadjusted typical figure is kept beside it.
- **Gate.** `Estimate gate` in `.tlk/PROJECT.md` (`cost=10 size=XL`) makes a large estimate a stop for the user before the build.
- **Price on the route.** `estimate.sh <feature> --agent <next> --line` prints one line the coordinator adds when it announces a step: `→ cmok · similar features: typical $1.40, bad case $3.10 (n=7) · this feature so far $2.15`. History, labelled as such; nothing when there is none.
- **Receipt.** `estimate.sh --receipt <feature>` says what a feature cost as it happened: measured cost per worker, wall time, fix loops, UAT rounds, limit points, and the estimate beside the actual. It needs no history. Zlydni saves it as `receipt.md` before archiving and shows it in its return entry, for every archived feature, finished or not.

Below `TALAKA_ESTIMATE_MIN_HISTORY` (5) measured features, it exits 3 rather than give a number.

## A model ladder

A trial tells you which model is cheaper on average. A ladder decides per feature: pay for a dearer model only when the work came back. It is on by default for Cmok, which starts on Sonnet as it always did and gets Opus after a Bagnik failure. Change it in `.tlk/PROJECT.md`:

```markdown
- **Model ladder:** `cmok=haiku>sonnet>opus@sonnet after=1`   # the default; `off` turns it off
```

Rungs go cheapest first, `@` names where a feature starts (default: the first rung), and `after` is how many Bagnik failures make a rung. The coordinator asks `model-ladder.sh` before each run of that worker. It counts the Bagnik `fail` returns in the handoff log that came back to the worker, so there is no counter to get out of step. The rung goes into every metrics row (`ladder:2/3`) and into `<feature>/ladder.json`.

The default does not start on Haiku: a weak first attempt plus a fix round can cost more than one good attempt, and the stronger model starts without the weaker one's reasoning. It also stands aside when you gave `cmok.md` a model other than Sonnet. `bash .tlk/autoresearch/tools/model-ladder.sh --suggest` proposes a lower start when your last five archived features all passed on the starting rung, and a higher one when all of them had to climb. You make the change. Bagnik and Zlydni are never on a ladder, and a worker named in `Model trials` is left to the trial.

## Which model is cheaper for what

Every measured row records the provider/model pairs it ran on. The same model can cost different money, and use up limits differently, on Anthropic, Bedrock, Vertex, Foundry or a gateway. `analyze-metrics.sh --report --by-model` (and the dashboard's *Models* panel) compares them three ways, fairest first:

1. **Trials.** With `Model trials` set in `.tlk/PROJECT.md` (`cmok=sonnet rate=10`), the coordinator asks `model-trial.sh` before invoking a listed worker on a feature. A weighted coin, flipped once per feature and worker and remembered in `<feature>/trials.json`, decides whether the worker runs on the trial model or its own. Because chance picked the model, not the person or the task, trial vs control is a fair comparison. Rows are tagged `model:<model>` or `trial-control`. Extra fix rounds a weaker model causes show up as extra cost. Bagnik and Zlydni are never trialled.
2. **Adjusted for feature size.** When Zlydni closes an estimate, each worker's row records its provider/model, its tokens ÷ what the estimate expected of it (*work*), and its cost per 1M expected tokens (*$ / unit*). The estimate already reflects how big the feature was, so a model handed the big features isn't made to look expensive by them.
3. **Raw.** Cost per run as it happened. A model picked for harder work looks costlier here.

A verdict (`cheaper`, `cheaper, less accurate`, `costlier`, `no clear difference`) needs 3 features or runs on each side (`TALAKA_MODEL_MIN_RUNS`). Veles reads them in that order to pick model-swap candidates.


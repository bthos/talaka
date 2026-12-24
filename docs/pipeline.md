# How the pipeline works

The agents, the skills, how the coordinator routes work between them, and the lanes for work that is not a feature.

## Overview

A coordinator-driven team of AI agents for structured development. Each agent knows its own job — and only its own job. Quality gates ensure nothing ships without passing Bagnik.

```
Idea → requirements-eliciting (spec) → ux-designing (UX) + Mokash (docs, parallel)
     → mockups-creating (mockups) → User UAT
     → architecture-planning (arch + tests) → Bagnik (test gate)
     → Cmok (build) + Mokash (docs, parallel) → Bagnik (code QA)
     → Zlydni (commit + archive)
```

**One decision-maker.** No agent invokes another. Every agent and skill does its task, appends `progress` entries to the feature's `handoff-log.md` as checkpoints land, appends one return entry, and returns to the **coordinator** — the main session you talk to. The coordinator reads that log and decides who runs next, so each `→` above is its decision, not a call one agent makes to another.

**UAT verdicts are data.** At the mockups stop the coordinator records your answer with `shared/project/tools/uat.sh`: `accept`, `reject "why"` (`--back ux|spec` when the problem is upstream), or `reject-scope "why"` when you changed what you want. Each verdict is a handoff entry the coordinator routes on, a row in the feature's `uat.jsonl`, and a copy of the spec as it stood. From the second round on you are told which files changed since the last one. Quality rejections later become requirements in Veles' eval set, so the skills above UAT learn from them; scope changes never do.

**Every Yaga bug leaves a test behind.** Yaga's findings end with a `Repro:`: the smallest steps that trigger the bug. The coordinator then sends it to architecture-planning for one red-first regression test before Cmok fixes anything, and Bagnik's code QA checks that the test exists, ran red, and now passes. A bug no automated test can reach is marked `not testable` with the reason.

**You hear when it stops.** With `TALAKA_NOTIFY=desktop` (in `.claude/settings.local.json` → `env`) the memory Stop hook sends a notification the moment a feature, side-task or goal stops for you: which one, who stopped, why, and a link that opens it in the dashboard. Each stop is sent once. `TALAKA_NOTIFY_CMD` sends it through a command of your own instead (a one-line script can push to a phone). `shared/notify/tools/notify.sh test` checks the channel; `feature-status.sh --waiting` (`tlk status --waiting`) lists what waits. Stops the coordinator decides itself (loop breaking, the estimate gate, pace) are written to the log as `[Coordinator] STOP — why`, so the dashboard and notifications see them too.

**Process follows risk.** Small work goes to a side-task (T3); the coordinator triages each mid-feature request itself, from the files, areas, contracts and designs a first read shows, before opening anything, and only asks when the signals disagree. Ordinary features run the pipeline (T2). A feature whose mistake is hard to undo (a schema, auth, payments, deleting data, a public contract) is T1: the spec says so, and a lenses challenge of the spec and UX runs before architecture. Raising a tier is free; only you lower a T1.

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
| contradictions-resolving | Inventive problem solving (TRIZ) side-loop — finds the contradiction behind a stuck "A or B" and resolves it instead of compromising: ideal final result, resources, separation, the 40 principles, standards, ARIZ. Concept cards in `triz-<slug>.md`; the stuck worker chooses. Modes: `quick`, `full`, `predict` (evolution trends), `subvert` (anti-TRIZ failure analysis) |
| prose-auditing | Docs phrasing audit — lists stock LLM phrasing in a docs diff (canned openers, recap endings, inflated adjectives) with the smallest excerpt and a suggested fix; never rewrites or scores. Off by default (`PROJECT.md` → `Prose audit`) |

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
| Get both sides of a trade-off instead of picking one (TRIZ) | `/contradictions-resolving [quick \| full \| predict \| subvert] "<problem>"` |
| Audit new docs for stock LLM phrasing (list, no rewrite) | `/prose-auditing [base \| files]` |
| Commit | `@zlydni` |

These are **coordinator vocabulary**: you type them to start a step, and the coordinator uses them to route. Agents never invoke each other — when one names `@cmok` in its output it is recommending, not calling.

## Coordinator protocol

See `.tlk/PIPELINE.md` (Coordinator Protocol section) — referenced from `CLAUDE.md` and `AGENTS.md` via the managed include block — for the worker contract, both log entry formats (progress and return), the coordinator's routing table, loop-breaking rules, the test-scope split between Cmok and Bagnik, and the per-worker invocation checklists.

**Does the coordinator follow its own table?** `bash talaka/shared/project/tools/replay.sh <feature>` replays a feature's `handoff-log.md` against the Routing Table in your `.tlk/PIPELINE.md`, offline and with no model calls. Each return entry gets a verdict: `ok` (the next step is one the table names), `stop` (the table said STOP and the log stopped), `judgement` (the table leaves it to the coordinator: blocked, "continue where the pipeline was"), `explained` (off the table, with a `[Coordinator]` note giving the reason), `recommended` (off the table, following the worker's `Recommend:`), `deviation` (off the table and nothing says why), `no-stop` (the table said STOP and a worker ran anyway), `open` (the log ends while a step is due). `--all` prints one line per archived feature; `--tsv` is for scripts. `tlk replay` runs `--all`.

## Feature artifacts

All work lives under `.tlk/`, one `YYYY-MM-DD-slug/` folder per piece:

```
.tlk/
├── features/      ← spec, UX, tech plan, handoffs; archived by Zlydni after the commit
├── side-tasks/    ← brief, log, outcome; archived by side-task.sh close
├── goals/         ← /loop goals; archived by the coordinator at Status: done
├── debug/         ← investigations; archived by Yaga
├── audits/        ← ranked findings; archived once all are fixed or dismissed
├── maps/          ← codebase maps; archived when a newer one replaces them
├── research/      ← research briefs; archived once the feature planned from one is committed
└── archive/       ← the same seven folders, for finished work
```

`.tlk/PIPELINE.md` → *Artefact folders* has the full table: who creates each kind, and when it counts as finished.

The archive keeps one folder per kind, and the kit's tools read only this layout. Features archived before it, directly under `.tlk/archive/`, are moved into `archive/features/` by migration `001-archive-features` on the next `update.sh` (or one run of `init.sh`). A name that already exists under `features/` is left in place with a warning, never merged or overwritten.

Research that `/research-briefing` kept under `features/<date>-research-<slug>/` moves to `research/` by migration `004-research-folder`, unless a feature grew in that folder.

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

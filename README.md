# Talaka

Talaka is a team of AI agents that takes a feature from idea to commit. You talk to one session, the coordinator. It hands each step to the right specialist: spec, UX, architecture and tests, the build, a test gate, docs, the commit. Every step leaves a note in a log, so you can always see where things stand and why.

*Talaka* (талака) is the Belarusian word for neighbours getting together to do a big job as a group. The agents are named after creatures from Belarusian folklore.

It works in Claude Code and in any tool that reads `AGENTS.md`. The kit sits in your repo as a git submodule and keeps its working files in a git-ignored `.tlk/` folder. It commits nothing of its own, so teammates who don't use it never notice it.

## How it works

```
Idea → spec → UX (+ docs) → mockups → you approve
     → architecture + tests → test gate
     → build (+ docs) → code QA → commit + archive
```

Each arrow is the coordinator's decision. No agent calls another one. Each does its job, writes down what happened in the feature's `handoff-log.md`, and returns. The coordinator reads the log and picks who goes next. If a fix loop isn't converging, or a gate keeps failing for unclear reasons, it notices and asks you instead of going round in circles.

| Agent | | What it does |
|-------|---|--------------|
| **Bagnik** | Багнік | Test gate and code QA. Nothing ships without its pass. |
| **Cmok** | Цмок | Builds the feature. |
| **Mokash** | Мокаш | Writes the docs, alongside the build. |
| **Yaga** | Яга | Hunts down hard bugs: hypothesis, instrument, observe, clean up. |
| **Zlydni** | Злыдні | Commits and archives the finished feature. |
| **Veles** | Вялес | Tunes the agents' prompts against your past features (optional). |

Steps that aren't agents are skills, which you start with a slash: `/requirements-eliciting` for a spec, `/ux-designing`, `/mockups-creating`, `/architecture-planning`, `/bugs-diagnosing`. Other skills cover design systems, Storybook, visual regression, data mocks, end-to-end tests, codebase maps, research briefs, inventive problem solving (TRIZ) and more. They're all listed in [How the pipeline works](docs/pipeline.md).

## Install

You need bash 4 or newer, git, and `sha256sum` or `shasum`. jq is strongly recommended: without it there's no status line and no Claude Code settings. On macOS run `brew install bash`. On Windows use Git Bash.

**The easy way:** ask your agent to *"install https://github.com/bthos/talaka following its docs/install-for-agents.md"*. It checks your tools, asks you a few questions in one message, installs the kit and fills in the project config.

**By hand:**

```bash
git submodule add https://github.com/bthos/talaka talaka
talaka/kit.sh                       # a menu that only shows what makes sense right now
```

Pick `init` from the menu, then open `.tlk/PROJECT.md` and fill in the commands the agents will actually run:

```markdown
- Test command:           `npm test`
- Focused test command:   `npm test --`
- Build command:          `npm run build`
- Version files:          `package.json`
```

The test command is the full suite that Bagnik's gate runs. The focused command is optional: Cmok uses it to run only the tests near what it touched. When `talaka/kit.sh validate` says `Configuration OK`, you're ready.

`talaka/shared/lifecycle/tools/doctor.sh` checks your tools, and `doctor.sh --install` installs the missing ones (it asks first). Install options, flags and what gets written where: [Setup](docs/setup.md).

## Using it

Start a feature by describing it to `/requirements-eliciting`. From there the coordinator walks it through the pipeline and stops when it needs you: to answer the spec's open questions, approve mockups, or decide what to do when something is blocked.

The `tlk` command (installed with the kit) works from any folder of a project that has it:

```bash
tlk                      # the menu
tlk help                 # every action, one line each, grouped
tlk status               # where each feature stands
tlk watch                # a live view, for a second terminal
tlk dashboard            # one page: what waits for you, cost, memory, history
tlk memory "flaky login" # search what the agents have learned
tlk why auth             # how a decision came to be and what it replaced
tlk config               # every setting: its value here and where it comes from
```

`tlk config set <name> <value>` changes a setting wherever it is read (`settings.local.json`, `PROJECT.md` or `program.md`), so you don't have to remember which file holds it. Use `tlk config show <name>` to see what a setting does, and `tlk config unset <name>` to go back to the default.

Reports for a look back: `tlk replay` (did the coordinator follow its routing table?), `tlk trace <feature>` (does every acceptance criterion have a test that exists?), `tlk diet` (skills, agents and memory the project never uses), `tlk price` (models with no price yet).

A small bug or chore that comes up mid-feature gets its own side-task, so it isn't mixed into the feature's history. The coordinator opens one by itself and tells you.

The kit also keeps a memory: decisions, patterns and mistakes the agents record, which they read before the next job. Optionally, Veles can test changes to the agents' prompts against your archived features and keep only the ones that score better. See [Dashboard, memory and self-improvement](docs/self-improvement.md).

## On several machines

`.tlk/` is yours, not the project's. To have the same memory, features and config on your laptop and your desktop, sync it to a private repo:

```bash
tlk sync                 # first run: a short wizard; after that: pull, commit, push
```

Changes from two machines are merged. Nothing is overwritten. If both changed the same lines, it stops and asks. It also works in a Claude cloud environment, with a few lines in the setup script. Details: [Your work on several devices](docs/sync.md).

## Updating and removing

```bash
talaka/shared/lifecycle/tools/update.sh -n     # pull the latest kit and refresh the install
talaka/shared/lifecycle/tools/teardown.sh      # take it out again
```

An update keeps your edits to agents and skills: it merges them with the new version and reports any conflict instead of overwriting. `PROJECT.md` is never touched. Teardown removes only files that are still exactly what the kit installed. See [Setup](docs/setup.md#updating-the-kit).

## In a team

Commit `talaka` and `.gitmodules` to pin the kit version, and optionally the small `CLAUDE.md` / `AGENTS.md` blocks. Everything else is per person. A teammate who wants the kit runs `git submodule update --init` and installs it with their own choices. One who doesn't just sees an unused submodule.

## More

- [Installing with an agent](docs/install-for-agents.md): the exact steps an agent follows
- [Setup, updates and removal](docs/setup.md): layout, what `init.sh` does, overriding an agent, teardown
- [How the pipeline works](docs/pipeline.md): every agent and skill, commands, side-tasks, goal loops, kit issue reports
- [Your work on several devices](docs/sync.md): `tlk sync` and Claude cloud environments
- [Dashboard, memory and self-improvement](docs/self-improvement.md)
- [Reference](docs/reference.md): every flag, environment variable and script
- [Changelog](CHANGELOG.md)

Found something the kit does wrong? The agents report kit problems as they hit them. When a run ends, the coordinator asks whether to file them here. You can also [open an issue](https://github.com/bthos/talaka/issues) yourself.

Working on the kit itself: see [CLAUDE.md](CLAUDE.md) and [tests/README.md](tests/README.md).

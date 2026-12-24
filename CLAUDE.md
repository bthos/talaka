# talaka — contributor notes

Guidance for working on the kit itself. (Projects that install the kit get their
own CLAUDE.md block from `shared/lifecycle/tools/init.sh`; this file is not it.)

## Shell scripts must be committed executable

Missing execute bits are a recurring CI failure in this repo. This checkout is
usually on Windows, where `core.fileMode=false`: git records every **new** `.sh`
as `100644` whatever the file looks like locally. Git Bash runs it fine, so it
passes locally and on the Windows runner — then Linux and macOS fail with
`exit 126` (permission denied) deep inside some unrelated test.

- After adding any `.sh` file, before committing:
  ```bash
  git update-index --chmod=+x path/to/new.sh
  git ls-files -s -- '*.sh' | awk '$1 != "100755"'   # must print nothing
  ```
- `chmod +x` alone does nothing here — only `git update-index --chmod=+x` changes
  the recorded mode.
- `tests/lint/structure.test.sh` (`tracked_shell_scripts_are_executable`) fails
  on any tracked `.sh` not at `100755`, naming the file and the fix.

## Changing the `.tlk/` layout

A kit change that moves or renames anything under a project's `.tlk/` ships with
a migration, so installed projects follow on their next `update.sh`. Every
layout change goes through `shared/lifecycle/migrations/` — `init.sh`,
`update.sh` and `teardown.sh` run them before reading any state, so there is no
"where does it run" choice to make:

- Add `shared/lifecycle/migrations/NNN-<slug>.sh` (next free number), opening
  with `# NNN — <what changes>`. It is sourced in its own bash process with
  `set -e` and `shared/lifecycle/tools/lib.sh` loaded (`ARTEFACTS`, `info`,
  `warn`, …). Commit it executable like any `.sh`.
- It must be a no-op on a tree that never had the old layout, and must never
  overwrite: on a clash, warn and leave both copies.
- Tools then read only the new layout — no "also accept the old path" branches.
- Test it in `tests/lifecycle/migrations.test.sh`.

## New `.tlk/` folders reach the dashboard

The dashboard sees only what two hand-kept lists name: the roots in
`dashboard/tools/snapshot.sh` and the `KIND` table in `dashboard/viewer.html`.
A tool that starts writing a new `.tlk/<dir>/` either gets added to both (and
rendered somewhere), or goes on `NOT_SHOWN` in `tests/dashboard/coverage.test.sh`
with a reason. That test fails until one of the two is done.

## Adding a setting

Put a new setting where its reader looks. Don't invent a new place for it:

- Read by **agents** → a `- **Label:** \`value\`` line in
  `templates/PROJECT.md.template` (under *Project-Specific Configuration*).
  A kit script that needs it too reads it with `pm_value`
  (`shared/project/tools/project-md.sh`), never with its own grep.
- Read by **scripts or hooks** → a `TALAKA_*` variable, set in
  `.claude/settings.local.json` → `env` (Claude Code passes it to every tool
  call). A script that also runs from a terminal calls
  `kit_env_from_settings` (`shared/lifecycle/tools/artefacts-dir.sh`), so
  the terminal gets the same value. Only install-time variables stay
  export-only.
- **Structured data** (a table) → its own file under `.tlk/`, with its own
  command (like `prices.json` and `tlk price`).

Every setting also gets a row in `shared/config/parameters.tsv`.
`tests/lint/parameters.test.sh` fails without one. `tlk config` and the
dashboard read that row, so the unit column has to be exact: for a mode, list
its values as `a|b|c`, which is what `tlk config set` checks against.

## Sharing code between scripts

- Scripts that run from the kit (`shared/`, `memory/`, `autoresearch/`,
  `statusline/`) source a shared file: `lib.sh`, `artefacts-dir.sh` (paths and
  saved env), `project-md.sh` (`PROJECT.md` values), `kit-blobs.sh` (is an
  installed copy untouched).
- `skills/` and `templates/autoresearch/tools/` are copied into projects, so
  their scripts stand alone. A copied helper is kept identical by a lint test.
- Helpers called on every start answer in `REPLY`, not on stdout: a `$(…)` is a
  fork, and forks are slow on Git Bash (#8).

## Tests

- `bash tests/run.sh` runs everything; `bash tests/run.sh <pattern>` filters.
  Files run in parallel; `-j 1` runs them one at a time. Requires bash ≥ 4. See `tests/README.md`.
- CI runs ubuntu, macOS (Homebrew bash, BSD userland), Windows (Git Bash) and a
  debian-slim image with no python and no jq. Local green on Windows is not
  enough — keep these in mind:
  - **Optional tools** (jq, python3): a test whose tool needs one must
    `skip_test` when it is absent, not `fail`.
  - **BSD vs GNU:** macOS awk rejects multi-line `-v` values, and `gsub`
    rewrites `&` in the replacement everywhere — prefer bash parameter expansion
    for text substitution. BSD sed has no bare `-i` and no `\s`, BSD grep no
    `-P`, BSD date no `-d`; a lint test catches the first three.
  - **Paths:** macOS `TMPDIR` ends in `/`. Compare paths only in the normalised
    form `pwd` prints (no `//`, no trailing `/`).
- Reproduce the macOS path shape locally with `TMPDIR=/tmp/ bash tests/run.sh`.

# Installing Talaka with an agent

Step-by-step install for an AI agent (Claude Code or any tool with a shell). A person can follow it too; the short version is in the [README](../README.md#install).

## Steps

These steps are written to be followed by an agent (Claude Code or any tool with a shell). Every command runs without a TTY. Do not start the interactive `talaka/kit.sh` menu: it needs a terminal.

0. **Check what is already there, then get the kit and check tools.**
   - **Kit installed already:** either `.tlk/.talaka.cfg` exists, or `"ARTEFACTS_DIR"` appears in `.claude/settings.local.json` → `env` and that directory holds `.talaka.cfg`. This is an update: run `talaka/shared/lifecycle/tools/update.sh --non-interactive`, do every item of the `[AGENT ACTION REQUIRED]` prompt it ends with (if any — e.g. a `PROJECT.md` template change to bring in), then go to step 4. Don't ask about the location: it is remembered. To change components, use the flags from step 1 with `update.sh`.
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
   | Metrics & estimates | on | jq | Measures what each worker costs, estimates a new feature from similar past ones, writes a receipt per feature (`.tlk/autoresearch/tools/`). Needs no model calls. | `--no-metrics` to skip |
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
     [--no-metrics] [--no-statusline] [--no-output-style] [--no-env]
   ```
   - **Exit codes:** `doctor.sh --install` exits 0 when everything asked for is now present. It exits 4 when it couldn't install something, and then prints the exact command for the user to run. Pass that on rather than improvising: don't `sudo` with a password, don't pipe install scripts into a shell, don't download from elsewhere. If it says a new directory isn't on `PATH`, tell the user the line to add to their shell profile. If winget installed the tool, the user needs a new terminal before it is found. You can still go ahead without jq: the install works, just without the parts listed above. Don't use `--artefacts-dir` then.
   - **`init.sh` flags:** leave out every flag whose answer is the default. It must end with `✓ Done.`. Its **Optional components** list shows what is now on and off, so check it against what the user asked for. It ends with an **`[AGENT ACTION REQUIRED]`** prompt between two `8<` lines: do every numbered item in it with your own tools.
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

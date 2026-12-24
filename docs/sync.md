# Your work on several devices

`.tlk/` synced between your own machines, and the kit in a Claude cloud environment.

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

**Your settings for every project travel too.** `~/.config/talaka/` holds what is yours in every project — your token prices, `prices.json` (`tlk price set …`), and the lessons you carry between projects, `lessons.md` (`tlk lessons`). In personal mode it is synced on branch **`me`** of the same repo, by the same `tlk sync`, hooks and `init.sh`: a new device gets your prices the moment its first project connects. Project branches are named `owner/repo`, so `me` never clashes with one. The branch is created only once there is something to put on it. It follows the first repo it was connected to: a project synced to another repo leaves it alone, and `tlk sync status` says so. In project mode it stays on each device. A conflict on `me` never stops a project's sync; `tlk sync status` names it, and `tlk sync --me resolve --ours | --theirs | --manual` settles it (`tlk sync --me status | run | continue` work the same way). `TALAKA_SYNC_USER_LAYER=off` keeps it out of sync.

**Nothing is overwritten.** Changes from two devices are merged by git. When both changed the same lines, the sync stops, keeps both, and says so — in the terminal, in the statusline (`sync:conflict`), and to Claude at the next session start:

```bash
tlk sync resolve --ours      # keep this device's version of the overlapping lines
tlk sync resolve --theirs    # take the remote's
tlk sync resolve --manual    # conflict markers; fix them, then: tlk sync continue
```

The same goes for connecting a device that already has its own `.tlk/` to a branch that already has content: both are merged. Before every push, files that changed are checked for strings shaped like credentials (GitHub / AWS / Slack / OpenAI-style tokens, private keys); a match holds the push back (`sync:held`) until you remove it or push with `--allow-secrets`. Network calls never wait for a password and time out instead; an unreachable remote leaves the changes committed locally for the next sync (`sync:offline`).

`tlk sync status` shows the remote, branch, unpushed and incoming commits, the last push and whether the hooks are on. `tlk sync disable` stops syncing and keeps your files and history; `--purge` also drops `.tlk/.git` and puts back the plain `*` `.gitignore`. The remote is never touched.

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
- **A failing setup script stops the session from starting**, hence the skips for checkouts without the kit. Other `init.sh` flags work as usual — see [Flags reference](reference.md#flags-reference).
- **`PROJECT.md`** still needs its test and build commands; `init.sh` prints an `[AGENT ACTION REQUIRED]` block for that.

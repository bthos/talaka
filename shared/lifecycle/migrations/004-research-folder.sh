# shellcheck shell=bash
# 004 — research-only folders move: features/<date>-research-<slug>/ → research/.
#
# /research-briefing used to open a feature folder for research nobody builds
# in. Such a folder has no spec, so status tools asked for one, the statusline
# counted it as a feature in flight, and nothing ever archived it (#128).
#
# Only a folder that holds research and nothing else is moved: named
# <date>-research-…, with a research-brief.md, and no file besides the ones the
# research step writes. Anything more (a spec, a plan, a deferred decision)
# means a feature grew there, so it stays. The folder keeps its name, so what
# refers to it by name still finds it. A name taken in research/ is left in
# place with a warning.
#
# Run by kit_run_migrations (lib.sh) in its own bash process with `set -e`.

moved=0
for d in "$ARTEFACTS"/features/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-research-*/; do
  [ -f "$d/research-brief.md" ] || continue
  d="${d%/}"; name="${d##*/}"
  other=$(find "$d" -mindepth 1 ! -name research-brief.md ! -name handoff-log.md ! -name metrics.jsonl ! -name estimate.json)
  [ -z "$other" ] || continue
  # Someone else already worked here (planning, a build): leave it a feature.
  if [ -f "$d/handoff-log.md" ] \
     && awk '/^## [0-9].*→/ && !/research/ { found = 1 } END { exit !found }' "$d/handoff-log.md"; then
    continue
  fi
  if [ -e "$ARTEFACTS/research/$name" ]; then
    warn "$ARTEFACTS_NAME/features/$name not moved: research/$name already exists — merge them by hand"
    continue
  fi
  bash "$SCRIPT_DIR/shared/project/tools/archive-move.sh" "$d" "$ARTEFACTS/research/$name"
  moved=$((moved + 1))
done
[ "$moved" -eq 0 ] || info "moved $moved research folder(s) → $ARTEFACTS_NAME/research/"

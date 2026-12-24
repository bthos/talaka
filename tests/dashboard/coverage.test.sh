#!/usr/bin/env bash
# The dashboard shows what the kit writes — and keeps showing it as the kit grows.
#
# Two hand-kept lists decide what the dashboard can see: the folders
# dashboard/tools/snapshot.sh collects, and the work kinds viewer.html parses
# into items (its KIND table). Side-tasks shipped without either: live ones never
# reached the page, and archived ones were filed as archived features. These
# tests fail when the kit starts writing a `.tlk/<dir>/` the dashboard does not
# collect, or when the two lists disagree, so the decision ("show it", or "not
# shown, because…") is made when the folder is added rather than discovered later.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

VIEWER="$KIT_ROOT/dashboard/viewer.html"
SNAP="$KIT_ROOT/dashboard/tools/snapshot.sh"

# Folders under .tlk/ the dashboard deliberately does not collect, and why.
# Adding a name here is a decision; write the reason next to it.
NOT_SHOWN=(
  .git        # the artefacts repo itself
  scratch     # throwaway working files, never a record
  dashboard   # the dashboard's own output
  .sync       # sync machinery state
  .base       # merge bases: the kit's own text as last installed, nothing of yours
)

# The folders snapshot.sh collects (its `for d in …` roots line).
_snapshot_roots() {
  sed -n 's/^for d in \(.*\); do$/\1/p' "$SNAP" | head -n1 | tr ' ' '\n' | sed '/^$/d'
}

# Top-level .tlk/ folders the kit's tools, skills and agents write into, as
# `$ARTEFACTS/<dir>/`, `.tlk/<dir>/` and the like.
_kit_dirs() {
  grep -rhoE '(\$\{?(ARTEFACTS|AKT|ART|ARTEFACTS_DIR)\}?|\.tlk|\{artefacts\}|<artefacts>)/[A-Za-z_.-]+/' \
    --include='*.sh' --include='*.md' \
    "$KIT_ROOT/shared" "$KIT_ROOT/skills" "$KIT_ROOT/agents" "$KIT_ROOT/templates" \
    "$KIT_ROOT/autoresearch" "$KIT_ROOT/statusline" "$KIT_ROOT/kit.sh" 2>/dev/null \
    | sed -E 's:.*/([^/]+)/$:\1:' | sort -u
}

# Kinds the viewer parses into work items: the keys of its KIND table.
_viewer_kinds() {
  grep -m1 'const KIND={' "$VIEWER" | sed 's/.*const KIND={\([^}]*\)}.*/\1/' \
    | tr ',' '\n' | sed -E 's/^"?([A-Za-z-]+)"?:.*/\1/'
}

test_every_kit_folder_is_collected_or_listed_as_not_shown() {
  local roots; roots=$(_snapshot_roots)
  [ -n "$roots" ] || { fail "could not read the roots line from snapshot.sh — update this test with it"; return; }
  local d missing=""
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    printf '%s\n' "${NOT_SHOWN[@]}" | grep -qxF -- "$d" && continue
    # A root may be a subfolder (autoresearch/runs): its parent counts as seen.
    printf '%s\n' $roots | grep -qE "^${d//./\\.}(/|$)" && continue
    missing="$missing $d"
  done < <(_kit_dirs)
  assert_eq "" "$missing" "the kit writes .tlk/<dir>/ the dashboard never collects —
  add each to the roots in dashboard/tools/snapshot.sh (and parse it in viewer.html),
  or to NOT_SHOWN in this test with the reason"
}

test_every_viewer_kind_is_collected() {
  local roots k missing=""; roots=$(_snapshot_roots)
  while IFS= read -r k; do
    [ -n "$k" ] || continue
    printf '%s\n' $roots | grep -qxF -- "$k" || missing="$missing $k"
  done < <(_viewer_kinds)
  assert_eq "" "$missing" "viewer.html parses these kinds but snapshot.sh never collects them"
}

test_every_collected_work_folder_is_parsed() {
  # A collected folder of <slug>/ items with no KIND entry shows only in Files.
  local kinds r missing=""; kinds=$(_viewer_kinds)
  while IFS= read -r r; do
    case "$r" in archive|memory|proposed-patches|.conflicts|autoresearch/*) continue ;; esac
    printf '%s\n' $kinds | grep -qxF -- "$r" || missing="$missing $r"
  done < <(_snapshot_roots)
  assert_eq "" "$missing" "snapshot.sh collects these but viewer.html's KIND table has no entry"
}

test_archived_kinds_are_known_to_the_viewer() {
  # archive/<kind>/<slug>/: an unknown kind used to fall back to "archived
  # feature", which put closed side-tasks on the board's Archived column.
  local kinds k missing=""; kinds=$(_viewer_kinds)
  while IFS= read -r k; do
    [ "$k" = features ] && continue
    printf '%s\n' $kinds | grep -qxF -- "$k" || missing="$missing $k"
  done < <(grep -rhoE '(ARCHIVE|archive)/[a-z-]+/' --include='*.sh' "$KIT_ROOT/shared" "$KIT_ROOT/skills" 2>/dev/null \
             | sed -E 's:.*/([a-z-]+)/$:\1:' | grep -vE '^(tools|templates)$' | sort -u)
  assert_eq "" "$missing" "the kit archives these kinds but viewer.html does not parse them"
}

run_tests "$@"

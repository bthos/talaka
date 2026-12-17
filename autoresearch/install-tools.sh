#!/usr/bin/env bash
# install-tools.sh — install, refresh or remove the metrics toolchain in
# .tlk/autoresearch/tools/: measured cost per worker, estimates from past
# features, receipts, model trials, prices.
#
# Usage (from the project root):
#   talaka/autoresearch/install-tools.sh            # install / refresh (and turn metrics on)
#   talaka/autoresearch/install-tools.sh --remove   # turn metrics off
#   talaka/autoresearch/install-tools.sh --status   # exit 0 when installed
#
# On by default (#123): init.sh runs it on every install and update when jq is
# present, whether or not AutoResearch (Veles) is set up — agent prompts call
# record-metrics.sh and estimate.sh on every feature, and without the tools
# nothing is measured. AutoResearch's run.sh --init calls it too.
#
# --remove records METRICS=off in .tlk/.talaka.cfg, so the next update leaves the
# tools out, and deletes every copy the kit shipped unchanged. A copy the project
# edited is kept, and said so. Refused while AutoResearch is set up (it needs
# them). A plain run clears METRICS=off again (init.sh --with-metrics, or
# kit.sh components).
#
#   record-metrics.sh   writes a row per run
#   collect-usage.sh    measures that row's tokens from the session transcript
#   analyze-metrics.sh  reads the rows back so Veles can act on them
#   pricing.json        turns measured tokens into a measured cost — the kit's
#                       table: Anthropic's list prices (your own rates go in
#                       ../prices.json, which the kit never writes)
#   price.jq            the one price lookup over both tables
#   price.sh            edits prices.json; `missing` lists unpriced models
#   fetch-pricing.sh    refreshes pricing.json from the published price list
#   estimate.sh         estimates a feature from the measured cost of similar past ones
#   model-trial.sh      opt-in model trials: a coin picks the model per feature and worker
#
# A copy the project has edited is never overwritten. A copy nobody touched
# is refreshed: "never overwrite" used to mean a project installed before a
# tool gained a flag (record-metrics.sh --mark-start, issue #34) kept the old
# copy forever, while the agent prompts — which ARE refreshed — called the new
# flag and every metrics row silently came out null.
#
# "Untouched" means the copy's content (CRs stripped, as git would store it)
# is a blob this kit shipped: either the one recorded in .kit-blobs when it
# was installed, or any earlier version of the template in the kit's history.
#
# Environment:
#   ARTEFACTS_DIR  Path to the project artefacts folder (default: .tlk)

set -euo pipefail

PKG_DIR="$(cd "$(dirname "$0")" && pwd)"
KIT_ROOT="$(cd "$PKG_DIR/.." && pwd)"
TEMPLATES_DIR="$KIT_ROOT/templates/autoresearch"
PROJECT_ROOT="$(pwd)"
ARTEFACTS="${ARTEFACTS_DIR:-$PROJECT_ROOT/.tlk}"
case "$ARTEFACTS" in
  /*|?:*) ;;
  *) ARTEFACTS="$PROJECT_ROOT/$ARTEFACTS" ;;
esac
TOOLS_DIR="$ARTEFACTS/autoresearch/tools"
PROGRAM="$ARTEFACTS/autoresearch/program.md"
CFG="$ARTEFACTS/.${KIT_SLUG:-talaka}.cfg"
TOOLS="record-metrics.sh collect-usage.sh analyze-metrics.sh fetch-pricing.sh estimate.sh model-trial.sh price.sh price.jq pricing.json"

mode=install
case "${1:-}" in
  "")        ;;
  --remove)  mode=remove ;;
  --status)  mode=status ;;
  -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) echo "install-tools: unknown argument: $1" >&2; exit 2 ;;
esac

# METRICS=off in the kit's cfg: the one switch init.sh reads on every update.
_cfg_metrics() {  # _cfg_metrics off | on (on = drop the key)
  local tmp
  mkdir -p "$ARTEFACTS"
  touch "$CFG"
  tmp="$CFG.tmp.$$"
  awk -F= '$1 != "METRICS"' "$CFG" > "$tmp"
  [ "$1" = on ] || printf 'METRICS=off\n' >> "$tmp"
  mv "$tmp" "$CFG"
}

_blob_of() { tr -d '\r' < "$1" | git hash-object --stdin 2>/dev/null || true; }
_BLOBS_FILE="$TOOLS_DIR/.kit-blobs"
_shipped_blob() {  # _shipped_blob <tool> <blob> — did the kit ever ship it?
  local t="$1" b="$2"
  [ -n "$b" ] || return 1
  [ -f "$_BLOBS_FILE" ] && grep -qx "$b $t" "$_BLOBS_FILE" && return 0
  grep -qx -- "$b" < <(git -C "$KIT_ROOT" log --format= --raw --no-abbrev \
      -- "templates/autoresearch/tools/$t" 2>/dev/null | awk '{print $3; print $4}')
}
_record_blob() {   # _record_blob <tool> <blob>
  local t="$1" b="$2" tmp
  [ -n "$b" ] || return 0
  tmp="$_BLOBS_FILE.tmp.$$"
  { [ -f "$_BLOBS_FILE" ] && grep -v " $t\$" "$_BLOBS_FILE" || true; echo "$b $t"; } > "$tmp"
  mv "$tmp" "$_BLOBS_FILE"
}

if [ "$mode" = status ]; then
  [ -f "$TOOLS_DIR/record-metrics.sh" ] && [ -f "$TOOLS_DIR/estimate.sh" ]
  exit
fi

if [ "$mode" = remove ]; then
  if [ -f "$PROGRAM" ]; then
    echo "install-tools: AutoResearch is set up ($PROGRAM) and needs these tools — not removing them." >&2
    exit 1
  fi
  _cfg_metrics off
  kept=0
  for _t in $TOOLS; do
    _dest="$TOOLS_DIR/$_t"
    [ -f "$_dest" ] || continue
    if _shipped_blob "$_t" "$(_blob_of "$_dest")"; then
      rm -f "$_dest"
    else
      echo "  Kept (locally modified): $_dest" >&2
      kept=1
    fi
  done
  [ "$kept" = 1 ] || rm -f "$_BLOBS_FILE"
  rmdir "$TOOLS_DIR" 2>/dev/null || true
  rmdir "$ARTEFACTS/autoresearch" 2>/dev/null || true
  echo "Metrics off: no measured cost, estimates or receipts. Turn back on: talaka/autoresearch/install-tools.sh"
  [ "$kept" = 0 ] || echo "  Edited copies are still there; agents keep calling them until you delete them." >&2
  exit 0
fi

_cfg_metrics on
mkdir -p "$TOOLS_DIR"

# pricing.json is the kit's own table (#118): a hand-edited copy is not kept
# forever, or the kit's new models never reach the project. Migration 002 has
# already moved hand-made rates into prices.json; the old copy is kept as
# pricing.json.bak. A copy fetch-pricing.sh wrote after this seed was cut is
# newer than the seed and is kept.
_json_date() { sed -n 's/^ *"'"$1"'": *"\([0-9-]\{10\}\).*/\1/p' "$2" | head -n 1; }
for _t in $TOOLS; do
  _src="$TEMPLATES_DIR/tools/$_t"
  _dest="$TOOLS_DIR/$_t"
  _new_blob=$(_blob_of "$_src")
  if [ ! -f "$_dest" ]; then
    cp "$_src" "$_dest"
    case "$_t" in *.sh) chmod +x "$_dest" ;; esac
    _record_blob "$_t" "$_new_blob"
    echo "  Installed: $_dest"
    continue
  fi
  _cur_blob=$(_blob_of "$_dest")
  if [ -n "$_cur_blob" ] && [ "$_cur_blob" = "$_new_blob" ]; then
    _record_blob "$_t" "$_new_blob"
    echo "  Up to date: $_dest"
  elif _shipped_blob "$_t" "$_cur_blob"; then
    cp "$_src" "$_dest"
    case "$_t" in *.sh) chmod +x "$_dest" ;; esac
    _record_blob "$_t" "$_new_blob"
    echo "  Updated (unmodified copy of an older kit version): $_dest"
  elif [ "$_t" = pricing.json ]; then
    _fetched=$(_json_date _fetched "$_dest"); _seeded=$(_json_date _seeded "$_src")
    if [ -n "$_fetched" ] && { [ -z "$_seeded" ] || [[ ! "$_fetched" < "$_seeded" ]]; }; then
      echo "  Kept existing (fetched $_fetched, newer than the kit's seed): $_dest"
    elif [ -e "$_dest.bak" ]; then
      echo "  Kept existing (locally modified; $_dest.bak already exists): $_dest" >&2
      echo "           Put your own rates in $ARTEFACTS/autoresearch/prices.json (price.sh set …)," >&2
      echo "           then delete $_dest and re-run, so the kit's new models reach this project." >&2
    else
      mv "$_dest" "$_dest.bak"
      cp "$_src" "$_dest"
      _record_blob "$_t" "$_new_blob"
      echo "  Refreshed (the kit's table; your edited copy is $_dest.bak): $_dest"
      echo "           Your own rates belong in $ARTEFACTS/autoresearch/prices.json — see price.sh."
    fi
  else
    echo "  Kept existing (locally modified): $_dest"
  fi
done

# Agent prompts mark their start with `record-metrics.sh --mark-start` (a file,
# not a shell variable — issues #9, #10). A copy from before that rejects the
# flag, and every row silently loses its measured tokens.
if [ -f "$TOOLS_DIR/record-metrics.sh" ] \
   && ! grep -q -- '--mark-start' "$TOOLS_DIR/record-metrics.sh"; then
  echo "  WARNING: $TOOLS_DIR/record-metrics.sh predates --mark-start, which agent prompts now call." >&2
  echo "           Rows will record tokens as null until it is refreshed. Merge your edits into" >&2
  echo "           $TEMPLATES_DIR/tools/record-metrics.sh, or delete the copy and re-run." >&2
fi

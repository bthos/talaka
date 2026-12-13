# shellcheck shell=bash
# 003 — the installed price tools are renamed: prices.sh → price.sh, prices.jq → price.jq.
#
# The command became `tlk price`, and its scripts follow. A project with
# AutoResearch has copies of both in autoresearch/tools/; the next
# `autoresearch/run.sh --init` (init.sh and update.sh run it) installs the new
# names, and this removes the old ones so two copies of one tool do not linger.
#
# A copy is removed only when it is untouched: its content is a blob the kit
# shipped (recorded in tools/.kit-blobs at install, or any version in the kit's
# history). An edited copy is kept, with a warning: your edits are yours to
# carry over. A no-op on a project that never had the old names. The data files
# (prices.json, pricing.json) keep their names.
#
# Run by kit_run_migrations (lib.sh) in its own bash process with `set -e`.

tools="$ARTEFACTS/autoresearch/tools"
[ -d "$tools" ] || exit 0

_blob() { tr -d '\r' < "$1" | git hash-object --stdin 2>/dev/null || true; }
# _shipped NAME FILE — was FILE's content ever the kit's NAME?
_shipped() {
  local b; b=$(_blob "$2")
  [ -n "$b" ] || return 1
  [ -f "$tools/.kit-blobs" ] && grep -qx "$b $1" "$tools/.kit-blobs" && return 0
  grep -qx -- "$b" < <(git -C "$SCRIPT_DIR" log --format= --raw --no-abbrev \
      -- "templates/autoresearch/tools/$1" 2>/dev/null | awk '{print $3; print $4}')
}

for old in prices.sh prices.jq; do
  f="$tools/$old"
  [ -f "$f" ] || continue
  new="price.${old##*.}"
  if _shipped "$old" "$f"; then
    rm -f "$f"
    if [ -f "$tools/.kit-blobs" ]; then
      grep -v " $old\$" "$tools/.kit-blobs" > "$tools/.kit-blobs.tmp.$$" || true
      mv "$tools/.kit-blobs.tmp.$$" "$tools/.kit-blobs"
    fi
    info "removed $ARTEFACTS_NAME/autoresearch/tools/$old — the kit's copy is now $new"
  else
    warn "$ARTEFACTS_NAME/autoresearch/tools/$old has your edits and is kept. The kit's tool is now $new: carry your edits over, then delete $old."
  fi
done

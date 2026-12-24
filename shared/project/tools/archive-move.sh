#!/usr/bin/env bash
# Move a finished work folder (feature, side-task) into the archive.
#
#   archive-move.sh SRC DEST      DEST is the folder's new path, not its parent
#
# A plain mv is not enough on Windows (#136): renaming a folder fails with
# "Access denied" while an editor, a watcher or the virus scanner holds
# anything in it open. So: try the rename three times, a second apart; then
# copy, compare the copy with the original, and only then delete the original.
#
# Never overwrites, and never leaves half an archive: when it fails, SRC is
# complete and DEST does not exist, so the same command can simply be run again.
#
# Exit codes: 0 archived · 1 failed, nothing changed · 2 usage
set -euo pipefail

[ $# -eq 2 ] || { sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
src="${1%/}" dest="${2%/}"
[ -d "$src" ] || { echo "archive-move: no such folder: $src" >&2; exit 2; }
[ ! -e "$dest" ] || { echo "archive-move: $dest already exists — not overwriting it" >&2; exit 2; }
case "$dest" in */*) mkdir -p "${dest%/*}" ;; esac

err=""
for try in 1 2 3; do
  if err=$(mv "$src" "$dest" 2>&1); then exit 0; fi
  # A folder that is there now is mv's own partial copy (it copies across file
  # systems); another mv would move SRC inside it.
  [ ! -e "$dest" ] || break
  [ "$try" = 3 ] || sleep 1
done

# A partial copy may also mean mv had started deleting SRC: touch neither.
if [ -e "$dest" ]; then
  echo "archive-move: mv stopped halfway: $err" >&2
  echo "archive-move: compare $src with $dest by hand; neither was deleted." >&2
  exit 1
fi

if ! err=$( { cp -Rp "$src" "$dest" && diff -r "$src" "$dest"; } 2>&1 ); then
  rm -rf "$dest"
  echo "archive-move: could not move or copy $src: ${err%%$'\n'*}" >&2
  echo "archive-move: nothing was changed. Close whatever holds the folder open and run it again." >&2
  exit 1
fi
rm -rf "$src" 2>/dev/null || true
[ ! -e "$src" ] || echo "archive-move: archived, but some of $src is still held open — delete what is left of it." >&2

#!/usr/bin/env bash
# kit-blobs.sh — is an installed copy untouched? Sourced, not run.
#
# "Untouched" means the copy's content (CRs stripped, as git would store it) is
# a blob the kit shipped: one recorded in .kit-blobs at install, or any version
# of that template in the kit's history.
#
#   kit_blob_of FILE                      print its blob id (empty without git)
#   kit_blob_shipped KIT BLOBS NAME BLOB  → 0 when templates/autoresearch/tools/NAME
#                                         ever had BLOB. BLOBS is the project's
#                                         tools/.kit-blobs
# shellcheck shell=bash

kit_blob_of() { tr -d '\r' < "$1" | git hash-object --stdin 2>/dev/null || true; }

kit_blob_shipped() {
  local kit="$1" blobs="$2" name="$3" b="$4"
  [ -n "$b" ] || return 1
  [ -f "$blobs" ] && grep -qx "$b $name" "$blobs" && return 0
  grep -qx -- "$b" < <(git -C "$kit" log --format= --raw --no-abbrev \
      -- "templates/autoresearch/tools/$name" 2>/dev/null | awk '{print $3; print $4}')
}

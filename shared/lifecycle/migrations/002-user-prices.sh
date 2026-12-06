# shellcheck shell=bash
# 002 — your own rates move out of the kit's price table into prices.json.
#
# autoresearch/tools/pricing.json used to have three writers: the kit, fetch-
# pricing.sh and the user. Once a user edited it, update.sh kept it forever and
# the kit's new models never reached the project. And a stray
# autoresearch/pricing.json replaced the whole table without saying so. Now the
# kit's table is the kit's, and the user's rates live in autoresearch/prices.json,
# which wins over it (issue #118).
#
# This moves what the user added to either file into prices.json:
#   - every `providers` entry (the kit ships none)
#   - every model the kit's seed does not list
#   - a changed price for a model the seed does list, unless fetch-pricing.sh
#     wrote the file (a fetched price is the kit's, not the user's)
#   - a changed `default_model`
# The stray autoresearch/pricing.json, no longer read, becomes pricing.json.bak.
# The installed tools/pricing.json is left for update.sh, which refreshes it and
# keeps the edited copy as pricing.json.bak.
#
# A no-op on a project that never edited either file. Never overwrites: with a
# prices.json already there, it warns and leaves every file as it is.
#
# Run by kit_run_migrations (lib.sh) in its own bash process with `set -e`.

ar="$ARTEFACTS/autoresearch"
user="$ar/prices.json"
stray="$ar/pricing.json"
inst="$ar/tools/pricing.json"
seed="$SCRIPT_DIR/templates/autoresearch/tools/pricing.json"

# The installed copy is untouched when its content is a blob the kit shipped:
# the one recorded at install, or any version of the seed in the kit's history.
_blob() { tr -d '\r' < "$1" | git hash-object --stdin 2>/dev/null || true; }
_shipped() {
  local b; b=$(_blob "$1")
  [ -n "$b" ] || return 1
  [ -f "$ar/tools/.kit-blobs" ] && grep -qx "$b pricing.json" "$ar/tools/.kit-blobs" && return 0
  [ -f "$seed" ] && [ "$b" = "$(_blob "$seed")" ] && return 0
  grep -qx -- "$b" < <(git -C "$(dirname "$seed")" log --format= --raw --no-abbrev -- pricing.json 2>/dev/null \
    | awk '{print $3; print $4}')
}

sources=()
[ -f "$inst" ] && ! _shipped "$inst" && sources+=( "$inst" )
[ -f "$stray" ] && sources+=( "$stray" )
[ ${#sources[@]} -gt 0 ] || exit 0

if ! command -v jq >/dev/null 2>&1; then
  warn "$ARTEFACTS_NAME/autoresearch: an edited price table, and no jq to move your rates into prices.json — left as is"
  exit 0
fi
if [ ! -f "$seed" ]; then
  warn "$ARTEFACTS_NAME/autoresearch: the kit's seed price table is missing — your edited price table was not moved"
  exit 0
fi
if [ -e "$user" ]; then
  warn "$ARTEFACTS_NAME/autoresearch/prices.json already exists — move your rates from ${sources[*]##*/} into it by hand"
  exit 0
fi

# What each source adds to the seed. A source that is not JSON is left alone.
moved='{}'
for src in "${sources[@]}"; do
  if ! jq empty "$src" >/dev/null 2>&1; then
    warn "$src is not valid JSON — not moved"
    continue
  fi
  moved=$(jq -c --argjson acc "$moved" --slurpfile seed_arr "$seed" '
    $seed_arr[0] as $seed
    | (._fetched != null) as $fetched
    | {
        providers: (.providers // {}),
        models: ((.models // {}) | with_entries(select(
                   ($seed.models[.key] == null) or (($fetched | not) and $seed.models[.key] != .value)))),
        default_model: (if (.default_model // null) != null and .default_model != $seed.default_model
                        then .default_model else null end)
      } as $mine
    | $acc
    | .providers = ((.providers // {}) * $mine.providers)
    | .models = ((.models // {}) + $mine.models)
    | if $mine.default_model != null then .default_model = $mine.default_model else . end
  ' "$src")
done

n=$(jq '(.providers // {} | length) + (.models // {} | length) + (if .default_model then 1 else 0 end)' <<<"$moved")
if [ "$n" -gt 0 ]; then
  rel=""
  for src in "${sources[@]}"; do rel+="${rel:+, }${src#"$ARTEFACTS"/}"; done
  jq --arg from "$rel" '
    {_what: "Your own token prices, USD per million tokens. The kit never writes this file; tools/prices.sh does when you run it. Wins over tools/pricing.json.",
     _moved_from: ("migration 002 — what you had added to " + $from)}
    + (if (.providers | length) > 0 then {providers} else {} end)
    + (if (.models | length) > 0 then {models} else {} end)
    + (if .default_model then {default_model} else {} end)' <<<"$moved" > "$user.tmp"
  mv "$user.tmp" "$user"
  info "moved $n price entr$( [ "$n" -eq 1 ] && echo y || echo ies) into $ARTEFACTS_NAME/autoresearch/prices.json"
fi

if [ -f "$stray" ]; then
  if [ -e "$stray.bak" ]; then
    warn "$ARTEFACTS_NAME/autoresearch/pricing.json is no longer read, and pricing.json.bak exists — delete one by hand"
  else
    mv "$stray" "$stray.bak"
    info "$ARTEFACTS_NAME/autoresearch/pricing.json is no longer read — kept as pricing.json.bak"
  fi
fi

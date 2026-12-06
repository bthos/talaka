#!/usr/bin/env bash
# prices.sh — your own price tables (#118, #121).
#
# Three tables price a turn, the first that names the model wins:
#   <artefacts>/autoresearch/prices.json
#                       this project's: rates that hold only here (a negotiated
#                       rate, a gateway alias). Write with --project.
#   ~/.config/talaka/prices.json
#                       yours, for every project: any model the kit does not
#                       price (GPT, Gemini, a local model under omp), provider
#                       globs (`elitea-*`), aliases. The default target.
#                       $TALAKA_USER_DIR, else $XDG_CONFIG_HOME/talaka, moves it.
#   tools/pricing.json  the kit's: Anthropic's list prices. update.sh and
#                       fetch-pricing.sh refresh it; do not edit it by hand.
# The kit never writes either of yours; only this script does, when you run it.
#
# Lookup per (provider, model), first hit wins (prices.jq):
#   project (provider, then model) → yours (provider, then model) → kit provider
#   → kit model → the harness's own cost figure (when > 0) → the default rate,
#   with a warning. Every cost row's `price_source` names which one priced it:
#   user (this project's), global (yours), provider, first-party, harness, default.
#
# Usage:
#   prices.sh set <model> --input N --output N [--cache-read N]
#                 [--cache-write-5m N] [--cache-write-1h N] [--provider P] [--project]
#       USD per million tokens. A cache kind you leave out is derived from the
#       input price by the published multipliers. --provider takes a name or a
#       glob (`elitea-*`) and prices the model only when that provider serves it.
#   prices.sh alias <id> <model> [--project]
#       Price the raw model id <id> (a gateway's name for a model, say
#       `my-gw/sonnet`) as <model>.
#   prices.sh unset <model> [--provider P] [--project]  |  prices.sh unalias <id> [--project]
#   prices.sh promote [<model>…]
#       Move this project's entries (all, or the models named) into your table
#       for every project. One your table prices differently stays in the
#       project, with a warning: nothing is overwritten.
#   prices.sh missing [--json]
#       Models in runs/cost.jsonl that no table prices today, with their token
#       totals and the command that prices each — the list to fill in first.
#       Exit 0 either way.
#   prices.sh used [--json]   (also: prices.sh missing --all)
#       Every model in runs/cost.jsonl, priced or not: tokens, the price it
#       gets today and from which table. Unpriced ones first.
#   prices.sh which <model> [--provider P]
#       Which price a model gets now, and from where.
#   prices.sh show
#       Print both of your tables.
#
# Needs jq. Writes only your two prices.json files, each through a temp file.
set -euo pipefail

SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
ARTEFACTS="${ARTEFACTS_DIR:-$(pwd)/.tlk}"
USER_FILE="$ARTEFACTS/autoresearch/prices.json"
GLOBAL_DIR="${TALAKA_USER_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/talaka}"
GLOBAL_FILE="$GLOBAL_DIR/prices.json"
KIT_FILE="$ARTEFACTS/autoresearch/tools/pricing.json"
[ -f "$KIT_FILE" ] || KIT_FILE="$SELF_DIR/pricing.json"
COST_LOG="$ARTEFACTS/autoresearch/runs/cost.jsonl"
PRICES_JQ="$SELF_DIR/prices.jq"

die() { echo "prices: $*" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "prices: jq required" >&2; exit 3; }
[ -f "$PRICES_JQ" ] || { echo "prices: prices.jq missing next to this script — re-run update.sh" >&2; exit 3; }

TMP_FILES=()
cleanup() { [ ${#TMP_FILES[@]} -eq 0 ] || rm -f "${TMP_FILES[@]}"; return 0; }
trap cleanup EXIT
NULL_JSON=$(mktemp); TMP_FILES+=( "$NULL_JSON" ); printf 'null\n' > "$NULL_JSON"

# table_or_null FILE — FILE when it exists (and parses), else the null table.
table_or_null() {
  if [ -f "$1" ]; then
    jq empty "$1" >/dev/null 2>&1 || { echo "prices: $1 is not valid JSON — fix it first" >&2; exit 4; }
    printf '%s' "$1"
  else printf '%s' "$NULL_JSON"; fi
}
user_or_null()   { table_or_null "$USER_FILE"; }
global_or_null() { table_or_null "$GLOBAL_FILE"; }
kit_or_null() { if [ -f "$KIT_FILE" ]; then printf '%s' "$KIT_FILE"; else printf '%s' "$NULL_JSON"; fi; }

# write_table FILE <jq filter> [jq args…] — apply to that table (or a new one).
write_table() {
  local file="$1" filter="$2"; shift 2
  local src tmp what
  src=$(table_or_null "$file")
  mkdir -p "$(dirname "$file")"
  tmp="$file.tmp.$$"; TMP_FILES+=( "$tmp" )
  if [ "$file" = "$GLOBAL_FILE" ]; then
    what="Your token prices for every project, USD per million tokens. The kit never writes this file; prices.sh does when you run it. A project's own autoresearch/prices.json wins over it; it wins over the kit's tools/pricing.json."
  else
    what="This project's token prices, USD per million tokens. The kit never writes this file; prices.sh does when you run it. Wins over your table for every project (~/.config/talaka/prices.json) and over the kit's tools/pricing.json."
  fi
  jq "$@" --arg what "$what" '(. // {"_what": $what}) | '"$filter" "$src" > "$tmp"
  mv "$tmp" "$file"
}

# Which table a write goes to: --project anywhere in the args picks this
# project's; the rest of the args come back in ARGS_LEFT.
TARGET="$GLOBAL_FILE"; ARGS_LEFT=()
pick_target() {
  local a
  for a in "$@"; do
    if [ "$a" = --project ]; then TARGET="$USER_FILE"; else ARGS_LEFT+=( "$a" ); fi
  done
}
where() { if [ "$TARGET" = "$USER_FILE" ]; then echo "this project"; else echo "every project"; fi; }

is_num() { case "$1" in ''|*[!0-9.]*|*.*.*|.) return 1 ;; esac; }

cmd="${1:-}"; [ $# -gt 0 ] && shift
case "$cmd" in
  set)
    pick_target "$@"; set -- ${ARGS_LEFT[@]+"${ARGS_LEFT[@]}"}
    model="${1:-}"; [ -n "$model" ] && [ "${model#-}" = "$model" ] || die "set: name a model"; shift
    provider="" price='{}'
    while [ $# -gt 0 ]; do
      case "$1" in
        --provider) provider="${2:-}"; [ -n "$provider" ] || die "--provider needs a name"; shift 2 ;;
        --input|--output|--cache-read|--cache-write-5m|--cache-write-1h)
          k="${1#--}"; k="${k//-/_}"; v="${2:-}"
          is_num "$v" || die "$1 takes a number (USD per million tokens), got '$v'"
          price=$(jq -c --arg k "$k" --argjson v "$v" '.[$k] = $v' <<<"$price"); shift 2 ;;
        *) die "set: unknown arg: $1" ;;
      esac
    done
    jq -e 'has("input") and has("output")' <<<"$price" >/dev/null || die "set: --input and --output are both required"
    if [ -n "$provider" ]; then
      write_table "$TARGET" '.providers[$p].models[$m] = $price' --arg p "$provider" --arg m "$model" --argjson price "$price"
      echo "prices: $provider/$model → $(jq -c . <<<"$price") — $(where)"
    else
      write_table "$TARGET" '.models[$m] = $price' --arg m "$model" --argjson price "$price"
      echo "prices: $model → $(jq -c . <<<"$price") — $(where)"
    fi ;;
  unset)
    pick_target "$@"; set -- ${ARGS_LEFT[@]+"${ARGS_LEFT[@]}"}
    model="${1:-}"; [ -n "$model" ] || die "unset: name a model"; shift
    provider=""
    [ "${1:-}" = --provider ] && { provider="${2:-}"; [ -n "$provider" ] || die "--provider needs a name"; }
    [ -f "$TARGET" ] || die "no $TARGET"
    if [ -n "$provider" ]; then
      write_table "$TARGET" 'del(.providers[$p].models[$m]) | if (.providers[$p].models // {}) == {} then del(.providers[$p]) else . end
                  | if (.providers // {}) == {} then del(.providers) else . end' --arg p "$provider" --arg m "$model"
    else
      write_table "$TARGET" 'del(.models[$m])' --arg m "$model"
    fi
    echo "prices: removed ${provider:+$provider/}$model — $(where)" ;;
  alias)
    pick_target "$@"; set -- ${ARGS_LEFT[@]+"${ARGS_LEFT[@]}"}
    id="${1:-}" target="${2:-}"
    [ -n "$id" ] && [ -n "$target" ] || die "alias: <id> <model>"
    write_table "$TARGET" '.aliases[$id] = $t' --arg id "$id" --arg t "$target"
    echo "prices: $id is priced as $target — $(where)" ;;
  unalias)
    pick_target "$@"; set -- ${ARGS_LEFT[@]+"${ARGS_LEFT[@]}"}
    id="${1:-}"; [ -n "$id" ] || die "unalias: <id>"
    [ -f "$TARGET" ] || die "no $TARGET"
    write_table "$TARGET" 'del(.aliases[$id])' --arg id "$id"
    echo "prices: alias $id removed — $(where)" ;;
  promote)
    # This project's entries → your table for every project. Entries your table
    # already has at the same price just leave the project; a different price
    # stays in the project, and both are named. Nothing is overwritten.
    [ -f "$USER_FILE" ] || { echo "prices: this project has no prices.json — nothing to promote"; exit 0; }
    only=$(printf '%s\n' "$@" | jq -R -s -c 'split("\n") | map(select(length > 0))')
    plan=$(jq -n -c --slurpfile p "$(user_or_null)" --slurpfile g "$(global_or_null)" --argjson only "$only" '
      ($p[0] // {}) as $p | ($g[0] // {}) as $g
      | def want($m): ($only | length) == 0 or any($only[]; . == $m);
        [ ($p.models // {} | to_entries[] | select(want(.key))
            | { path: ["models", .key], name: .key, v: .value }),
          ($p.providers // {} | to_entries[] as $pv | ($pv.value.models // {}) | to_entries[] | select(want(.key))
            | { path: ["providers", $pv.key, "models", .key], name: "\($pv.key)/\(.key)", v: .value }),
          ($p.aliases // {} | to_entries[] | select(want(.key) or want(.value))
            | { path: ["aliases", .key], name: "alias \(.key)", v: .value }) ]
      | map(. as $e | ($g | getpath($e.path)) as $have
            | $e + { status: (if $have == null then "move" elif $have == $e.v then "same" else "clash" end) })')
    [ "$(jq length <<<"$plan")" -gt 0 ] || { echo "prices: nothing in this project's table matches"; exit 0; }
    moving=$(jq -c 'map(select(.status != "clash"))' <<<"$plan")
    if [ "$(jq length <<<"$moving")" -gt 0 ]; then
      write_table "$GLOBAL_FILE" 'reduce ($mv[] | select(.status == "move")) as $e (.; setpath($e.path; $e.v))' --argjson mv "$moving"
      write_table "$USER_FILE" 'reduce $mv[] as $e (.; delpaths([$e.path]))
        | if (.providers // {}) != {} then .providers |= with_entries(select((.value.models // {}) != {})) else . end
        | if (.providers // null) == {} then del(.providers) else . end
        | if (.models // null) == {} then del(.models) else . end
        | if (.aliases // null) == {} then del(.aliases) else . end' --argjson mv "$moving"
    fi
    jq -r '.[] | if .status == "move" then "prices: \(.name) — moved to every project"
                 elif .status == "same" then "prices: \(.name) — already priced the same for every project; removed here"
                 else "prices: \(.name) — your table for every project prices it differently; kept here (prices.sh show)" end' <<<"$plan"
    if jq -e 'any(.[]; .status == "clash")' <<<"$plan" >/dev/null; then exit 1; fi ;;
  which)
    model="${1:-}"; [ -n "$model" ] || die "which: name a model"; shift
    provider=anthropic
    [ "${1:-}" = --provider ] && provider="${2:-anthropic}"
    jq -nr --slurpfile kit_arr "$(kit_or_null)" --slurpfile user_arr "$(user_or_null)" --slurpfile global_arr "$(global_or_null)" \
      --arg p "$provider" --arg m "$model" "$(cat "$PRICES_JQ")"'
      price_lookup($p; $m) as $h
      | if $h.price != null then "\($p)/\($m): \($h.price | tojson) — from \(
          { user: "this project (prices.json)", global: "your table for every project", provider: "the kit (provider rate)",
            "first-party": "the kit (list price)" }[$h.source] // $h.source)"
        else "\($p)/\($m): no price — a harness figure if the transcript has one, else the default rate (\(default_model))" end' ;;
  show)
    echo "# Every project — $GLOBAL_FILE"
    if [ -f "$GLOBAL_FILE" ]; then jq . "$GLOBAL_FILE"; else echo "(none yet — prices.sh set … creates it)"; fi
    echo
    echo "# This project — $USER_FILE"
    if [ -f "$USER_FILE" ]; then jq . "$USER_FILE"; else echo "(none — prices.sh set … --project creates it)"; fi ;;
  missing|used)
    json=false
    for a in "$@"; do
      case "$a" in
        --json) json=true ;;
        --all)  cmd=used ;;   # `tlk prices --all`: tlk runs `missing` by default
        *) die "$cmd: unknown arg: $a" ;;
      esac
    done
    if [ ! -s "$COST_LOG" ]; then
      $json && echo '[]' || echo "prices: no measured rows yet ($COST_LOG)"
      exit 0
    fi
    # One row per provider/model pair in measured rows, with today's price.
    rows=$(jq -c --slurpfile kit_arr "$(kit_or_null)" --slurpfile user_arr "$(user_or_null)" --slurpfile global_arr "$(global_or_null)" -s "$(cat "$PRICES_JQ")"'
      [ .[] | select(.source == "measured") | (.models // [])[] | select(type == "object") ]
      | group_by([.provider, .model])
      | map(.[0] as $e
          | price_lookup($e.provider // "unknown"; $e.model // "unknown") as $h
          | { provider: ($e.provider // "unknown"), model: ($e.model // "unknown"),
              tokens: (map(.tokens // 0) | add), rows: length,
              price: $h.price, from: (if $h.price == null then null else $h.source end),
              recorded_as: (map(.price_source // "unknown") | unique) })
      | sort_by([(.price != null), -.tokens])' "$COST_LOG")
    [ "$cmd" = used ] || rows=$(jq -c 'map(select(.price == null) | del(.price, .from))' <<<"$rows")
    if $json; then echo "$rows"; exit 0; fi
    if [ "$cmd" = used ]; then
      echo "Models in measured rows — unpriced first, then most tokens:"
      jq -r '.[] | "  \(.provider)/\(.model)\t\(.tokens) tokens in \(.rows) row(s)\t"
        + (if .price == null then "NO PRICE — charged at \(.recorded_as | join(","))"
           else "in \(.price.input) / out \(.price.output) $/M — \(.from)" end)' <<<"$rows"
      jq -e 'any(.[]; .price == null)' <<<"$rows" >/dev/null \
        && echo "Price one: prices.sh set <model> --input N --output N (prices.sh missing prints each command)"
    elif [ "$(jq length <<<"$rows")" -eq 0 ]; then
      echo "prices: every measured model has a price."
    else
      echo "Models no table prices (most tokens first) — each was charged at the harness's own figure or the default rate:"
      jq -r '.[] | "  \(.model)\t\(.provider)\t\(.tokens) tokens in \(.rows) row(s)\t(recorded: \(.recorded_as | join(",")))\n    prices.sh set \(.model) --input N --output N"' <<<"$rows"
      echo "N is USD per million tokens; add --provider P when only that provider's rate differs."
    fi ;;
  ''|-h|--help) sed -n '2,49p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) die "unknown command: $cmd (set, unset, alias, unalias, promote, which, missing, used, show)" ;;
esac

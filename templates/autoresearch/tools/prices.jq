# prices.jq — the one price lookup, shared by collect-usage.sh, estimate.sh and
# prices.sh (issue #118). Callers prepend this file to their jq program and bind
#   --slurpfile kit_arr  <kit table>   tools/pricing.json: Anthropic's list prices,
#                                      refreshed by update.sh and fetch-pricing.sh
#   --slurpfile user_arr <user table>  autoresearch/prices.json: this project's
#                                      own rates, never written by the kit
# and, optionally (#121),
#   --slurpfile global_arr <table>     ~/.config/talaka/prices.json: your rates
#                                      for every project (TALAKA_USER_DIR moves it)
# Any file may hold a literal null (no table). A caller that does not pass
# global_arr still compiles: it is read through $ARGS.named.
#
# Both tables share one shape:
#   "models":    { "<id>": { "input", "output", "cache_write_5m", "cache_write_1h", "cache_read" } }
#   "providers": { "<name or glob>": { "models": { … } } }   e.g. "bedrock", "elitea-*"
#   "default_model": "<id>"
# The user table may also hold
#   "aliases":   { "<raw id>": "<id>" }                       e.g. "my-gw/sonnet": "claude-sonnet-5-5"
#
# Lookup for a (provider, model) pair, first hit wins — `source` names it:
#   user         this project's providers[<provider>].models, then its models
#   global       the same in your table for every project
#   provider     kit providers[<provider>].models
#   first-party  kit models
# (The callers then fall back to the harness's own figure and the default rate.)

def kit_table:  ($kit_arr[0] // null);
def user_table: ($user_arr[0] // null);
def global_table: (($ARGS.named.global_arr // [null])[0] // null);
def any_table:  kit_table != null or user_table != null or global_table != null;

# Any inference-profile or gateway prefix: us.anthropic., global.anthropic.,
# anthropic-claude-… (issue #88); a version suffix, @date or -YYYYMMDD date.
def bare: sub("^([a-z]+[.-])*anthropic[.-](?=claude-)"; "") | sub("-v[0-9]+(:[0-9]+)?$"; "")
          | sub("@.*$"; "") | sub("-[0-9]{8}$"; "");
def shape_provider: if test("^([a-z]+\\.)*anthropic\\.") then "bedrock"
                    elif test("^claude-.*@") then "vertex" else null end;

# A provider key may be a glob: only `*` is special.
def glob_match($pat):
  . as $s
  | if ($pat | contains("*")) | not then $s == $pat
    else ($pat | gsub("(?<c>[.+?^${}()|\\[\\]\\\\])"; "\\\(.c)") | gsub("\\*"; ".*")) as $re
      | $s | test("^" + $re + "$") end;

# The ids a raw model id is looked up under: the user's alias for it (raw or
# bare) when there is one, then its bare form, then the raw id itself.
def model_keys:
  . as $raw
  | (((global_table.aliases // {}) + (user_table.aliases // {})) as $a | $a[$raw] // $a[$raw | bare] // null) as $alias
  | [ ($alias | if . == null then empty else ., bare end), ($raw | bare), $raw ]
  | reduce .[] as $x ([]; if any(.[]; . == $x) then . else . + [$x] end);

# models objects of a table's providers matching $prov: the exact key first,
# then each glob in key order.
def provider_models($t; $prov):
  ($t.providers // {}) as $ps
  | [ ($ps[$prov].models // empty),
      ($ps | to_entries[] | select(.key != $prov) | .key as $key | select($prov | glob_match($key)) | .value.models // empty) ];

def first_in($tables; $keys): [ $tables[] as $m | $keys[] as $k | $m[$k] // empty ] | first // null;

# {price, source} for one pair; price null when no table names it.
def price_lookup($prov; $raw):
  ($raw | model_keys) as $keys
  | (user_table) as $u | (global_table) as $g | (kit_table) as $k
  | ( if $u != null then first_in(provider_models($u; $prov) + [($u.models // {})]; $keys) else null end ) as $up
  | ( if $g != null then first_in(provider_models($g; $prov) + [($g.models // {})]; $keys) else null end ) as $gp
  | ( if $k != null then first_in(provider_models($k; $prov); $keys) else null end ) as $kp
  | ( if $k != null then first_in([($k.models // {})]; $keys) else null end ) as $kf
  | if   $up != null then {price: $up, source: "user"}
    elif $gp != null then {price: $gp, source: "global"}
    elif $kp != null then {price: $kp, source: "provider"}
    elif $kf != null then {price: $kf, source: "first-party"}
    else {price: null, source: null} end;

# The rate a model nobody priced is charged at — a guess, and callers say so.
def default_model: user_table.default_model // global_table.default_model // kit_table.default_model // "";
def default_price:
  default_model as $d
  | if $d == "" then null
    else ((user_table.models // {})[$d] // (global_table.models // {})[$d] // (kit_table.models // {})[$d] // null) end;

def multipliers: kit_table._fallback_multipliers // {};

# Cost in USD of per-kind token counts (an object with input, output,
# cache_write_5m, cache_write_1h, cache_write_untyped, cache_read) at price $p.
# A per-kind price when the table has one; otherwise the published multiplier
# applied to the input price. Never a flat rate.
def cost_at($p):
  . as $c | multipliers as $mult
  | ($p.cache_write_5m // ($p.input * ($mult.cache_write_5m // 1.25))) as $w5
  | ($p.cache_write_1h // ($p.input * ($mult.cache_write_1h // 2.00))) as $w1h
  | ($p.cache_read     // ($p.input * ($mult.cache_read     // 0.10))) as $cr
  | ( ($c.input // 0) * $p.input + ($c.output // 0) * $p.output
    + ($c.cache_write_5m // 0) * $w5 + ($c.cache_write_1h // 0) * $w1h
    + ($c.cache_write_untyped // 0) * $w5 + ($c.cache_read // 0) * $cr ) / 1000000;

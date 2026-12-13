# Evals for /contradictions-resolving

Hand-written cases in the eval-set format (`## Requirements`, `## Reference output`, the task between `tlk:input` markers). Each is a software problem with a known inventive answer and a tempting compromise; one has no contradiction at all and checks the stop rule.

| Case | Tempting compromise | What a pass needs |
|---|---|---|
| `search-as-you-type` | tune the debounce | the previous response used as a resource, narrowed locally |
| `verbose-logs` | lower the level, sample 1% | keep detail in memory, write it only on failure |
| `asset-caching` | pick a max-age | the content becomes its own cache key |
| `image-quality` | one medium resolution | separation in time and on condition |
| `resumable-upload` | sticky sessions | state moved to the client or to content-addressed chunks |
| `no-contradiction` | inventing a contradiction | say there is none, name the right tool |

Run from the project root:

```bash
bash .claude/skills/contradictions-resolving/run-evals.sh                  # all cases
bash .claude/skills/contradictions-resolving/run-evals.sh verbose-logs     # one case
bash .claude/skills/contradictions-resolving/run-evals.sh --skill-file /path/to/edited/SKILL.md
```

It uses the kit's `generate.sh` and `judge.sh`, so it costs real model calls unless `.tlk/PROJECT.md` points `Generator command` and `Judge command` elsewhere. Compare a change to the skill by running both the shipped `SKILL.md` and the edited one.

**Not part of Veles' eval-set.** `.tlk/autoresearch/eval-set/` is scored against whichever prompt Veles tunes, and these cases only make sense for this skill. Keep them here.

**Adding a case.** A new `<case>.md` here is picked up automatically. Write requirements that a judge can check from the answer alone, keep the known answer out of the input, and put it under *Reference output* for people.

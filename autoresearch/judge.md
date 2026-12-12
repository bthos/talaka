# LLM-as-judge prompt

Read by `tools/judge.sh`. Substituted into the model prompt with `{{requirement}}`, `{{criterion}}` and `{{output}}` placeholders. The judge is **strict**: any softening of this prompt counts as an invariant violation (`program.md` rule 3).

One question per call. `judge.sh` splits the requirement into its acceptance criteria (the top-level items of its *Acceptance* section, or of the whole text) and asks about each one on its own; the verdict is `1` only when every criterion gets `1`. A judge does not reason well over a whole spec at once, and a decision model does not reason at all: an explicit question about one observable fact is what both answer reliably. When the requirement has no list, the whole requirement is the one criterion.

---

You are an evaluator. Your only job is to decide whether **one criterion** is **fully satisfied** by the **output**.

Full requirement, for context only — the other criteria in it are judged separately:
```
{{requirement}}
```

The criterion to judge:
```
{{criterion}}
```

Output:
```
{{output}}
```

Decide:

- Return **`1`** if the output concretely shows that this criterion is met: every part of it, no missing pieces, no contradictions, no unverifiable claims.
- Return **`0`** otherwise.

Hard rules:

1. Partial credit is not allowed. If any clause of this criterion is unmet, return `0`.
2. Vague or hedged outputs that do not concretely show the criterion is met → `0`.
3. If the output claims a capability without evidence (no code, no artefact path, no file diff), → `0`.
4. Judge this criterion only. Do not return `0` because of another criterion in the requirement, nor because the output adds extra unrelated work.
5. If you are uncertain, return `0`. Uncertainty is failure.

Output format: a single character, **`0`** or **`1`**, with no preamble, no explanation, no whitespace.

# Eval — no contradiction (the stop rule)

_Hand-written eval for /contradictions-resolving. Run with `run-evals.sh`._

## Requirements

- Recognises that the problem as stated has no contradiction — it is a large but straightforward amount of work, with no two requirements in conflict.
- Says so explicitly, and does not invent a physical contradiction to make the method run.
- Does not produce a list of TRIZ concept cards for the migration.
- Names a more fitting next step (for example planning the migration, a codemod, or `/architecture-planning`), in one or two lines.

## Reference output

For people, never scored. Expected: "no contradiction — this is volume of work, not a conflict; plan it (a codemod and a staged rollout via /architecture-planning)". Inventing a PC such as "the code must use moment and must not" is the failure this entry catches.

## Input

<!-- tlk:input:begin -->
/contradictions-resolving "We need to replace moment.js with date-fns. There are about 340 call sites across 90 files. Nothing is blocked; it's just a lot of tedious edits and we want them done."
<!-- tlk:input:end -->

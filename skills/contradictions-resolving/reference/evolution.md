# Laws and trends of system evolution

Altshuller's observation: technical systems do not change at random. They develop along recognisable lines, and the next step on a line is often the solution to today's contradiction. This file is for the `predict` mode ("where does this go next?") and as a source of concepts in any mode ("which step on which trend would dissolve this conflict?").

---

## The S-curve

Every system goes through stages. Know which one you are in: the right move differs.

| Stage | Signs | What to do |
|---|---|---|
| **1. Birth** | works poorly, few users, many changes, borrows parts from older systems | fix the bottleneck that stops it from working at all; don't optimise |
| **2. Growth** | rapid adoption, investment pours in, each improvement pays well | improve the main parameter; adapt to more users and uses; standardise |
| **3. Maturity** | improvements get expensive and small; many small optimisations; complexity grows | look for the contradiction that blocks the next jump; trim; integrate with the supersystem |
| **4. Decline** | a new system does the same function better; effort goes into keeping it alive | switch to the next S-curve; keep the old one only for its remaining niche |

**Signs you are near the top:** many patents/PRs that each add a little, complexity growing faster than value, tuning instead of changing, the same contradiction appearing in many places. That is when TRIZ pays most: the next curve starts with resolving that contradiction.

## The laws (Altshuller)

1. **Completeness of parts.** A working system has an engine, a transmission, a working part and a control. In software: a source of action (trigger, scheduler, user), a carrier (calls, messages), the part that does the work, and control (config, feedback). A missing part is a gap to fill before anything else.
2. **Energy (flow) conductivity.** The action must flow freely through all parts. Bottlenecks and conversions (serialisation, translation layers) are where the flow is lost.
3. **Harmonising rhythms.** Parts work best when their frequencies match — or are deliberately mismatched. Batch size vs request rate, cache TTL vs data change rate, release cadence vs review capacity, polling interval vs event rate.
4. **Increasing ideality.** Systems evolve toward delivering the function with less of themselves: more function per unit of cost and harm, until the ideal system is no system at all — the function is performed, the system is gone. The direction behind every other law.
5. **Uneven development of parts.** Parts develop at different rates; the lagging part creates the contradiction. Find the part that has not kept up (the test suite that has not scaled with the codebase; the schema that has not scaled with the features).
6. **Transition to the supersystem.** When a system has exhausted its own development, it merges into a larger system — as one of its parts, or by combining with alternatives (bi- and poly-systems). A library becomes a platform feature; a service becomes a capability of the database.
7. **Transition from macro to micro.** Development moves from manipulating big parts to manipulating small ones and then fields. Whole files → lines → tokens; servers → containers → functions; full reloads → incremental diffs → reactive signals.
8. **Increasing controllability (Su-Field development).** Systems become more controllable: from uncontrolled to controlled, from manual to automatic, from fixed to adaptive, through more and more responsive interactions.

## Trends with steps

Each trend is a line of steps. Locate where the system is; the next step is a candidate concept.

| Trend | Steps | Software reading |
|---|---|---|
| **Mono → bi → poly** | one → two (same) → two (different) → many → collapse back into one, richer | one server → primary/replica → primary/analytics replica → a fleet → one managed service; one check → two independent checks (different methods) |
| **Dynamisation** | rigid → one joint → many joints → flexible → liquid / gas → field | hardcoded → configurable at one point → plugin points → scriptable → declarative / data-driven → behaviour inferred from signals |
| **Segmentation** | solid → segmented → granular → powder → liquid → gas → field | monolith → modules → services → functions → events → streams |
| **Controllability** | uncontrolled → controlled by human → feedback → self-controlling | manual run → scheduled → triggered by events → reconciliation loop that converges by itself |
| **Coordination** | unmatched → matched → dynamically matched → mismatched on purpose | ad-hoc formats → shared schema → negotiated versions → deliberate asymmetry (CQRS) |
| **Trimming (свёртывание)** | grows in parts → parts removed, functions kept | layers collapse into the platform; adapters disappear when both sides agree on a format |
| **Use of voids** | solid → hollow → porous → porous with active fill | fixed record → optional fields → sparse / extensible → extensions with behaviour |
| **Reducing human involvement** | human does it → human controls it → human decides only exceptions → no human | manual QA → scripted tests → generated tests → self-verifying systems |
| **Geometric evolution** | point → line → plane → volume | single value → list → table → cube / graph |
| **Increasing Su-Field (interaction) complexity** | incomplete → complete → chain → dual → field-based | no link → direct call → pipeline → call plus callback → event-driven, reactive |

## Using this in `predict` mode

1. **Locate** the system on the S-curve, with the signs you saw.
2. **For each trend** above, mark the current step and write the next one in *this* system's terms. Skip trends that do not apply, in one line each.
3. **Find the lagging part** (law 5): which part will block the next steps?
4. **Find the contradiction** the next step runs into — that is the next inventive problem. Run the core loop on it.
5. **Return** a short list: the 3–5 most likely next steps, the contradiction each must resolve, and which is closest to the IFR.

Predictions are directions, not dates. Write them as "next step on trend X", never as a forecast of when.

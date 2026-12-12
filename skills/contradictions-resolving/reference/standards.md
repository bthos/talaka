# The 76 standard solutions

Altshuller's standards (система 76 стандартов) are typical transformations for typical problem models. Where the 40 principles answer *contradictions*, standards answer *interaction models*: "this interaction is missing / too weak / harmful / cannot be measured — do this." Use them in `full` mode (ARIZ steps 1.7, 3.6 and 5.1) and whenever the problem is easier to state as a bad interaction than as a contradiction.

## The model: substance–field (веполь), read for software

A minimal working system is a triad: **S1** (the product, acted on), **S2** (the tool, acting), and **F** (the field — the interaction that lets S2 act on S1).

| Classic | Software reading |
|---|---|
| S1 — product | the thing processed: a record, a request, a message, a user's view, a file |
| S2 — tool | the thing acting: a service, a function, a validator, a cache, a job |
| F — field | the interaction: a call, an event, a data flow, a shared store, a convention, a signal |
| incomplete su-field | a part with nothing acting on it, or a tool with no channel to the product |
| harmful interaction | the tool's action damages the product or the system (corrupts, blocks, leaks, overloads) |
| insufficient interaction | the action happens but is too weak, slow, coarse or unreliable |
| "ferromagnetic" additive | a highly controllable, responsive element — something that reacts precisely to a signal you already control |

Write the model of the problem as a triad, mark the bad link, then look up the class. The readings are the kit's own; where a classic standard has no useful software sense (heat, magnetism), it is named and set aside rather than forced.

---

## Class 1 — Building and destroying interactions (13)

### 1.1 Completing an interaction (8)

| # | Standard | Software reading |
|---|---|---|
| 1.1.1 | Complete an incomplete su-field: add the missing S or F | the product has no tool, or the tool no channel: add the missing component or connection (a hook, an event, a callback) |
| 1.1.2 | Internal additive: add a substance *into* S1 or S2 to make it controllable | put a field into the data itself (a version, a marker, a capability flag) so the tool can act on it |
| 1.1.3 | External additive: attach a substance to S1 or S2 from outside | wrap without modifying: metadata alongside, an envelope, a sidecar, a header |
| 1.1.4 | Use the environment as the additive | use what surrounds the product: the request context, the transport, the database, the filesystem |
| 1.1.5 | Change the environment by adding to it | enrich the surroundings: add an index, a lookup table, a context value everyone can read |
| 1.1.6 | Minimal regime: when a precise small action is hard, apply excess and remove the surplus | over-fetch, over-compute, over-send, then trim (#16) |
| 1.1.7 | Maximal regime: when the product cannot take the maximal action, apply it to an intermediate that passes it on | do the heavy work on a copy or a staging object, then swap (#24, #26, #21) |
| 1.1.8 | Selectively maximal: maximal in some zones, minimal in others — protect the minimal zones, or activate the maximal ones | strong guarantees on the critical path only; a protective layer around the fragile part (#3) |

### 1.2 Removing harmful interactions (5)

| # | Standard | Software reading |
|---|---|---|
| 1.2.1 | Introduce a third substance S3 between S1 and S2 | put something between: a queue, an anti-corruption layer, a buffer, an adapter (#24) |
| 1.2.2 | Make S3 a modification of S1 or S2 | the intermediary is made of what is already there: a copy of the data, a view of the table, a read-only version of the service (#26) |
| 1.2.3 | Draw the harmful action off onto a sacrificial substance | let something cheap take the hit: a canary, a sacrificial replica, a quarantine queue, a dead-letter queue |
| 1.2.4 | Counteract the harmful field with a second field | a counter-action: a compensating transaction, a rate limiter against a flood, a circuit breaker against cascading failure |
| 1.2.5 | Switch off a harmful link (classic: demagnetise) | remove the coupling at the moment it hurts: detach the listener, drain the node, pause the consumer during the risky step |

## Class 2 — Developing interactions (23)

### 2.1 Complex interactions (2)

| # | Standard | Software reading |
|---|---|---|
| 2.1.1 | Chain su-field: make a link into its own su-field | turn a direct call into a pipeline of independently controllable steps |
| 2.1.2 | Dual su-field: add a second field to a poorly controlled one | add a second channel: a callback alongside the call, a control channel alongside data, a reconciliation alongside events |

### 2.2 Forcing interactions (6)

| # | Standard | Software reading |
|---|---|---|
| 2.2.1 | Replace or add a more controllable field | an uncontrolled interaction (shared mutable state, polling) → a controllable one (explicit events, leases, contracts) |
| 2.2.2 | Fragment the tool S2 | finer-grained tools: per-key workers, per-tenant limits, per-field validators (#1) |
| 2.2.3 | Use capillary-porous substances | structures with many small channels: sharded queues, partitioned topics, sparse structures (#31) |
| 2.2.4 | Dynamise: make the system more flexible, mobile | from fixed to adaptive (#15) |
| 2.2.5 | Structure the field: uniform → patterned | the interaction gets a shape: priority lanes, scheduled windows, ordered partitions |
| 2.2.6 | Structure the substance | the data gets a shape that does the work: sorted, indexed, bucketed, content-addressed |

### 2.3 Coordinating rhythms (3)

| # | Standard | Software reading |
|---|---|---|
| 2.3.1 | Match the field's frequency to the product's or tool's natural frequency (or deliberately mismatch) | poll at the rate data changes; batch at the rate it arrives; jitter to break unwanted lockstep |
| 2.3.2 | Match the frequencies of fields in a complex su-field | align related cycles: cache TTL with refresh schedule, retry backoff with recovery time |
| 2.3.3 | Do two incompatible actions each in the other's pauses | interleave: maintenance in the gaps between bursts; writes between reads; GC between requests (#19) |

### 2.4 Highly controllable additives — "ferro-fields" (12)

Classic: introduce ferromagnetic particles and a magnetic field, then develop that pair (2.4.1 proto-ferfield, 2.4.2 ferfield, 2.4.3 magnetic liquids, 2.4.4 porous structures with ferro-particles, 2.4.5 complex ferfield, 2.4.6 ferfield in the environment, 2.4.7 physical effects, 2.4.8 dynamisation, 2.4.9 structuring, 2.4.10 rhythm matching, 2.4.11 electric currents instead, 2.4.12 electro-rheological liquids).

**Software reading, one idea:** when control is poor, add an element that responds *precisely and cheaply* to a signal you already control, then develop control through it — a feature flag read on every path, a routing key the platform already honours, a version tag every consumer checks, a policy engine. The twelve sub-steps are the same development line as the trends in `evolution.md` (dynamise, structure, match rhythms) applied to that element.

## Class 3 — Transition to the supersystem and to the micro level (6)

| # | Standard | Software reading |
|---|---|---|
| 3.1.1 | Combine with another system into a bi- or poly-system | two instances work together: primary + replica, two caches, two checkers, two regions |
| 3.1.2 | Develop the links inside a bi/poly-system | from independent copies to coordinated ones: shared queue, consensus, leader election |
| 3.1.3 | Increase the differences between elements | the copies do different jobs: a fast approximate one and a slow exact one; read and write models (#40) |
| 3.1.4 | Collapse the bi/poly-system back into one, richer element | the pair becomes a single component with both abilities (a store with built-in replication) |
| 3.1.5 | Opposite properties in the whole and the parts | a reliable whole of unreliable parts; a flexible whole of rigid parts (`separation.md` §4) |
| 3.2.1 | Move to the micro level | solve it in the representation: the format, the encoding, the bits, the type system (law 7 in `evolution.md`) |

## Class 4 — Detection and measurement (17)

The most directly useful class for software: observability, testing, monitoring.

### 4.1 Roundabout ways (3)

| # | Standard | Software reading |
|---|---|---|
| 4.1.1 | Change the system so that detection or measurement is no longer needed | make the bad state impossible instead of detecting it: types, constraints, idempotency, immutability |
| 4.1.2 | Measure a copy or an image | measure the replica, the snapshot, the shadow traffic, the log — not the live system (#26) |
| 4.1.3 | Replace measurement with two successive detections of change | instead of measuring a value continuously, detect "changed since" (watermarks, ETags, checksums compared twice) |

### 4.2 Building a measuring system (4)

| # | Standard | Software reading |
|---|---|---|
| 4.2.1 | Complete a su-field with a field at the output | make the system emit a signal (a metric, an event, a log line) at the point of interest |
| 4.2.2 | Add an easily detectable additive to the product | tag it: trace IDs, canary records, marker values, watermarks (#32) |
| 4.2.3 | If nothing can be added to the product, add to the environment | instrument the surroundings: proxy logs, database statistics, network capture |
| 4.2.4 | If nothing can be added to the environment, create the additive from the environment itself | derive the signal from what is already there: timing, sizes, error rates, absence of heartbeats |

### 4.3 Enhancing measurement (3)

| # | Standard | Software reading |
|---|---|---|
| 4.3.1 | Use natural effects | measure through a property that already changes with the state (latency rises before failure; queue depth before overload) |
| 4.3.2 | Use resonance of the whole system | probe with a varying load and watch where it responds (load tests, chaos experiments) |
| 4.3.3 | Use resonance of an attached object | a synthetic probe attached to the system (synthetic transactions, health endpoints that exercise the real path) |

### 4.4 Measurement through highly controllable additives (5)

Classic: ferro-particles for measuring (4.4.1–4.4.5). Software reading: measure through the controllable element from 2.4 — the flag, the routing key, the policy engine already sees every relevant request; record there.

### 4.5 Direction of evolution of measurement (2)

| # | Standard | Software reading |
|---|---|---|
| 4.5.1 | Move to bi- and poly-measuring systems | several independent signals: metrics + logs + traces; client-side + server-side; two checkers that disagree |
| 4.5.2 | Measure derivatives instead of values | alert on rate of change and acceleration, not on thresholds (error *rate* rising, disk fill *speed*) |

## Class 5 — How to apply the standards simply (17)

### 5.1 Introducing substances (4)

| # | Standard | Software reading |
|---|---|---|
| 5.1.1 | Introduce indirectly: a void instead of a substance; a field instead; an external additive; a tiny dose; a temporary one | add as little as possible: a missing value as the signal; a convention instead of a component; metadata outside; a temporary shim with a removal condition |
| 5.1.2 | Split the product into interacting parts | let the product act on itself: split the record, the request, the message into parts that check or drive each other |
| 5.1.3 | Introduced substance disappears after it has done its job | self-removing additions: TTLs, temporary tables, scaffolding removed after migration, flags removed after rollout (#34) |
| 5.1.4 | When much substance is needed but forbidden, use "inflated" structures (foam, voids) | big in reach, small in cost: sparse structures, lazy materialisation, virtual scrolling, references instead of copies |

### 5.2 Introducing fields (3)

| # | Standard | Software reading |
|---|---|---|
| 5.2.1 | Use fields already present | existing events, existing calls, existing signals (`resources.md`) |
| 5.2.2 | Use fields from the environment | what the platform already emits: OS signals, browser lifecycle events, database notifications, CI events |
| 5.2.3 | Use substances that are sources of fields | data that triggers by itself: expiring records, scheduled entries, change-data-capture from the store |

### 5.3 Phase transitions (5)

| # | Standard | Software reading |
|---|---|---|
| 5.3.1 | Change the phase of a substance | change the state the data or component is in: draft ↔ published, hot ↔ cold, mutable ↔ frozen |
| 5.3.2 | Dual-phase: a substance that switches phase with conditions | a component that changes mode with load or state: degraded mode, read-only mode, half-open breaker |
| 5.3.3 | Use phenomena accompanying the transition | do work at the transition: on deploy, on promotion, on first read, on expiry (#36) |
| 5.3.4 | Move to a two-phase state | both states at once, in parts: a shadow mode that runs and does not decide; a dual-write window |
| 5.3.5 | Use interactions between the phases | the two states inform each other: the old version validates the new; the shadow compares with the live |

### 5.4 Using natural phenomena (2)

| # | Standard | Software reading |
|---|---|---|
| 5.4.1 | Self-controlled transitions: the object switches state by itself | self-driven state changes: expiry, leases, timeouts, reconciliation |
| 5.4.2 | Amplify a weak output field near a transition point | act where a small signal has a big effect: just before saturation, at the moment of a cut-over |

### 5.5 Generating particles (3)

| # | Standard | Software reading |
|---|---|---|
| 5.5.1 | Obtain particles by decomposing a higher structure | derive the small units from a bigger one: split a document into chunks, a log into events, a diff into hunks |
| 5.5.2 | Obtain particles by combining lower structures | build the needed unit from smaller ones: compose a key, assemble a view, aggregate events into a state |
| 5.5.3 | Apply 5.5.1 and 5.5.2 together, from the nearest level | decompose and recombine around the level you need, not from scratch |

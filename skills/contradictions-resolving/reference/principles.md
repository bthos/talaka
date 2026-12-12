# The 40 inventive principles

Altshuller's 40 principles (приёмы устранения технических противоречий), each with its classic sense, readings for software and the systems around it, and where it misleads. The software readings are this kit's own.

**How to use this file.** Come here *after* the separations (`separation.md`): each separation that opened points to a set of principles (table at the end). Read those first. Then scan all 40 once, fast, for anything the separations missed. A principle is a direction to look in, not an answer — a card that only says "#1 Segmentation" is not a concept.

**Why no contradiction matrix.** Altshuller's 39×39 matrix maps pairs of engineering parameters to principles. Its parameters (weight of a moving object, temperature, …) fit software poorly, and its statistics are weak even in mechanics. Scanning 40 principles through a separation filter costs you little and misses less. A short heuristic table for common software conflicts is at the end instead.

---

## 1. Segmentation — Дробление

**Classic:** divide an object into independent parts; make it sectional; increase the degree of fragmentation.

**Software:** split a monolith, a table, a request, a lock, a file, a release. Shard by key; chunk an upload; stream instead of load; paginate; per-tenant or per-row locks instead of one global lock; split one long transaction into idempotent steps; feature slices instead of one big release.

**Misleads when:** the parts must coordinate constantly — segmentation then moves the cost into the seams (distributed transactions, chatty calls).

## 2. Taking out — Вынесение

**Classic:** extract the disturbing part, or extract only the one useful part.

**Software:** take the slow, risky or noisy part out of the hot path — to a queue, a worker, a sidecar, a build step. Or take out *only* what is needed: the one field instead of the record, the one function instead of the library, the interface instead of the implementation.

**Misleads when:** the extracted part is needed synchronously for correctness — then you have only added latency and a failure mode.

## 3. Local quality — Местное качество

**Classic:** make each part work in the conditions that suit it best; non-uniform structure instead of uniform.

**Software:** different consistency, retention, cache policy, replication or test depth per part — strong consistency for money, eventual for likes; hot data on fast storage, cold on cheap; strict validation at the boundary, trust inside.

**Misleads when:** the non-uniformity is invisible to the people who change it — document it in the code that enforces it.

## 4. Asymmetry — Асимметрия

**Classic:** replace a symmetrical form with an asymmetrical one; increase asymmetry.

**Software:** reads and writes on different paths (CQRS); cheap common path, expensive rare path; optimistic fast path with a slow fallback; asymmetric keys; different SLAs for different clients.

**Misleads when:** the "rare" path is not rare in production — measure before you skew.

## 5. Merging — Объединение

**Classic:** merge identical or related objects or operations in space or in time.

**Software:** batch requests, coalesce writes, combine queries (dataloader), deduplicate concurrent identical requests (single-flight), merge build steps, one pass over the data for several results, piggy-back data on a message already being sent.

**Misleads when:** merged work fails as a unit — one bad item must not sink the batch.

## 6. Universality — Универсальность

**Classic:** one part performs several functions, removing the need for others.

**Software:** the identifier is also the cache key, the shard key and the sort order; the log is also the audit trail and the event source; the test is also the documentation; the health check also warms the cache.

**Misleads when:** the roles change at different rates — then the shared part becomes a bottleneck to change (a field that means three things).

## 7. Nested doll — Матрёшка

**Classic:** place one object inside another; pass one through a cavity of another.

**Software:** layered caches (L1 → L2 → CDN); nested transactions and savepoints; middleware chains; envelope formats (a message inside a message); progressive enhancement; a fast index nested inside the slow store.

**Misleads when:** each layer adds latency and its own invalidation story.

## 8. Anti-weight — Антивес

**Classic:** compensate weight by joining with something that has lift, or by environmental forces.

**Software:** offset a cost with something that pays it back — precomputation paid by idle time; an expensive operation that also produces a useful by-product; letting the platform carry the load (CDN, the browser's own cache, the database's own features).

**Misleads when:** the counter-force is unreliable (idle time that is not idle at peak).

## 9. Preliminary anti-action — Предварительное антидействие

**Classic:** if an action has harmful effects, apply an opposite action in advance.

**Software:** pre-register a compensation before a saga step; write the undo record before the change; lower a limit before a risky deploy; a circuit breaker armed before the call; idempotency key issued before the request is sent.

**Misleads when:** the anti-action itself is the expensive part and the harm is rare.

## 10. Preliminary action — Предварительное действие

**Classic:** perform the required change fully or partly in advance; arrange objects so they act from the most convenient place without losing time.

**Software:** precompute, prefetch, prerender, pre-warm, compile ahead of time, build indexes before the query, generate thumbnails at upload, sign URLs ahead, keep a pool of ready connections or workers.

**Misleads when:** most of the work done in advance is never used — then it is pure cost. Pair with #16 or a prediction.

## 11. Beforehand cushioning — Заранее подложенная подушка

**Classic:** compensate for low reliability with emergency measures prepared in advance.

**Software:** fallbacks, default values, stale-while-revalidate, a read replica to fail over to, feature-flag kill switches, backups tested by restore, a cached last-good config.

**Misleads when:** the cushion is never exercised and silently rots — exercise it on purpose.

## 12. Equipotentiality — Эквипотенциальность

**Classic:** change working conditions so the object need not be raised or lowered.

**Software:** remove the need to move data or state between levels — compute where the data is (push-down to the database, edge compute); keep formats equal at both ends so nothing is converted; same code on client and server.

**Misleads when:** "where the data is" is a resource you cannot load further.

## 13. The other way round — Наоборот

**Classic:** invert the action; make the movable part fixed and the fixed part movable; turn the object upside down.

**Software:** push instead of pull (and the reverse); the server asks the client; the callee chooses instead of the caller; data moves to code or code to data; inversion of control; test the output, not the steps; let the consumer declare what it needs (contract-driven); write first, validate later (or the reverse).

**Misleads when:** the inversion only moves the same load to the other side. Check what actually disappears.

## 14. Spheroidality — Сфероидальность

**Classic:** replace linear parts with curved ones; use rollers, spheres, rotation.

**Software:** replace linear with cyclic — ring buffers, rotating logs, round-robin, consistent hashing on a ring, cyclic schedules; replace a straight line of steps with a loop that converges (retry with backoff, reconciliation loops).

**Misleads when:** the cycle hides unbounded growth (a ring that is silently overwritten while someone still needs the data).

## 15. Dynamics — Динамичность

**Classic:** make characteristics change to be optimal at each stage; make a rigid object movable or adaptable; split it into parts that move relative to each other.

**Software:** adaptive limits, autoscaling, adaptive bitrate, JIT and adaptive query plans, runtime-tunable behaviour driven by measured load rather than by a human. (A human-tuned knob is a compromise — see the detector in `SKILL.md`; a self-adjusting one driven by the conflict itself is dynamics.)

**Misleads when:** the controller oscillates or reacts to its own effect. Needs damping and #23 Feedback done right.

## 16. Partial or excessive action — Частичное или избыточное действие

**Classic:** if 100% is hard, do a little less or a little more, and correct.

**Software:** over-fetch a superset and filter locally; under-compute and refine (progressive rendering, approximate answers first — HyperLogLog, sampling — exact on demand); send more than needed so the next request is unnecessary; accept "good enough now, exact later".

**Misleads when:** "a little less" is silently wrong for someone who needs exact.

## 17. Another dimension — Переход в другое измерение

**Classic:** move from a line to a plane, a plane to a volume; multi-storey arrangement; use the other side.

**Software:** add an axis the problem does not have yet — time (versioning, temporal tables, event history), tenant, region, priority lane, a second channel (out-of-band control, a side channel for metadata), the other side of the interface (the client does it).

**Misleads when:** the new dimension multiplies the test matrix.

## 18. Mechanical vibration — Механические колебания

**Classic:** use oscillation; increase its frequency; use resonance.

**Software:** heartbeats, polling, jitter, periodic probing, chaos experiments, randomisation to break lockstep (jittered backoff), canaries that "shake" the system; resonance — match a schedule to the natural rhythm of the load.

**Misleads when:** the oscillation is the load (thundering herd from synchronized polling) — add jitter.

## 19. Periodic action — Периодическое действие

**Classic:** replace continuous action with periodic or pulsed; use pauses for other actions.

**Software:** batch windows, periodic compaction, scheduled reindexing, sampling instead of tracing everything, garbage collection in pauses, use the gap between pulses for maintenance.

**Misleads when:** the period is longer than users will tolerate stale results.

## 20. Continuity of useful action — Непрерывность полезного действия

**Classic:** carry on work without pauses; eliminate idle and intermediate motions.

**Software:** streaming instead of batch, pipelining, keep-alive connections, continuous deployment, incremental builds and incremental computation (only what changed), no cold starts.

**Misleads when:** continuous means always paying — combine with #19 where the load is bursty.

## 21. Skipping — Проскок

**Classic:** perform a harmful or hazardous stage at high speed.

**Software:** do the dangerous window fast — atomic rename instead of in-place write, swap a pointer instead of copying, blue-green cut-over, lock for a microsecond around the swap only, migrations that do the slow part online and the switch in one step.

**Misleads when:** "fast" is not atomic — a fast non-atomic step is still a race.

## 22. Blessing in disguise — Обратить вред в пользу

**Classic:** use harmful factors to obtain a positive effect; remove a harm by adding it to another harm; amplify it until it stops being harmful.

**Software:** errors as signals (an error rate drives the circuit breaker); a bot's traffic used to warm the cache; duplicate requests used as free retries or as a consistency check; noisy logs mined for anomaly detection; a slow path used as a rate limiter; conflicts surfaced as features (merge UI).

**Misleads when:** the harm is a cost to someone else (a user's patience, a partner's quota).

## 23. Feedback — Обратная связь

**Classic:** introduce feedback; if it exists, change it.

**Software:** backpressure, adaptive concurrency, autoscaling on a measured signal, tests in the loop, health checks that drive routing, user telemetry that drives defaults; change existing feedback — faster, more local, on a better signal (latency, not CPU).

**Misleads when:** the signal lags or is gamed. Feedback on the wrong metric optimises the wrong thing.

## 24. Intermediary — Посредник

**Classic:** use an intermediate object to transfer or carry out an action; connect an object temporarily to another that is easy to remove.

**Software:** a queue, a proxy, an adapter, an anti-corruption layer, an outbox table, a staging area, a facade during a migration, a temporary shim that is easy to delete.

**Misleads when:** the intermediary becomes permanent and nobody owns it. Give it a removal condition.

## 25. Self-service — Самообслуживание

**Classic:** the object serves itself and performs auxiliary and repair functions; use waste resources.

**Software:** self-healing (reconciliation loops, supervisors), self-describing data (schemas in the payload), self-validating artefacts (checksums, signatures), self-expiring data (TTL), self-cleaning tests, a system that reports its own state rather than being polled.

**Misleads when:** the self-repair hides a defect nobody then fixes. Count and surface the repairs.

## 26. Copying — Копирование

**Classic:** use a simple, cheap copy instead of an unavailable, complex, fragile or expensive object.

**Software:** replicas, snapshots, forks, copy-on-write, test doubles and fixtures, a shadow environment receiving mirrored traffic, a model or simulation instead of the real thing, a cached copy of a remote resource.

**Misleads when:** the copy drifts from the original — it then tests or serves something that no longer exists.

## 27. Cheap short-living objects — Дешёвая недолговечность взамен дорогой долговечности

**Classic:** replace an expensive durable object with many cheap short-lived ones.

**Software:** immutable infrastructure (replace, don't repair), ephemeral environments per branch, throwaway containers, short-lived tokens instead of long-lived secrets, disposable caches, spike solutions written to be thrown away.

**Misleads when:** creation is not actually cheap (slow cold starts, rate-limited provisioning).

## 28. Mechanics substitution — Замена механической схемы

**Classic:** replace a mechanical system with an optical, acoustic, thermal or field-based one; use fields that act at a distance.

**Software:** replace explicit wiring with a field everybody is in — events and subscriptions instead of direct calls; declarative configuration instead of imperative steps; a convention instead of a registration; a broadcast instead of a fan-out loop; content-addressing instead of a lookup table.

**Misleads when:** the "field" hides who depends on what. Implicit coupling is still coupling.

## 29. Pneumatics and hydraulics — Пневмо- и гидроконструкции

**Classic:** use gas and liquid parts instead of solid ones.

**Software:** make rigid structures fluid — schemaless or schema-on-read storage, elastic pools, buffers that absorb bursts, flexible message formats (tolerant reader), fluid layouts.

**Misleads when:** fluidity removes guarantees someone relied on — validate where it matters (#3).

## 30. Flexible shells and thin films — Гибкие оболочки и тонкие плёнки

**Classic:** use flexible shells and thin films instead of three-dimensional structures; isolate an object with a thin film.

**Software:** a thin wrapper instead of a rewrite; a sandbox around untrusted code; an interface layer that isolates a dependency; a thin client; a membrane at the boundary (validation, sanitisation) instead of hardening everything inside.

**Misleads when:** the film leaks — a thin wrapper that exposes the wrapped API's types is not a film.

## 31. Porous materials — Пористые материалы

**Classic:** make the object porous or add porous elements; fill the pores with a useful substance.

**Software:** leave deliberate gaps — extension points, hooks, reserved fields, spare capacity, sparse IDs, gaps in ordering keys (fractional indexing), a reserved header in a protocol; then fill them with something useful (fill padding with a checksum, empty slots with prefetched data).

**Misleads when:** the pores are never used and add complexity — every hook needs a caller.

## 32. Colour changes — Изменение окраски

**Classic:** change the colour or transparency of an object or its surroundings; add colour markers to see what is hard to see.

**Software:** make the invisible visible — tracing IDs, tags and labels, coloured log levels, diff highlighting, provenance markers, taint tracking; make the visible invisible — hide internals behind an interface, redact.

**Misleads when:** markers multiply until nobody reads them.

## 33. Homogeneity — Однородность

**Classic:** make interacting objects of the same material.

**Software:** same language, format, protocol or model on both sides — one schema generated for client and server, one serialisation, the same database engine in test and production, the same build in CI and locally.

**Misleads when:** homogeneity forces a poor fit on one side.

## 34. Discarding and recovering — Отброс и регенерация частей

**Classic:** parts that have done their job are discarded or modified during operation; consumed parts are restored during operation.

**Software:** throw away what has served — ring buffers that drop old entries, scaffolding code deleted after migration, temporary tables, consumed messages acknowledged and gone, feature flags removed after rollout; recover — regenerate derived data from the source (caches, indexes, projections) instead of storing it durably.

**Misleads when:** you discard something that was the only copy. Discard only what can be regenerated.

## 35. Parameter changes — Изменение физико-химических параметров

**Classic:** change the physical state, concentration, flexibility, temperature.

**Software:** change the representation — format (row ↔ columnar), precision, encoding, compression, granularity (events ↔ snapshots), consistency level, the unit the system counts in (requests → bytes, users → tenants).

**Misleads when:** conversions at the boundary cost more than they save.

## 36. Phase transitions — Применение фазовых переходов

**Classic:** use effects that happen during a phase transition (volume change, heat).

**Software:** use the moment of state change — on deploy, on first request, on login, on schema migration, on cache miss, on leader election, on commit. Do the work at the transition the system already goes through (migrate a record lazily on first read; warm on promotion).

**Misleads when:** the transition is rare or never happens for some data (lazy migration that never finishes for cold records).

## 37. Thermal expansion — Термическое расширение

**Classic:** use expansion or contraction of materials with temperature; combine materials with different coefficients.

**Software:** structures that grow and shrink with load — elastic scaling, dynamic arrays, adaptive timeouts that widen under load; two parts that react differently to the same pressure (a fast tier that saturates first and spills to a slow tier).

**Misleads when:** growth has no ceiling — set one.

## 38. Strong oxidants — Сильные окислители

**Classic:** enrich the medium to intensify the process (air → oxygen → ionised oxygen → ozone).

**Software:** intensify the environment instead of the object — richer context in requests (send the hint, the version, the intent), stronger signals (structured errors instead of strings), more capable infrastructure for the one hot step, higher-quality inputs (validate and enrich at ingest so everything downstream is simpler).

**Misleads when:** enrichment travels everywhere while only one step needs it.

## 39. Inert atmosphere — Инертная среда

**Classic:** replace the normal environment with an inert one; carry out the process in a vacuum.

**Software:** run in a neutral environment — sandboxes, hermetic builds, read-only filesystems, immutable data, pure functions, isolated tests with no network, a clean room for untrusted input.

**Misleads when:** the inert environment no longer resembles production.

## 40. Composite materials — Композиционные материалы

**Classic:** change from uniform to composite materials.

**Software:** combine mechanisms with complementary properties — cache + log (fast and durable), probabilistic filter + exact store (Bloom filter in front of the disk), optimistic + pessimistic locking by contention, CRDT + server authority, rules + learned model, static typing + runtime validation at the edges.

**Misleads when:** the composite has two failure modes instead of one, and nobody knows which one fired.

---

## From a separation to principles

Read these first after a separation opens (`separation.md`). They are starting points, not a fence.

| Separation | Principles to read first |
|---|---|
| **In space** — P here, not-P there | 1 Segmentation · 2 Taking out · 3 Local quality · 4 Asymmetry · 7 Nested doll · 13 The other way round · 17 Another dimension · 24 Intermediary · 26 Copying · 30 Thin films |
| **In time** — P now, not-P then | 9 Preliminary anti-action · 10 Preliminary action · 11 Cushioning · 15 Dynamics · 16 Partial or excessive · 19 Periodic action · 20 Continuity · 21 Skipping · 34 Discarding and recovering · 36 Phase transitions |
| **On condition** — P for some inputs, not-P for others | 3 Local quality · 15 Dynamics · 23 Feedback · 32 Colour changes · 35 Parameter changes · 37 Thermal expansion · 38 Strong oxidants · 40 Composite |
| **Whole and parts** — the whole is P, the parts are not-P (or the reverse) | 1 Segmentation · 5 Merging · 6 Universality · 12 Equipotentiality · 22 Blessing in disguise · 25 Self-service · 27 Cheap short-living · 28 Field substitution · 33 Homogeneity · 40 Composite |

## Common software conflicts — where to look first

A heuristic for a fast start, not a matrix. It names where inventive answers to these conflicts have often come from.

| Improve… | …and this gets worse | Look first at |
|---|---|---|
| Latency | Freshness / consistency | 10, 16, 36, 25 (self-expiring), 28 (content-addressing), 3 |
| Latency | Cost / resource use | 10, 19, 34, 8, 5, 27 |
| Throughput | Correctness / ordering | 1 (partition by key), 5, 24, 9, 40 |
| Flexibility / configurability | Simplicity | 15 (self-adjusting), 6, 31, 25, 28 (convention over registration) |
| Safety / validation | Speed of delivery | 39, 26, 11, 30, 3, 9 |
| Observability (more data) | Cost / noise | 19, 34 (keep, then discard), 16, 32, 22 |
| Generality (reuse) | Fit for each caller | 3, 31, 40, 7, 17 |
| Availability | Consistency | 3, 40, 11, 17 (time: versions), 24 |
| Security | Usability | 9, 10, 27, 28, 3, 36 (at the transition, not every time) |
| Backward compatibility | Evolving the model | 24, 17 (versions), 29 (tolerant reader), 36 (migrate on read), 34 |

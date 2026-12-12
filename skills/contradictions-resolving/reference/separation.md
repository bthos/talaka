# Resolving a physical contradiction — separation

A physical contradiction (физическое противоречие) says: *element X must be P and must be not-P*. Separation (разделение противоречивых свойств) keeps both demands and gives each its own place, time, condition or level, so they stop meeting.

**Try all four.** The first separation that fits is usually the one everybody already thought of. Write one line per separation even when it looks closed — "in time: no, both are needed at the same request" is a result. Then go to `principles.md` with the ones that opened.

**Before separating, check the demand.** Ask of each side: *is P needed everywhere, always, for everyone, by the whole?* Each "no" is a separation:

| Question | If the answer is "no" | Separation |
|---|---|---|
| Is P needed **everywhere**? | P only in some places | in space |
| Is P needed **always**? | P only at some moments | in time |
| Is P needed **for everything / everyone**? | P only for some inputs, users, states | on condition |
| Is P needed **by the whole and by every part**? | P only at one level | between system levels |

If every answer is "yes", the PC is probably stated at the wrong level, or on the wrong element: go back to the function (step 0) or pick another X.

---

## 1. Separation in space — в пространстве

P in one place, not-P in another; or the operating zone has P while the rest does not.

- **Where exactly is P needed?** Narrow the operating zone to the smallest place. The rest of the system is free to be not-P.
- Software: hot path vs cold path; client vs server; edge vs origin; the boundary vs the inside; one shard vs the others; the write side vs the read side.
- Examples:
  - *Data must be validated strictly (safety) and must not be (speed)* → strictly at the boundary, trusted inside.
  - *The page must be server-rendered (first paint) and must be client-rendered (interactivity)* → server for the shell, client for the islands.
- Principles: 1, 2, 3, 4, 7, 13, 17, 24, 26, 30.

## 2. Separation in time — во времени

P at one moment, not-P at another.

- **When exactly is P needed?** Before, during or after the operating time? Once or every time? At the start, at a transition, on demand?
- Software: build time vs run time; deploy vs request; first request vs later ones; peak vs idle; before commit vs after; while a user waits vs in the background.
- Examples:
  - *Logs must be verbose (to debug a failure) and must be absent (cost)* → verbose in memory all the time, written only when a failure happens (flight recorder).
  - *The migration must be online (no downtime) and must be one step (simplicity)* → slow copy online, then a one-step switch (#21).
- Principles: 9, 10, 11, 15, 16, 19, 20, 21, 34, 36.

## 3. Separation on condition — по условию

P under one condition, not-P under another: a property that depends on the input, the state, the user, the load.

- **For whom or for what is P needed?** Which inputs, states, users, loads, sizes need P? Can X *react* to that condition by itself?
- Software: per-tenant, per-size, per-content-type, per-state behaviour; adaptive mechanisms that change with load; content-addressing (the condition is the content itself).
- Examples:
  - *The cache must be kept forever (speed) and must be dropped at once (freshness)* → keyed by content hash: for unchanged content it is forever, changed content is simply a different key. The condition is the content.
  - *The API must be strict (old clients safe) and must change (new clients)* → behaviour depends on the declared version.
- Principles: 3, 15, 23, 32, 35, 37, 38, 40.
- **Watch:** a condition that a *human* sets by hand (a flag per customer) is often a compromise in disguise. Prefer a condition the system can observe.

## 4. Separation between system levels — между системой и её частями

The whole has P and its parts have not-P, or the reverse. Also: move the conflict to the supersystem or to a subsystem.

- **At which level is P needed?** Must every part be P, or only the whole? Must the whole be P, or would its parts be enough?
- Forms:
  - **Whole P, parts not-P.** A system that is reliable out of unreliable parts (replication); consistent out of independently-written parts (CRDT, log); flexible out of rigid parts (composition of small fixed functions).
  - **Whole not-P, parts P.** Each module is strict and small; the system is loose.
  - **Bi- and poly-systems.** Two copies with opposite properties working together (a fast cache and a slow source; a primary and a shadow).
  - **Anti-system.** Add the opposite of X next to X (a compensating transaction, a counter-process).
  - **Move to the supersystem.** Let the platform, the environment or the user carry one of the demands (browser cache, CDN, database constraint, OS).
  - **Move to the micro level.** Resolve it inside the representation: data format, encoding, bit layout, type.
- Principles: 1, 5, 6, 12, 22, 25, 27, 28, 33, 40.

---

## Beyond separation

When no separation opens:

- **Satisfy both through a transition state.** X is P and not-P at once in a mixed state — a "half-open" circuit breaker, a "draining" node, a "shadow" mode that runs but does not decide.
- **Remove the need.** Ask what P is *for*. If the function behind it can be delivered another way, the demand for P disappears with no separation at all. This is the strongest result and the one most often missed.
- **Change the element.** The conflict may sit on the wrong X. Re-state the PC on a neighbouring element (the key instead of the cache; the message instead of the queue; the request instead of the server).
- Still nothing: `ariz.md` part 4 (mobilising resources) and part 6 (changing the problem), then `imagination.md`.

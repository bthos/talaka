# Resources — what is already there

Resources (вещественно-полевые ресурсы, ВПР) are what is already in or around the system and free or cheap to use. TRIZ solutions are strong when they use a resource that is already there instead of adding a part: ideality grows because function goes up while cost does not.

**List them before any concept.** Once you have an idea, you stop seeing what doesn't fit it. Write the inventory first, then use it as a menu in step 6.

## Where to look — in this order

1. **The operating zone** — the exact place and moment of the conflict. Resources here are the best: the solution can act exactly where it is needed.
2. **The rest of the system** — other components, their data and their idle capacity.
3. **The supersystem** — the platform, runtime, OS, browser, database, network, CDN, CI, the team, the user, other systems around it.
4. **Outside** — cheap things you would have to bring in. Last resort: each one lowers ideality.

## What to look for

| Kind | Classic TRIZ | In software and the systems around it |
|---|---|---|
| **Substance** | the materials present | data already stored, already fetched, already in the request; identifiers, timestamps, checksums, sizes, headers; previous responses; the content itself (it can be its own key) |
| **Field / energy** | forces and fields present | events and signals already emitted (commits, deploys, logins, errors, cache misses, heartbeats); CPU, memory, I/O and network capacity that is idle; the user's own action (a keystroke, a scroll, a hover) |
| **Space** | free space, voids, surfaces | unused fields and headers, padding, reserved bits, unused ranges of an ID space, free slots in a protocol, the other side of an interface, the client's machine |
| **Time** | pauses, preliminary and after time | idle periods, the time while the user reads or types, build time, deploy time, the time before the first request, the gap between pulses of a periodic job, the time a request already spends waiting |
| **Information** | signals and data about the system | logs, metrics, traces, history (git, audit logs, previous runs), error messages, the distribution of real inputs, what users actually do |
| **Function** | parts that can do one more job | components that can carry one more role (#6): a health check that warms, a test that documents, a log that audits, an index that orders |
| **System** | the supersystem and neighbours | platform features nobody uses yet (database constraints, HTTP caching semantics, OS facilities, browser APIs), a library already in the dependency tree, a team's existing convention |
| **The harm itself** | the harmful factor | the error, the duplicate, the delay, the bot traffic, the conflict — can it carry information or do work (#22)? |

## Derived resources

When the free resources are not enough, change them a little:

- **Combine** two resources (a timestamp + a user id = a natural idempotency key).
- **Change their form** (a log line → a metric; a request → an event; a value → its hash).
- **Change their timing** (compute it earlier; keep it longer; discard it sooner).
- **Use a void** — the absence of something as a resource: a missing value as a signal, an empty slot as a lock, the absence of a response as a timeout.
- **Use a copy** — a replica, a snapshot, a shadow.

## Questions that find resources

- What does this component already know at the moment of the conflict that we are not using?
- What is computed and thrown away nearby?
- What sits idle while the conflict happens?
- What does the platform under us already do, if we only asked it?
- What does the user already do anyway, that could carry this?
- Can the harmful thing be measured, reused, or turned against itself?

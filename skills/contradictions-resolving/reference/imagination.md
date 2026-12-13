# Operators against psychological inertia

Psychological inertia (психологическая инерция) is the pull of the familiar: the words of the problem, the usual solution, the shape the system has now. For a language model it is stronger, not weaker — the most probable continuation *is* the familiar answer. These operators deliberately produce improbable views. Use one the moment your concepts start to look alike, or the problem refuses to move.

---

## Remove the jargon first

The problem's own terms carry the old solution inside them: "cache", "retry", "queue", "migration" each bring a whole design along. Restate the problem with those words replaced by plain descriptions of what happens: not "invalidate the cache" but "stop showing the copy made before the change". Then look again — the plain statement often has a solution the term hid.

## Size-Time-Cost operator (РВС, оператор «размер–время–стоимость»)

Push each dimension of the problem to zero and to infinity, one at a time, and solve the problem in that extreme world. Then carry what you learned back.

| Dimension | → 0 | → ∞ |
|---|---|---|
| **Size** (data, users, records, payload, team) | one user, one record, one byte — what becomes trivial? | a billion — what is the only thing that still works? |
| **Time** (to respond, to run, to ship, between events) | the answer is needed instantly — what must already exist? | there is a year to answer — what would you compute in advance? |
| **Cost** (compute, money, effort) | it must be free — what resource already does it? | money is no object — what would you build, and which part of that is actually needed? |

The extreme answers are rarely the solution; the *mechanism* that makes them work usually is.

## Smart little people (ММЧ, метод моделирования маленькими человечками)

Model the operating zone as a crowd of tiny intelligent people. Each part of the conflict is a group of them; they can do anything people can — hold hands, step aside, change their mind, pass notes.

1. Draw (in text) the operating zone as it is now, with the people in it doing what the parts do, including the harm.
2. Draw it as it should be: what must the people do so that the useful action happens and the harm doesn't?
3. Translate their behaviour back into a mechanism: who holds which data, who signals whom, who steps aside when.

Example: *requests arrive in bursts and the database falls over.* Little people at the door (requests) push in all at once. What should they do? Line up; the ones asking the same question elect one to ask and the others wait for the answer (request coalescing, #5); the ones whose question was answered a second ago take the answer from the board on the wall (a short-lived cache, #10). Each behaviour is a mechanism.

Why it works: it removes the rigid shapes of the real parts ("a cache is a key-value store") and leaves only behaviour.

## Nine windows (системный оператор, «девять экранов»)

Look at the problem on two axes: **system level** (subsystem — system — supersystem) and **time** (past — present — future). Fill a 3×3 grid:

|  | Past (before) | Present (during) | Future (after) |
|---|---|---|---|
| **Supersystem** (platform, team, users, environment) | | | |
| **System** (the thing in question) | | | |
| **Subsystem** (its parts, data, fields) | | | |

For each cell: what is there, what resources it holds, and could the problem be solved *in that cell* instead of in the centre? Most fixes happen in the centre cell. Solutions in the past column (prepare in advance), the supersystem row (let the platform do it) and the subsystem row (change the data, not the service) are where the inventive ones hide. Add the **anti-system** as a tenth view when useful: what does the opposite of this system look like?

## Goldfish (метод «золотой рыбки»)

For an idea that looks impossible ("the cache knows the data changed without being told"):

1. Split it into the **real** part and the **fantastic** part.
2. Ask why the fantastic part is impossible.
3. Find what conditions *would* make it possible, using the resources.
4. Repeat on what remains fantastic.

It turns "impossible" from a stop into a list of conditions to meet.

## Focal object and random input

When everything has been tried: take an unrelated system (a library, an immune system, a restaurant kitchen, a postal service) and ask how it solves *the same contradiction*. A kitchen must start many dishes at once and finish each on time — what does it do (mise en place = #10; a pass where dishes wait = #24)? Use sparingly: it gives new angles, but they still have to go through the PC check.

---

## Subversion analysis (anti-TRIZ, «обращённая задача»)

The `subvert` mode. Instead of *"how could this fail?"* (which finds the failures you already imagined), ask *"how would I **make** it fail?"* — an inventive problem with failure as the goal. You get failure modes that ordinary review misses, because inventing is a stronger search than checking.

1. **Invert the goal.** "Users must never see another tenant's data" → "Design a way for a user to see another tenant's data."
2. **Solve the inverted problem with TRIZ.** Use resources (what does the system already offer an attacker or an accident?), separations (when, where, under which condition would the protection not hold?), and the principles as attack directions (#13 the other way round: what if the caller is the server? #21 skipping: what happens in the moment between two steps? #36 at the transition: during deploy, failover, migration?).
3. **Check each "attack" against reality.** Can the resources it needs actually be present? List the ones that can, with how.
4. **Invert back.** Each feasible failure becomes a requirement, a test, or a contradiction for the normal loop ("isolation must be checked on every query and must cost nothing" → a PC to resolve).

Output: a ranked list of *feasible* failure scenarios, each with the resources it uses and where to block it. This is a good input for `/architecture-planning` (tests to write) and for `@yaga` (hypotheses for a bug that "cannot happen").

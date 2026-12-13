# ARIZ — the full algorithm, adapted

ARIZ (алгоритм решения изобретательских задач) is Altshuller's step-by-step program for problems that the quick loop does not crack. This is ARIZ-85V, the last version he edited, kept in its nine parts and shortened, with software readings. Use it in `full` mode. It is long on purpose: each part removes one more way of getting stuck.

The quick loop in `SKILL.md` is a compressed version of parts 1–3 and 5. In `full` mode, do every part in order and write each step's result in the worksheet under *ARIZ*.

---

## Part 1 — Analysis of the problem

The goal: move from a vague situation to a clear, small **model of the problem**.

**1.1 Mini-problem.** State it in this form: *"The system for <main function> includes <parts>. TC-1: … TC-2: … It is required, with minimal changes to the system, to <remove the harm / get the missing function>."* The words *minimal changes* matter: the mini-problem forbids redesign. Redesign (the maxi-problem) is the fallback, not the start.

**1.2 Conflicting pair.** Name the **product** (the thing being processed or changed: the request, the record, the message, the user's view) and the **tool** (the thing acting on it: the cache, the service, the validator). If the tool can be in two states, name both. Only these two are in the model; everything else is in the background.

**1.3 Graphical models of TC-1 and TC-2.** Sketch each as *tool → product* with the useful arrow and the harmful (or insufficient) arrow. A text sketch is enough.

**1.4 Choose one TC.** Pick the conflict that serves the **main function** best (usually the one where the main function is fully delivered and the side function suffers). Note which state of the tool it is.

**1.5 Intensify.** Push the conflict to the extreme: the tool's property to zero or infinity, the load to one request or a million, the time to zero or forever. *A conflict that survives the extreme is the real one; a solution that works at the extreme works everywhere.*

**1.6 Model of the problem.** Write: *the conflicting pair, the intensified conflict, and what the X-element must do* — "it is required to find an X-element which, keeping <useful action>, removes <harm>".

**1.7 Standards check.** Before going on, look at `standards.md`: the model may already match a standard. If it does, write the concept and go to part 7.

### Function analysis and trimming (helper for part 1)

When the system is unclear, build a function model first: every part, what it does to which other part (verb + object), and each function marked **useful / insufficient / excessive / harmful**. Then try **trimming** (свёртывание): remove a part and ask who performs its useful function now —

- the object of the function does it itself (#25 self-service), or
- another part already present takes it over (#6 universality), or
- the function is no longer needed once something else changes.

A trimmed system is closer to ideal: same function, fewer parts. Trimming often dissolves the problem before ARIZ proper starts.

## Part 2 — Analysis of the model

**2.1 Operating zone (ОЗ).** The smallest place where the conflict happens: which part of the code, which field, which step of the request.

**2.2 Operating time (ОВ).** T1 — the conflict itself; T2 — before it. Time before the conflict is a resource: something can be prepared there.

**2.3 Substance-field resources (ВПР).** Inventory per `resources.md`: in the operating zone, in the tool, in the product (the product is usually hard to change; say so), in the surroundings. Mark the cheap ones.

## Part 3 — IFR and physical contradiction

**3.1 IFR-1.** *The X-element, absolutely without complicating the system and without harmful effects, removes <harm> during the operating time in the operating zone, keeping <useful action>.*

**3.2 Intensified IFR.** Replace the X-element with a resource from 2.3: *"<this resource> itself, …"*. Try several resources, one per line.

**3.3 Macro-level PC.** *The operating zone during the operating time must be <P> to do <useful action>, and must be <not-P> to prevent <harm>.*

**3.4 Micro-level PC.** *In the operating zone there must be <particles / sub-parts / bits> that are <state A> to give P, and not be there (or be in state B) to give not-P.* In software, "particles" are the smaller units: fields, bits, entries, events, requests, tokens.

**3.5 IFR-2.** *The operating zone during the operating time must itself provide <P> and <not-P>.*

**3.6 Standards check again** with the PC in hand.

## Part 4 — Mobilising and using resources

Systematic ways to turn resources into a solution of the PC:

**4.1 Smart little people (ММЧ).** Draw the conflict as crowds of tiny agents: some must do A, some must do B. Let them rearrange themselves to satisfy both. Then translate their behaviour back into a mechanism. (`imagination.md` has the full method.)

**4.2 Step back from the IFR.** If the IFR is unreachable, describe what is *almost* the IFR and ask what tiny change would turn it into the IFR.

**4.3 Mixtures of resources.** Can a mix of the resources give the PC — part of the stream doing P, part not-P?

**4.4 Void.** Replace substance with emptiness: a mixture of a resource and its absence. (A sparse structure, a gap in a key range, a missing value used as a signal.)

**4.5 Derived resources.** Change the form of a resource (`resources.md` → *Derived resources*).

**4.6 Fields.** Introduce an interaction that acts at a distance instead of a direct link (#28): an event, a convention, a shared identifier.

**4.7 A field plus an additive that responds to it.** Add something tiny that reacts to an existing signal (a marker that changes on a condition; a flag set by an existing event).

## Part 5 — Using the information fund

**5.1 Standards.** Solve the PC with `standards.md`, now with the resources in hand.

**5.2 Analogue problems.** Recall problems with the same PC solved in another field (search memory first: `bash talaka/memory/tools/search.sh "contradiction"`). Software is full of re-solved contradictions: caching, consensus, version control and garbage collection all solve PCs.

**5.3 Separation methods.** `separation.md`, all four, then *Beyond separation*.

**5.4 Effects.** Known mechanisms that produce the property for free: data structures (a Bloom filter gives "absent" cheaply; a hash gives identity; a log gives order), protocols (HTTP caching semantics, idempotency, leases), platform behaviours (atomic rename, copy-on-write, database constraints).

## Part 6 — Changing or replacing the problem

If parts 1–5 found nothing:

**6.1** If the problem is solved technically, move to part 7. If not —
**6.2** check whether 1.1 is really several problems glued together; split them.
**6.3** re-pick the TC (1.4) — take the other one.
**6.4** return to the maxi-problem: change the supersystem, the product, or the requirement that produced the conflict. Ask the person who stated the problem whether the requirement is real.

## Part 7 — Analysing the solution

**7.1 Check the resources.** Does the solution use existing resources, or add new substances and parts? Can it use a resource instead of each new part?
**7.2 Preliminary assessment.** Does it deliver the main function of IFR-1? Does it remove the PC? Is it controllable? Does the system become simpler?
**7.3 Check for novelty** against what the project or the field already does (memory, `/research-briefing`).
**7.4 Secondary problems.** What new problems does it create — engineering, organisational, migration? Name each; a secondary problem that is a new contradiction gets its own round.

## Part 8 — Applying the answer

**8.1 The supersystem.** How must the surroundings change to fit the solution (deploy, monitoring, docs, other teams)?
**8.2 Other uses.** Where else in this project does the same contradiction appear? List them: the solution often applies there too.
**8.3 A general principle.** Phrase the solution as a principle that would solve other problems — this is what goes into memory.

## Part 9 — Analysing the solving process

**9.1** Compare the path you took with ARIZ: where did you deviate, and why?
**9.2** Compare the answer with `principles.md` and `standards.md`: which one was it? If none fits, the pattern is worth noting.
**9.3** One line for the worksheet's *Lessons*: what would have found this faster.

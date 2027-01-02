# Proving crash-consistency in SPARK: 8 patterns from the trenches

**Project:** SchildTCB FS v1 — an in-house copy-on-write filesystem with an A/B root.
**Status:** methodology note (clean methodology, nothing sensitive).
**Origin:** extracted from the FS v1 specification (crash-consistency axioms D1–D4).

> **Goal.** Prove in SPARK that after a power cut, mounting yields either the old or the
> new consistent state (crash-consistency, property P1). Model: a two-layer disk state
> (durable / volatile — a write-back cache), a copy-on-write tree, and an A/B root
> (two slots with generation and checksum). Below are 8 patterns we extracted while
> pushing the proof to `not-proved: 0`.

## Pattern 1. Frame axiom — a ghost procedure, not a function

A two-state frame axiom must not be declared as a **function** (`Post => Result = (X -> Y)`) —
`pragma Assert(Frame(...))` then forces you to **prove** the implication for each concrete
case. The right mechanism is a **ghost procedure** with `Pre = X` (agreement of the reachable
content), `Post = Y` (reachability unchanged), and a trusted (Off) body. A call yields the
fact `Y` **without** proving it — this is a seam, not a `pragma Assume`. The proof's choke
point is establishing the procedure's `Pre` («Flush + CoW ⟹ content agreement»): a purely
logical composition over quantifiers that SPARK handles tightly.

## Pattern 2. Concrete witness + strong Post

An uninterpreted ghost function (`Reachable`) inside a quantified guard drives the SMT
solver into a corner — shrinking `Block_Count` does not help. The fix is the disk-seam
pattern: give the abstraction a **concrete witness body** (for the tree, the trivial
`Reachable = {root}`) and a **strong Post** that mirrors the body
(`for all I => Reachable'Result(I) = (I = Root)`). Callers then see the concrete fact and
the chain proves structurally; the real implementation later replaces the witness and
re-proves the frame.

## Pattern 3. Strong Post mirrors the body (the inline chain)

A concrete witness only works if every concrete abstraction has a **Post that mirrors its
body** (`Reachable'Result(I) = (I = Root)`, `Slot_Tree_Root'Result = Tree_Block`,
`Decode_Tree_Root'Result = Tree_Block`). Otherwise gnatwhy3 sees a weak summary contract,
the inline chain `Root_Invariant → Reachable → Slot_Tree_Root → Decode` does not unfold,
and `Commit` fails to prove.

## Pattern 4. Frame as a theorem (congruence)

The frame axiom («`Reachable` depends only on the reachable content») turns from a trusted
ghost into a **theorem** once `Reachable` and the decoder (`Children_Of`) have strong Posts
showing their dependence on `Content(Root)`. Then
`Before.Content(R) = After.Content(R) ⟹ Reachable(Before,R) = Reachable(After,R)`
follows by congruence instead of drowning in the inline loop body.

## Pattern 5. Functional Union instead of a mutable merge (recursion)

The recursive `Reach_Up_To` (multi-level directories) proves with
`Subprogram_Variant (Decreases => Depth)` plus a `Result(Root)` loop invariant. But the
recursive **frame axiom** needs monotonicity («a child's reachable set ⊆ the parent's»),
and proving it via a **mutable merge loop** (`for I => if Sub(I) then Result(I) := True`)
hits a loop invariant «processed children ⊆ Result» that does not hold across the inner
loop. **Fix:** a functional `Union(A,B)(I) = A(I) or B(I)` instead of mutable accumulation —
monotonicity by definition. Plus a two-sided Post on `Reach_Up_To` («⊇» monotonicity and
«⊆» result ⊆ {Root}∪children) and `and then` (short-circuit) for `Depth - 1`, otherwise a
range check at `Depth=0`.

## Pattern 6. Drop the wrapper (direct call, not indirection)

Replacing the trusted ghost with the concrete tree (`Reachable = Reach_Up_To(·,·,Max_Depth)`,
`Frame = Frame_Up_To`) works, but one residual VC — the composition «Frame (Reachable
unchanged) + Valid unchanged ⟹ invariant unchanged» — does not derive in SMT because of the
indirection `wrapper → Reach_Up_To → recursive Post`. **Fix:** drop the wrapper
(`Reach_Up_To` directly inside `Root_Invariant`) and give `Root_Invariant` a strong Post in
terms of `All_Valid(Reachable(slot))` — the composition unfolds.

## Pattern 7. Frame vs liveness in Commit — two distinct arguments

`Commit` has two distinct arguments: (a) **frame** — «flushing data does not change the
reachability/validity of the live tree» (ghost lemma `Root_Invariant_Frame`, proved);
(b) **liveness** — «the new root is valid, its tree is valid» — which needs the format
property «the root slots (0,1) are not in the tree» (part of the format, like `D_max` /
block size, not an axiom). Without it `All_Valid(D)=True` does not carry through `Flush #2`.

## Pattern 8. SMT timeout on congruence → transport lemmas (NOT vacuity)

On the real model (`Block_Count=1024`) the inline congruence
`All_Valid(D1,R) = All_Valid(D2,R)` from `D1=D2` **times out** (prover reached time limit):
Why3 unfolds the strong `All_Valid` Post (quantifier × recursive `Reach_Up_To`) instead of
pure congruence — the same class that the solver brute-forced at 8 blocks but cannot at
1024. This is NOT [vacuity](../GLOSSARY.md) and NOT a logic failure — it is an SMT limit.
Fix: (1) `Flushed_Durable` as an **expression aggregate function**, not a loop with an
invariant; (2) **all** `All_Valid`/`Reach` transport only through **proved** ghost lemmas
whose Post is derived via the `Frame_Up_To` theorem (`All_Valid_Frame`,
`Not_Reachable_Frame`), not via inline congruence; (3) state snapshots (`Pre_Write`,
`Pre_Flush2`) plus explicit pointwise assertions «content/valid unchanged» — pointwise
congruence (record→component→array→element) is fast and does not unfold the recursion.
The `All_Valid_Congruence` lemma (Pre `D1=D2`) turned out unprovable for the same reason and
was replaced by `All_Valid_Frame`.

## Summary

The common thread: **the SMT solver drowns in quantifiers and recursion**, so the
crash-consistency proof is built as a chain of small proved lemmas (each a single
composition step), not one big inline chain. Concrete abstractions (concrete witness) plus
a strong Post mirroring the body give the solver the «hooks» it can grab; functional
(not mutable) combinators give monotonicity «for free». The proved↔trusted boundary stays
honest: a trusted ghost is a seam with an explicit Pre/Post, not a `pragma Assume`.

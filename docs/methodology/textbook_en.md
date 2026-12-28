# Schild TCB: A Field Guide to Walking a Minefield

> **COMMUNITY TEXTBOOK DRAFT**
>
> Moments from the engineering changelog, untangled through the code: from a vacuous contract to the dead gate

| | |
|---|---|
| **Source of moments** | docs/technical/CHANGELOG.md (v0.8.0-pre → v0.81) + the 2026-12-18/19 Pi 4 boot sessions (chapters 21–23) |
| **Material untangled from repository files** | commit `8d67ecc` (2026-11-20) |
| **Chapter format** | moment → code → why it happened → lesson for the community |
| **Prepared by** | Aleksandr Irganov (project author) |
| **Stack** | Ada/SPARK + seL4 + QEMU + real laptops |
| **Date** | November 21, 2026 |
| **Concept DOI (all versions)** | [10.5281/zenodo.24446686](https://doi.org/10.5281/zenodo.24446686) |
| **This release DOI (v1.0.0-textbook)** | [10.5281/zenodo.24446687](https://doi.org/10.5281/zenodo.24446687) |

---

## Contents

- [From the editor: why this collection exists and how to use it](#from-the-editor-why-this-collection-exists-and-how-to-use-it)
- [Chapter 1. The vacuous contract: a Post that passed every gate](#chapter-1-the-vacuous-contract-a-post-that-passed-every-gate)
- [Chapter 2. When the prover can't cope: unconstrained String and the constrained-type recipe](#chapter-2-when-the-prover-cant-cope-unconstrained-string-and-the-constrained-type-recipe)
- [Chapter 3. A proof that doesn't travel: Pre at an Off-caller](#chapter-3-a-proof-that-doesnt-travel-pre-at-an-off-caller)
- [Chapter 4. Proved ≠ works: stack alignment and the silent hang](#chapter-4-proved--works-stack-alignment-and-the-silent-hang)
- [Chapter 5. A capability-space slot map: one constants file instead of magic](#chapter-5-a-capability-space-slot-map-one-constants-file-instead-of-magic)
- [Chapter 6. A daemon with its own CSpace: closing the "Signal arbitrary notifications" vector](#chapter-6-a-daemon-with-its-own-cspace-closing-the-signal-arbitrary-notifications-vector)
- [Chapter 7. One shift: a null-cap in every heartbeat](#chapter-7-one-shift-a-null-cap-in-every-heartbeat)
- [Chapter 8. Fault injection out of production: the preprocessor as part of the gate](#chapter-8-fault-injection-out-of-production-the-preprocessor-as-part-of-the-gate)
- [Chapter 9. What the oracle doesn't catch: the echelon map from the case catalog](#chapter-9-what-the-oracle-doesnt-catch-the-echelon-map-from-the-case-catalog)
- [Chapter 10. The changelog as a genre: reading verified results](#chapter-10-the-changelog-as-a-genre-reading-verified-results)
- [Chapter 11. PID reuse: an identifier that returns too soon](#chapter-11-pid-reuse-an-identifier-that-returns-too-soon)
- [Chapter 12. Persist that silently fails: I/O outside the model](#chapter-12-persist-that-silently-fails-io-outside-the-model)
- [Chapter 13. Two build lists: the mechanical-drift class](#chapter-13-two-build-lists-the-mechanical-drift-class)
- [Chapter 14. Patches on a verified kernel: reviewed ≠ re-proven](#chapter-14-patches-on-a-verified-kernel-reviewed--re-proven)
- [Chapter 15. The dead gate: verifying the verifier](#chapter-15-the-dead-gate-verifying-the-verifier)
- [Chapter 16. The hardware remembers: a stale descriptor and the PHY that already worked](#chapter-16-the-hardware-remembers-a-stale-descriptor-and-the-phy-that-already-worked)
- [Chapter 17. The syscall-label shift: one kernel config, and the whole ABI moved by +1](#chapter-17-the-syscall-label-shift-one-kernel-config-and-the-whole-abi-moved-by-1)
- [Chapter 18. Proof-hostile loops: split reduce-On / loops-Off + KAT](#chapter-18-proof-hostile-loops-split-reduce-on--loops-off--kat)
- [Chapter 19. Works ≠ proved: the runtime-green inlay that broke the proof](#chapter-19-works--proved-the-runtime-green-inlay-that-broke-the-proof)
- [Chapter 20. QEMU ≠ hardware: the interrupt route the emulator accepts but the firmware never assigned](#chapter-20-qemu--hardware-the-interrupt-route-the-emulator-accepts-but-the-firmware-never-assigned)
- [Chapter 21. The UART that never became ready: mini-UART TX-idle and the one-line serial swap](#chapter-21-the-uart-that-never-became-ready-mini-uart-tx-idle-and-the-one-line-serial-swap)
- [Chapter 22. The silent timer export: one kernel flag, and the delay loop died as a cap fault](#chapter-22-the-silent-timer-export-one-kernel-flag-and-the-delay-loop-died-as-a-cap-fault)
- [Chapter 23. The silent label shift, reversed: assuming SMP and turning Mint into Move, Set into Clear](#chapter-23-the-silent-label-shift-reversed-assuming-smp-and-turning-mint-into-move-set-into-clear)
- [Chapter 24. The DMA window overwritten by the MLS rings](#chapter-24-the-dma-window-overwritten-by-the-mls-rings)
- [Chapter 25. Thirteen kilobytes of locals on a sixteen-kilobyte thread](#chapter-25-thirteen-kilobytes-of-locals-on-a-sixteen-kilobyte-thread)
- [Chapter 26. Trusted values that BIOS can shift](#chapter-26-trusted-values-that-bios-can-shift)
- [Chapter 27. A point fix that masked the class](#chapter-27-a-point-fix-that-masked-the-class)
- [Chapter 28. Correct evidence, wrong conclusion](#chapter-28-correct-evidence-wrong-conclusion)
- [Chapter 29. Prove the predicate, not just the function](#chapter-29-prove-the-predicate-not-just-the-function)
- [Chapter 30. Placement as data, not as constants](#chapter-30-placement-as-data-not-as-constants)
- [Chapter 31. Certification is a process, not a proof](#chapter-31-certification-is-a-process-not-a-proof)
- [Appendix A. The verified basis of this collection: where every number comes from](#appendix-a-the-verified-basis-of-this-collection-where-every-number-comes-from)
- [Appendix B. How to reproduce what you read](#appendix-b-how-to-reproduce-what-you-read)

---

## From the editor: why this collection exists and how to use it

Schild TCB is a research project: a trusted computing base built on the seL4 + SPARK pairing, developed by a single author paired with an AI agent and documented down to the smallest detail. The repository already has its own methodology and assurance case; this collection solves a different problem. The project's engineering changelog is a chronicle of roughly ninety verified moments, and some of them are things the embedded and high-reliability community is almost never shown live: a tautological contract that passed every gate; a proved cryptographic module that hangs because of stack alignment; a null-cap caused by a mis-encoded capability pointer.

Every chapter of this collection follows the same frame: a moment from the changelog (with version number and date), then the untangling through the repository's files — real code, a real comment, a real script gate — then an analysis of why it happened exactly the way it did, and finally the lesson: a generalized statement you can carry into any other project. Code in the chapters is quoted verbatim from the cloned repository's files (commit 8d67ecc), with paths given; long fragments are shortened with ellipses but never rewritten. The collection does not replace the project's documentation — it leads toward it, and each chapter ends by pointing at the repository document to read for the full context.

The order of chapters runs from contracts to the execution environment: first the "software" (chapters 1–3: vacuity, weak spots, prover limitations), then "hardware and structure" (chapters 4–5: alignment, the slot map), then "isolation and mechanisms" (chapters 6–8: own CSpace, CPtr encoding, fault-injection gating), then the methodological chapters (9–10: what the oracle doesn't catch, how to read a changelog) and the boundary cases where the oracle is powerless (chapters 11–15: PID reuse, the silent Persist, build-list drift, kernel patches, the dead gate), and the collection closes with the hardware series (chapters 16–23: the stale descriptor and PHY, the syscall-label shift, proof-hostile loops, QEMU ≠ hardware, the UART selection, the timer export, the label shift reversed). All the quantitative numbers come from the project's canonical metrics (`obj/proof/metrics.json`), generated with an explicit commit marker:

<!-- METRICS:START (generated by scripts/generate_metrics.py — do not edit) -->
**SPARK metrics** (commit `0ee9fe7`, 2026-12-27): **220 swept** · **210 in proof** (156 proved · 54 skipped · 0 no-output) · **10 scaffold excluded** · **0 unproved VCs**.
**Tier A**: **121 subprograms On / 299 total** (178 Off — trusted seams: syscall shim, drivers).

Accounting: `swept` = all modules; `in_proof` = `swept` − `scaffold_excluded`; `proved + skipped + no_output + not_proved` = `in_proof`. Source: `obj/proof/metrics.json`.
<!-- METRICS:END -->

![Fig. 1. The canonical module ledger: 132 proved / 48 Off bodies / 8 scaffolds (metrics.json)](textbook_assets/chart_tiers_en.png)

*Fig. 1. The canonical module ledger: 132 proved / 48 Off bodies / 8 scaffolds (metrics.json)*

---

## Chapter 1. The vacuous contract: a Post that passed every gate

The changelog moment is dated November 1, 2026 (W11.1). The wording is maximally honest: "vacuous Post (passed all gates)". The module in question is `schild_audit_chainer` — a link in the audit chain whose outward appearance was perfect: `SPARK_Mode => On`, Level 4, all verification conditions proved. The problem is that what was proved was an empty statement: the postcondition of the `Is_Chain_Valid` function in the old version was the constant `True`, i.e. a tautology. The oracle honestly proved the tautology and could not complain: gnatprove checks that the body implements the contract, but it does not check that the contract demands anything.

Let's untangle it through the file. The module's current specification, `src/schild_core/src/03_crypto/schild_audit_chainer.ads`, already carries the fixed version of the contract, and next to it a comment written by the author during the fix: the contract does not pretend to be cryptography (the XOR fold is a stand-in for a real hash function), but it proves the chaining property itself.

> `src/schild_core/src/03_crypto/schild_audit_chainer.ads`, lines 25–39

```ada
procedure Link_Audit_Record
  (Previous_Hash : in     Hash_Digest_Type;
   Record_Payload : in     Hash_Digest_Type;
   Current_Hash  : in out Hash_Digest_Type;
   Passport      :    out Blockchain_Passport_Record;
   Success       :    out Boolean)
with
  Post => Success
          and Passport.Is_Chain_Valid
          and Passport.Block_Sequence_Id = 1
          and (for all I in Current_Hash'Range =>
                 Current_Hash (I) = (Previous_Hash (I) xor Record_Payload (I)));
```

Mentally compare it with the old version: `Post => True`. The difference is not stylistic. The new contract fixes the dependency of every link on its predecessor and on the payload: change any record — and every subsequent link changes. That is precisely the tamper-evidence property from the threat model (asset A4), written as a single quantifier line. The comment in the specification also voices the boundaries: the XOR fold is a stand-in, the real SHA-256 lives in `Schild_HMAC_SHA256` with an Off body validated against known answers (KAT); the link is not yet wired into the live audit path. The honesty of the listed caveats is part of the finding: the contract became meaningful exactly when it stopped claiming more than it proves.

How the project catches this now: contract review is the only echelon that can see a tautology, so the pre-commit gate `forbidden_check.sh` has a dedicated rule forbidding a `Post => True` line in the diff. This is a rare example of a gate guarding not execution but meaning: it will not let a tautology slip back into the codebase unnoticed.

> `src/schild_core/scripts/forbidden_check.sh`, fragment of rule H2

```bash
H2=$(echo "$DIFF" | grep -E '^\+[[:space:]]*Post[[:space:]]*=>[[:space:]]*\(?(True)?' || true)
if [ -n "$H2" ]; then
  echo "FORBIDDEN: Post => True (vacuous contract)"
  FAIL=1
fi
```

> **Lesson.** "not-proved: 0" says nothing about whether contracts are meaningful. A tautological Post is the one class of vacuity the prover skips by construction; review and a literal ban in a gate are what must catch it. When designing contracts, ask not "can this be proved?" but "what does it forbid a false body from doing?"

---

## Chapter 2. When the prover can't cope: unconstrained String and the constrained-type recipe

A moment from the same W11 wave (November 1): the HTTP parser resisted proof, and gnat2why "exploded" on loops over an unconstrained `String`. The index of such a type is `Positive`, i.e. 1..2³¹, and the prover has to consider an abyss of cases. The changelog entry is tagged as gotcha §4.5, and the solution took shape as a separate package `schild_http_core`, which today stands in the repository as the model of "how to extract an external-input parser into a provable core".

The recipe reads right off the top of the file: instead of unconstrained types, constrained subtypes of fixed width, with the length passed as an explicit parameter.

> `src/schild_core/src/04_userland/schild_http_core.ads`, lines 11–34

```ada
package Schild_Http_Core with SPARK_Mode => On is

   Max_Path_Len : constant := 24;
   subtype Path_String is String (1 .. Max_Path_Len);

   Max_Request_Len : constant := 1024;
   subtype Request_Buffer is Schild_Net_Types.Byte_Array (0 .. Max_Request_Len - 1);

   Max_Pattern_Len : constant := 12;
   subtype Pattern is String (1 .. Max_Pattern_Len);

   function Str_Match
     (B : Request_Buffer; Request_Len : Integer; P : Pattern; P_Len : Integer)
     return Boolean
     with Pre => Request_Len in 0 .. Max_Request_Len
                 and P_Len in 0 .. Max_Pattern_Len;
```

Notice how the contract shrinks after the type change: preconditions turn into uniform range-membership checks — `Request_Len` within the buffer bounds, `P_Len` within the pattern bounds. The body does not get more complicated: the loops are the same, but the index is already bounded by 0..1023 and 1..12 instead of billions. In the project's technique this is documented in `SPARK_PROOF_TECHNIQUES.md` as "prover limitation, SOLVED W11.3": the same section lists other constructs of this nature — the unconstrained `Byte_Array` and loops over `String` — with the conclusion: constrained types plus an explicit length parameter. A corollary for the community: the extraction pattern should be applied not to the whole program but to the boundary. The parser is the attacker's entry point (threat T1), so that is what gets extracted into an On package; the server wrapper stays Off and only owes a runtime guard before the call (chapter 3 covers this).

One more stone from the same day: the `Write_U32_Dec` function, which wrote a decimal number right-to-left. The bug "V = 0 emitted nothing" (a Content-Length of pure spaces) was found during the extraction, and in the new version the empty case is gone by construction: the digit count is returned by a separate function with an honest range postcondition, and the write loop iterates exactly that many positions.

> `src/schild_core/src/04_userland/schild_http_core.ads`, lines 40–50; `.adb`, lines 88–100

```ada
function Digit_Count (V : Unsigned_32) return Integer
  with Post => Digit_Count'Result in 1 .. 10;

procedure Write_U32_Dec
  (B : out Byte_Array; Idx : in out Integer; V : Unsigned_32)
  with Pre  => Idx in B'First .. B'Last
               and then Idx + Digit_Count (V) - 1 <= B'Last,
       Post => Idx = Idx'Old + Digit_Count (V),
       Relaxed_Initialization => B;
-- body: for K in 0 .. D - 1 loop
        B (Idx + D - 1 - K) := 48 + Unsigned_8 (Val rem 10); Val := Val / 10;
```

> **Lesson.** If the prover "hangs" on a string loop — don't wait for it: narrow the type (fixed width, index from 0) and pass the length as a parameter. The contracts then simplify down to range checks. Extract into the provable core only the boundary that faces external input; leave the rest Off with explicit guards.

---

## Chapter 3. A proof that doesn't travel: Pre at an Off-caller

The third moment from the same wave (case C23 in the methodology catalog). SPARK proves a call correct when the precondition holds, but if the calling code is marked `SPARK_Mode => Off`, the precondition is not checked at the call site — the proof does not extend to an Off-caller. In the project this happened with the HTTP handler: an On-parser with an honest `Pre` (path 5..1024) was called from an Off server where no guard stood. The proof was green; the call would lawfully corrupt memory on a short or overlong request.

The mechanism deserves to be seen in code. Below is the call site of a provable function from Off code, with the guard added after the finding. Note the asymmetry of responsibility: the On core declares the Pre; the Off wrapper owes a check of it before the call.

> `src/schild_core/src/04_userland/schild_http_server.adb`, guard fragment before the core call

```ada
-- The Off-caller must check the On-core's Pre before calling:
if Request'Length < 5 then
   -- 404: request too short, Extract_Path'Pre violated
   Success := False; return;
elsif Request'Length > 1024 then
   -- 414: too long, Write_U32_Dec'Pre and the core's buffers are sized for 1024
   Success := False; return;
end if;
-- only now the call to schild_http_core.Extract_Path / Write_U32_Dec
```

In changelog W11.2 the same wave found a symmetric case in the network parsers: `Parse_Arp` and `Parse_Ipv4` gained defensive early exits, because the (Off) dispatcher slices the frame by a computed length, and a runt of 14–33 bytes reached a parser whose length Pre nobody had checked. Today the bodies carry explicit thresholds — a full ARP datagram is never shorter than 28 bytes, an IPv4 header than 20:

> `schild_arp_handler.adb`, line 31; `schild_ipv4_handler.adb`, line 33

```ada
if Raw'Length < 28 then return; end if;  -- ARP: full datagram >= 28 bytes
if Raw'Length < 20 then return; end if;  -- IPv4: header >= 20 bytes
```

> **Lesson.** Any Off-caller invoking On code with a Pre is a place where the proof breaks off. The rule: before calling an On core, Off code must duplicate the precondition as a runtime guard (or call through a checking wrapper). Keep a map of such call sites and review it on par with the contracts.

---

## Chapter 4. Proved ≠ works: stack alignment and the silent hang

The moment is dated November 7 (v0.34, case H61). HMAC-SHA256 in the FS daemon was proved and validated against test vectors, yet the daemon silently hung on its first call. The cause turned out to be in the execution environment: the thread's stack was offset by 8 bytes (eight bytes of the liveness flag precede the eight-kilobyte stack, so the stack top is congruent to 8 modulo 16), while the crypto core uses the aligned SSE instructions `movaps`/`movdqa`, which raise #GP on an unaligned address. No gate sees this: the formal model contains no notion of alignment, tests can't see a silent hang, and the laptop has no serial port.

The fix is one line of assembly in the daemon's startup code, and it still stands in the file:

> `src/schild_core/tools/sel4/src/fs_daemon.S`, lines 7 and 12

```asm
andq    $-16, %rsp   # align the stack top to 16 bytes before any SSE
.align 16               # and keep the stack block itself aligned
```

Why the community should read this chapter: it is the purest specimen of an error class that neither proof nor markers catch, and which looks "impossible" to an author who has just received a green proof. Out of this case the project grew a three-echelon practice for the execution environment: progress markers in `run_tests.sh` (their absence localizes the hang), binary search over the stage, and the rule "a proved module must have a deliberately designed entry point into the environment". And here is how the human actually searched: not from the prover, but from the markers — which one printed last before the silence.

A bonus from the same release — a parallel case of the same class: the silent TX DMA failure. An HTTP response longer than 64 bytes was read by the device as garbage, because the cache flush covered only the first cache line (`clflush` is per-line), and DMA read the remaining lines as stale. The cure is a flush loop over the whole buffer in 64-byte steps. The class is the same: proved logic and unproved environment (cache, alignment, timing) are different worlds.

> **Lesson.** The oracle proves the logic inside the model; the execution environment (alignment, DMA cache coherence, timing) is invisible to it. For hangs that don't diagnose themselves, keep: stage markers, the "last one printed" as the binary-search pivot, and explicit entry contracts into the environment (stack alignment in every thread's startup code).

---

## Chapter 5. A capability-space slot map: one constants file instead of magic

A moment from October 4 (the "8 KiB boot-info frame + 500 untyped caps" entry), continued in H112 (v0.55, November 20). On a machine with 32 GB of RAM, the boot region of untyped descriptors stretched to ~577 slots, the root task's fixed slots landed inside a foreign region, and the kernel started refusing with "Slot non-empty". The project's reaction was not to fudge numbers but an architectural move: the entire slot map is declared in one place as constants from a common `Slot_Base = 4096`, above the maximal boot region, and the script `check_slot_layout.sh` verifies offset uniqueness at build time.

Reading the map. The seam specification `schild_sel4_syscall.ads` opens with the justification: the boot untyped-caps region ends around slot ~577, all dynamic objects are placed from `Slot_Base = 4096`, so collisions are impossible under any memory fragmentation:

> `src/schild_core/tools/sel4/src/schild_sel4_syscall.ads`, lines 28–60 (abridged)

```ada
Slot_Base : constant Cap_Ref := 4096;

MLS_EP_Slot         : constant Cap_Ref := Slot_Base + 0;   -- 4096
MLS_Fault_Slot      : constant Cap_Ref := Slot_Base + 1;
...
-- Every line: a name, an offset from the base, the decimal absolute number in a comment.
-- Dynamic objects (endpoints, TCBs, frames, VSpaces) live only >= Slot_Base,
-- so they never collide with the untyped region, however fragmented the memory.
```

The second layer of defense is the checker. It greps every `Slot_Base + N` record in the specification, finds duplicate offsets, and fails the build if any appear; daemon windows (image/mint) are printed for manual non-overlap review. This is that rare case where a ten-line script closes an entire class of placement errors that is otherwise caught only by a hung boot.

> `src/schild_core/scripts/check_slot_layout.sh`, lines 17–24

```bash
dups=$(grep -oE 'Slot_Base \+ [0-9]+' "$ADS" | awk '{print $3}' | sort | uniq -d)
if [ -n "$dups" ]; then
  echo "FAIL: duplicate slot offsets:"; echo "$dups" | sed 's/^/  +/'
  exit 1
fi
echo "PASS: no duplicate static slot offsets"
```

The key idea for the community: the map lives in data, not in code — a constants file of the specification is read by machines (the checker), by humans (window review), and by history (comments record past collisions with slot numbers and causes — see the `MLS_Image_Frame_Base` lines, where moving the base from +90 to +55 is explained by an exact mint-window calculation). When a boot fails in May with "Slot #4352 non-empty", you open one file and find the whole genealogy. And the "two names, one slot" class of error is caught before boot, by grep.

> **Lesson.** Keep static resources (slots, ports, addresses) in one constants file with boundary justifications and a history of moves, and back it with a machine uniqueness checker. A magic number in code is a future "Slot non-empty" that will only ever be caught by a hang.

---

## Chapter 6. A daemon with its own CSpace: closing the "Signal arbitrary notifications" vector

The moment is v0.55, November 20 (H112). The MLS and Config daemons ran in the root CNode — that is, they held capability rights in the root task's space. The threat statement in the spec is lethal in its simplicity: a compromised daemon could Signal `IRQ_Ntfn`, `Timeout_EP`, or `Root_Fault_EP` in the root CSpace — that is, manipulate the timers and fault handling of the very task that is obligated to restart it. The cure: a dedicated 4-radix CNode per daemon with a strictly minimal set of rights, and the fault handler moved to the daemon's own space.

> `src/schild_core/tools/sel4/src/schild_sel4_syscall.ads`, lines 78–82

```ada
-- H112: own CSpace for MLS/Config (was root CNode=2). A compromised
-- MLS/Config could Signal IRQ_Ntfn/Timeout_EP/Root_Fault_EP in the root
-- CSpace; the own CNode holds only the minimal caps.
MLS_CSpace_Slot     : constant Cap_Ref := Slot_Base + 32;  -- 4128
Config_CSpace_Slot  : constant Cap_Ref := Slot_Base + 33;  -- 4129
```

The moment's value is not the fact that rights were separated (for seL4 that is the alphabet) but three things around it. First: the threat is stated in a comment on the constant, so document and code physically coincide — which dissolves the eternal "the doc said one thing, the code does another" problem. Second: the minimality of the set is explicit — only the endpoint, reply, and ping notification; everything not listed does not exist. Third: the change landed without rewriting the daemons — only the mounting point of their rights changed, which is what makes this class of fix cheap once the slot map (chapter 5) is already kept as data.

For a textbook, this is the chapter saying that isolation is not the property "runs separately" but the property "cannot". While the daemon ran in the root CNode, it was a separate thread in a separate VSpace — by every outward sign "isolated" — yet it held rights that let it shoot at its parent's notifications. The review question for any seL4 build: "which objects can this daemon touch through its CSpace?" — and if the answer is longer than three slots, that is already a question for the author.

> **Lesson.** Isolation on seL4 is the minimality of the CSpace, not the separateness of the process. State the threat in a comment on the constant, enumerate the minimal right set explicitly, and move daemons onto their own spaces with one motion of the slot map.

---

## Chapter 7. One shift: a null-cap in every heartbeat

Also from v0.55: a bugfix with no residual number but with perfect didactics. Four C daemons send the heartbeat ping notification via a `signal(2)` call — an integer first argument. But the daemon's own CNode is 4-radix: the slot index is extracted from the capability word as `capptr >> (wordBits − radix)` = `capptr >> 60`, so slot 2 must be passed as `2ULL << 60`. The daemons passed the raw two; the kernel decoded it as slot 0 (2 >> 60 = 0), and slot 0 is a null cap. The result: on every heartbeat the kernel answered "Attempted to invoke a null cap", and the heartbeat did not work at all — in an outwardly green system.

> `src/schild_core/tools/sel4/src/mls_server.c`, line 55 (the same line in config_daemon.c, fs_daemon.c, netserver.c)

```c
schild_sel4_signal((2ULL << 60));  /* own-CSpace CPtr = index<<60 (slot 2 = ping ntfn) */
```

The moment is valuable not for the bug (capability-pointer encoding is an ordinary trap) but for how it was found and closed. The symptom was soft (a "null cap #2" line in the log on every ping), the fix is one line in four files — but with a comment that forever binds the magic number to the radix semantics: "index<<60". Before this, the same places held "raw" 1/2/3 — meaning the bug lived in the class "magic constants with no justification", and it vanished together with the class.

A second layer: even after the fix the heartbeat would have stayed brittle had it not been tested. The ping marker is now part of the mandatory set in `run_tests.sh` (chapter 9 explains why markers are a separate echelon). And a third layer, the didactic one: CPtr encoding is the place where an "ordinary C integer" and a "seL4 capability word" live in the same expression. The compiler does not distinguish their types; only the comment and the convention do. If your code carries integers that are really encoded CPtrs, get yourself a wrapper function or macro whose name says so.

> **Lesson.** An integer argument that is really a capability word must be encoded in one place, with a comment on the radix. The standing review question for seL4 code: "where does this number come from, and what does the kernel decode out of it?" Raw slots in arguments are the eggs of future null-caps.

---

## Chapter 8. Fault injection out of production: the preprocessor as part of the gate

The moment is v0.56, November 20 (M20). The daemons carried fault-injection code: op=98/op=99, under which a daemon deliberately wrote to an unmapped page or spun in a loop — for the isolation and timeout-recovery tests. The code was needed by tests and dangerous in production: a shot in the foot hidden behind a protocol constant. The solution: wrap every injection in `#ifdef SCHILD_SELFTEST` and make the macro's absence the default state — `build.sh` builds production with `SCHILD_SELFTEST=0`, `run_tests.sh` and CI set `=1`. The control is not trust in a comment but objdump: in the production binary the `0xDEADBEEF`/`0xFFFFF000` markers must be physically absent.

> `src/schild_core/tools/sel4/src/mls_server.c`, lines 77–92 (abridged); `build.sh`, line 165

```c
#ifdef SCHILD_SELFTEST
  if (op == 99) {
    /* Crash-containment test: reply first, then fault on unmapped
     * 0xFFFFF000 so seL4 delivers a #PF to the MLS fault endpoint. */
    result = 0;
    ...
  }
#endif

# build.sh (production default):
SCHILD_SELFTEST="${SCHILD_SELFTEST:-0}" bash tools/sel4/build_rt.sh
```

What makes the moment teachable. First: the feature flag here is not a configuration option but part of the verification model; "injection code absent from the binary" is a checkable property, checked by a dedicated stage (objdump in a gate), not by an assertion in documentation. Second: the gating is two-sided — the Ada injection driver in the root task is gated by `schild_selftest_enabled()`, which is only honored at the root task, so even a flag turned on by tests does not give daemons an injection without the parent's consent. Third: the tests do not weaken — all 24 `run_tests` markers still demand the injection branches, only now those branches physically live in a separate build.

The general principle to carry away: any "test-only" behavior must be mechanically removable and mechanically checkable as removed. Otherwise one day a tired builder will leave the daemon's self-destruction weapon in the production image, and no gate will notice.

> **Lesson.** Keep test doors (fault injection, debug operations) behind a preprocessor flag, off by default, with an objdump check of absence in production. An "induced fault" in a production binary is not a testing instrument; it is a mine.

---

## Chapter 9. What the oracle doesn't catch: the echelon map from the case catalog

This chapter gathers the conclusion of all the previous ones into a single table. In the project it lives in `docs/methodology/cases.md` as the "common pattern" — seven cases, each with "catches / does not catch" columns. We reproduce the table compactly, cross-checked against the gate code, and add an eighth row — the dead-gate incident of November 2026 (since added to the catalog as case 8; at the time of the audit this was our recommendation to the author).

**Table 1.** Error class → who catches it (per cases.md + the 2026-11-19 incident)

| Error class | Caught by | Not caught by (does the prover see it?) |
|---|---|---|
| Memory safety, ranges, overflow | gnatprove Level 4 | — (inside the model) |
| Vacuous Post (tautology) | Review; the ban in forbidden_check.sh | gnatprove |
| Pre at an Off-caller | Runtime guard at the call site | gnatprove |
| Stack alignment / execution environment | run_tests markers + binary search | gnatprove |
| Liveness / I/O readiness | Tests + markers | gnatprove |
| Build-list and number drift | check_build_lists.sh, check_metrics_consistency.sh | gnatprove |
| A patch on the proved seL4 kernel | Per-patch review + risk analysis | the upstream guarantee transfers only partially |
| A dead gate (a gate that cannot fail) | External audit of the scripts | a gate does not check itself |

*Source: docs/methodology/cases.md "Common pattern", extended with the November 19 incident row*

![Fig. 2. Layered defense: which gate gets which error class (per the cases.md catalog)](textbook_assets/chart_gates_en.png)

*Fig. 2. Layered defense: which gate gets which error class (per the cases.md catalog)*

The intellectual core of the chapter is the catalog's conclusion, quoted verbatim: "the oracle covers one axis (formal correctness inside the model); everything else is covered in echelons — review for vacuity, a runtime guard for Pre at Off, markers for the environment, scripts for drift; that is the architecture of the pipeline." For the community this table is a ready checklist: if your organization is buying a "formally verified" product, ask, row by row, which echelon catches that class at this particular vendor. If the answer is "the prover" all the way down — you are looking at a gap, not a guarantee.

The dead-gate incident deserves a separate explanation, both because it is the eighth row and because it is fresh. On November 19 it turned out that the `verify.sh` and `verify_private.sh` gates searched gnatprove's output for a "not proved" line that does not exist in it — and so could not fail, in principle. The irony of the moment: the gates themselves were created as an echelon of trust in the prover, and it was precisely the echelon that broke, not the prover. The defect was caught by an external audit of the scripts — the last echelon, "a human reads the checking system itself". The moral for the community: every gate must itself be checked for the ability to fail (fail-on-demand), at least occasionally, by deliberate corruption.

> **Lesson.** Build the pipeline as echelons over error classes, not as one "strong" tool. And audit the gates themselves: a gate that cannot fail is not a gate but decoration; test it by corruption the same way code is tested by injection.

---

## Chapter 10. The changelog as a genre: reading verified results

This whole collection was built on reading one file — `docs/technical/CHANGELOG.md` — and the final chapter is about the genre itself. The file's header sets the rule: "this changelog records verified results only"; entries marked pending or target count as unvalidated. That turns the changelog from a diary into a source of facts: every entry carries a date, a version number, a validation line (which gates, with what result), and a change list with file names and exact slots/numbers. This is exactly why it can be "untangled": behind every moment stands a checkable point in the code.

Three reading techniques that paid off while preparing this collection. First: hunt for entries with failure wording — "was false", "silently", "previously", "hang", "NOT reproduce": that is the concentrate of experience, the rest is features. Second: read the "Gates:" lines as a quality stamp — they separate fact from plan (in this file, promises are marked pending and live separately). Third: every entry has an anchor in the tree — a file name or a slot; if there is no anchor, the entry is suspect. For instance, the v0.46 slot-collision entry carries the exact calculation: "base +90 → minted 4250..4254 collided with Image_Frame_Base 4224..4354 → Destination not empty; base +55 → minted 4215..4219 < 4224" — a paragraph from which you can reconstruct the slot geometry without opening the code.

> docs/technical/CHANGELOG.md, v0.46 (2026-11-09), verbatim

```text
MLS_Image_Frame_Base  Slot_Base+90 (4186) -> Slot_Base+55 (4151). Root cause:
Load_Segment mints a copy at Frame_Slot+64 per page; base +90 -> minted
4250..4254 collided with Image_Frame_Base 4224..4354 -> 'Destination not
empty', NetServer VSpace FAILED. Base +55 -> minted 4215..4219 < 4224.
```

The fourth technique is reading the series. The W10–W11 wave (network into the proof set) shows the strategy: first the parsers (ARP/ICMP), then transport (TCP/IPv4, with checksums rewritten into RFC 1071 modular arithmetic), then the HTTP parser's extraction into a separate constrained-type core. Each entry closes one step, and the order of the steps is itself a curriculum: from simple functions to contracts over state machines. The H87 wave (daemons into their own ELFs) reads the same way: first the ELF64 parser into a provable core (v0.39), then the kernel patch for loading the image above the kernel region (v0.40), then the first daemon (v0.42), and only then MLS/Config/NetServer (v0.46–v0.51).

And the last thing: the genre demands discipline in the writing. The "verified results only" rule works only because the project has gates whose results can be quoted (`run_tests 24/24`, `verify.sh 0`, `prove_kernel 132/48/0`). If your project has no machine numbers, the changelog degrades into marketing. Hence the practical advice for anyone wanting to start one: first set up at least one gate with machine output and an honest dump into a file, and only then keep the journal — then the "Gates:" line in every entry will be a reference, not a ritual.

> **Lesson.** A changelog under the "verified results only" rule is a map of checkable facts. Read the failure entries and the "Gates:" lines, demand an anchor (file/slot/number) in every entry, and don't keep such a journal without machine gates you can cite.

---

## Chapter 11. PID reuse: an identifier that returns too soon

The changelog moment is finding M1 (CVE-2026-SCHILD-02 #005): a PID was reused immediately on process exit, so a signal or IPC addressed to the just-terminated process could reach an unrelated successor. This is a property of *identifier lifetime*, not memory-safety — the SPARK model cannot see it. The threat-model audit found it, not the prover.

Untangled through the code. The cure is monotonic, per-slot PID generation: each restart on the same slot gets a new "generation", and the formula `PID = Slot + Generation × Max_Processes` guarantees the identifier never cycles back to zero within a hard ceiling. The counter is bounded so the product can never reach `Null_PID`.

> `src/schild_core/src/02_security/schild_process_manager.ads`, lines 25–28

```ada
--  M1: monotonic PID generation counter. Bounded so that
--  PID = Slot + Generation * Max_Processes never reaches Null_PID
--  (hard ceiling: 2**26 - 2 reaps per slot).
subtype Generation_Counter is Interfaces.Unsigned_32 range 0 .. 2**26 - 2;
```

> **Lesson.** Security properties are broader than the absence of runtime errors. Identifier reuse is a classic boundary the prover is not obliged to see; the threat model catches it, not the proof. When designing identifiers, ask not "is the type correct?" but "what could a successor receive under the old name?".

---

## Chapter 12. Persist that silently fails: I/O outside the model

The changelog moment is H82: `Persist_Audit_Log` passed the proof, but the NVMe device answered `Is_Ready = False`, Init exited silently, and the audit log was never persisted. What was proved was the *logic contract*, not the fact that "the device is actually ready to write".

Untangled through the code. The public profile ships an honest stub that openly says there is no storage and returns `Persisted := False` — this is not a "broken" implementation, but an explicit refusal of phantom persistence until the private overlay is wired in.

> `src/schild_core/tools/sel4/src/schild_audit_logger.adb`, lines 64–71

```ada
   -- Public scaffold: no persistent storage (no events are buffered here).
   procedure Persist_Audit_Log (Logger : in out Audit_Logger;
                                FS_EP  : Unsigned_64;
                                Persisted : out Boolean) is
      pragma Unreferenced (Logger, FS_EP);
   begin
      Persisted := False;
   end Persist_Audit_Log;
```

> **Lesson.** "Proved" is about the *logic of the module*, not about "the device actually works". Liveness and I/O readiness are checked by tests and initialization order, not by proof. If your project does I/O, keep a readiness marker and check it separately — otherwise a green proof creates the illusion that data is being written somewhere.

---

## Chapter 13. Two build lists: the mechanical-drift class

The changelog moment is H67: `build_rt.sh` held TWO module lists (the compile `for spec` list and the link `.o` list), and a new module added to only one of them broke the seL4 build. This is not a contract and not runtime — it is a build-process drift that SPARK cannot see.

Untangled through the code. The cure is an executable checker that compares both lists and fails fast when a module is compiled but not linked (or vice versa).

> `src/schild_core/scripts/check_build_lists.sh`, the check fragment

```bash
# H68a: verify build_rt.sh compile vs link lists are consistent.
MISSING=""
for n in $COMPILE; do
  echo "$LINK" | grep -qx "$n" || MISSING="$MISSING $n"
done
if [ -n "$MISSING" ]; then
  echo "FAIL: compiled but not linked:$MISSING"
  exit 1
fi
```

> **Lesson.** There is a whole class of mechanical drifts — lists, numbers, markers — that proof does not catch but scripts do. Every "double list" in a build is a future H67; keep a checker and put it in CI, or one day you will forget to update the second list.

---

## Chapter 14. Patches on a verified kernel: reviewed ≠ re-proven

The changelog moment is AS8: seL4 is a machine-checked, functionally-correct kernel, but x86_64 MCS required eight local patches (SMAP, object-zeroing, framebuffer ×3, bootinfo-8k, max-num-drhu, load-image). Each patch changes the verified kernel but is **not re-proven** — the upstream guarantee transfers only partially.

Untangled through the code. The `patches/` directory holds eight files (564 lines), each mapped to a risk class in the analysis document: "without the patch the system won't boot" versus "derivable from the security TCB", with the mechanism and removal strategy recorded for each.

> `SEL4_PATCHES_ANALYSIS.md`, risk classification (summary)

```text
Class A (boot-critical): framebuffer trio, bootinfo-8k, max-num-drhu, load-image.
Class B (derivable from the security TCB): memzero, SMAP + PRINTING.
Minimization: root task as ELF-child removes load-image + DRHU conflict; upstreaming
the safe patches would cut AS8 from seven classes to four.
```

> **Lesson.** Patching a verified component is a deliberate trade-off that must be recorded as a residual, not hidden. Every patch executes inside a verified kernel but is not itself re-checked; patch minimization is part of the roadmap, not "later". For a textbook project, external review by the seL4 community is worth more than any self-description.

---

## Chapter 15. The dead gate: verifying the verifier

The changelog moment is the November 19 incident: `verify.sh`/`verify_private.sh` grepped gnatprove's stdout for the string `"not proved"`, which never appears in its output — the root-task gate could not fail in principle. What broke was **the counter itself**, not the proof: the canonical sweep `prove_kernel.sh` is structured differently and was always under guard.

Untangled through the code. Today the gate matches the `medium:`/`high:` severity markers in stdout (and `low:` after the audit), because gnatprove returns a success exit code even when conditions are unproved — the truth is in the text, not the exit code.

> `src/schild_core/scripts/verify.sh`, the gate fragment

```bash
# Gate on the stdout: unproved VCs are reported as "medium:"/"high:" messages
# (gnatprove exits 0 even when VCs are unproved), so the stdout is the source
# of truth, not the exit code.  (The old "not proved" grep never matched.)
gnatprove -P verify.gpr --mode=all --level=4 2>&1 | tee "$LOG"
if grep -qE ' (low|medium|high):' "$LOG"; then
  exit 1
fi
```

> **Lesson.** Verify the verifier. A gate is an artifact like any code, and its logic must be audited: "green gate" ≠ "gate works". A broken gate is worse than none, because it creates a false sense of checking. Give "audit the scripts" its own line — an external reader of the scripts sees what a run does not.

---

## Chapter 16. The hardware remembers: a stale descriptor and the PHY that already worked

The changelog moment is dated November 28 (v0.59): the Broadcom GENET Ethernet controller on a Raspberry Pi 4, driven from the seL4 root task, completed ARP+ICMP end-to-end — after two failures that share one root: **the bootloader leaves the hardware in a working state, and a driver that re-initializes it wrongly breaks it.**

The first failure looked impossible. Every frame handed to the DMA engine was classified by the MAC as *unicast* (`uc=1`) — even when the destination was broadcast, even when the buffer was mapped Device (uncached), even when the descriptor address was shifted by six bytes. A "2 MiB fill + MIB" bisection — fill the whole DMA frame with a known pattern, watch which MIB counter flips — narrowed the read to a single word of the *U-Boot image still resident in RAM*. The DMA was not reading the driver's descriptor at all: the driver wrote its descriptor into slot `CONS & 0xff = 80`, while the DMA read slot ~0 — the descriptor U-Boot left behind, pointing at its own BOOTP transmit buffer. The cure is the Linux idiom `bcmgenet_init_tx_ring`: reset `TDMA/RDMA PROD/CONS` to 0 and count from there.

The second failure was RX silence. U-Boot's TFTP had received the 474,960-byte image over the same wire, so the hardware demonstrably worked — yet the port received nothing, and the register dump "matched U-Boot". The dump was a red herring: it was taken from a *stopped* U-Boot. The real difference was dynamic — the port reset the PHY (`BMCR` soft-reset) and restarted autonegotiation, and every autoneg restart, with or without the RGMII shadow writes, killed the PHY's RXC receive clock. The cure is a *takeover*: do not touch the PHY at all; read the link status and use the link the bootloader already brought up.

> `src/schild_core/arm64/ada/genet.c`, `genet_init` (ring reset + PHY takeover)

```c
/* reset the DMA rings to slot 0 (Linux bcmgenet_init_tx_ring) */
wr(TDMA_PROD_INDEX, 0); wr(TDMA_CONS_INDEX, 0); tx_index = 0;
wr(RDMA_PROD_INDEX, 0); wr(RDMA_CONS_INDEX, 0); rx_c_index = rx_index = 0;
/* …later: do NOT reset the PHY — the bootloader's TFTP already brought the link up */
if (!(mdio_read(1, 0x01 /* BMSR */) & 0x0004 /* LSTATUS */)) return -3;
```

Why the community should read this chapter: it is the embedded twin of the "proved ≠ works" class. Both failures live in the *environment outside the model* — the bootloader's leftover state — and neither proof nor a register diff catches them: the dump looked identical, but the *dynamic* state (the PHY's receive clock, the DMA's leftover ring) did not. Two habits earned this chapter: **the "fill + MIB" bisection**, which turns "the DMA reads garbage" into "the DMA reads word N of a stale image", and **the takeover experiment**, which answers "what does my re-initialization break" by simply not re-initializing.

A bonus from the same release — a third, smallest failure: the laptop silently dropped the ICMP echo request because the IP and ICMP checksums were zero. A kernel on the other end of the wire is as unforgiving as the hardware — "host tolerates zero checksum" was wishful thinking. Compute both checksums (RFC 1071).

> **Lesson.** The bootloader leaves the hardware working, and your driver inherits that state. Reset what you *own* (the DMA ring indices), but do not tear down what the bootloader already brought up (the PHY link) — and when hardware "reads garbage", bisect with a fill pattern before re-reading the datasheet.

**Postscript (v0.60, 2026-11-29):** the residual — bringing the PHY up "from scratch" — is now closed. After twenty failed variants of the bring-up sequence (register dumps, PHY shadow registers, the full U-Boot `probe → eth_start` structure, expansion registers), the fix was a single **remote-loopback pulse** on the UMAC after the link came up: `UMAC_CMD |= CMD_RMT_LOOP_EN` for 100 ms, then clear. The autoneg alone brought the link up (`L=1`) but the PHY's receive clock never reached the MAC; the pulse re-synchronizes the UMAC receive path with the PHY RXC. The moral is the same, sharpened: when a register dump and a write sequence match the working path bit-for-bit but the behavior still differs, the missing piece is a *dynamic resynchronization step*, not a register.

---

## Chapter 17. The syscall-label shift: one kernel config, and the whole ABI moved by +1

Changelog moment — December 8 (v0.72): enabling SMP on the Raspberry Pi 4 (4 Cortex-A72 cores) broke every syscall, even though the same root task ran perfectly on a single core. The cause was not a race, not a cache, not DMA — it was **hardcoded syscall numbers that stopped being correct the moment a kernel config inserted one entry into the invocation-label enum.**

The symptom looked absurd. `ARMPageMap` — the very call the root task uses to map the driver's MMIO — returned `seL4_IllegalOperation` ("capability of the wrong type"), even though the cap, the slot and the VSpace were all fine. Debugging veered into DMA, cache and the GENET broadcast filters — all red herrings — until it had to go down into the syscall dispatcher itself and print two numbers: `invLabel` and `capType`.

`capType=1` is `cap_frame_cap`; the cap was correct. `invLabel=40` was where it broke: under SMP the kernel inserts `TCBSetAffinity` into the label enum between `TCBUnbindNotification` and `TCBSetTLSBase`, so **every label after 14 shifts by +1**. `ARMPageMap` under SMP is `41`, not `40`; `40` now belongs to `ARMPageTableUnmap`. The root task sent 40 — the kernel honestly decoded that as "unmap a page table" and refused.

The cure is not "fix one constant" but to admit that syscall numbers are an **ABI that depends on the kernel build config**, and to encode the shift explicitly:

> `src/schild_core/arm64/ada/sel4_mmio.c`

```c
/* SMP: the kernel inserts TCBSetAffinity into the label enum → every label >14 shifts by +1. */
#define SCHILD_LABEL_SHIFT 1  /* +1 for CONFIG_ENABLE_SMP_SUPPORT, 0 otherwise */
u64 info = ((40ULL + SCHILD_LABEL_SHIFT) << 12) | (1ULL << 7) | 3ULL; /* ARMPageMap */
```

Why read this chapter: it is the sibling of "proved ≠ works" from Chapter 4, in a different layer. The code was correct for non-SMP; it became wrong not through logic but through an **undeclared dependency on the kernel config**. Formal proof and single-core runtime tests cannot catch this — they exercise *one* config. Two habits this chapter taught: **print the actual values the dispatcher receives** (`invLabel`, `capType`) instead of guessing at the layers beneath it, and **never hardcode an ABI generated from config** — either encode the shift explicitly or take the numbers from the generated headers.

> **Lesson.** Syscall numbers are part of the ABI, and under SMP the enum shifts by +1 because of a single inserted label. Hardcoding "40 = ARMPageMap" holds only until the kernel config changes. When a "capability of the right type" returns "wrong type", do not fix the cap: print what the dispatcher actually got.

**Postscript (same release):** on the way to SMP the GENET driver surfaced three more "proved ≠ works" — the 64-byte RX status block (`RBUF_64B_EN`, the frame length lives in `status_64.length_status`, not the DMA descriptor), the MDF filter for broadcast, and the HFB disable; plus a network wait that exited on the first received frame — the ARP probe dnsmasq sends ~3 seconds before the OFFER — instead of waiting for the OFFER itself. The packet was on the wire; the code grabbed the wrong frame.


## Chapter 18. Proof-hostile loops: split reduce-On / loops-Off + KAT

The case — post-quantum **ML-KEM NTT** (FIPS 203): 896 "butterflies" in nested loops (7 layers × groups × butterflies) over `mod 3329` coefficients. The goal is Level 4 (no array out-of-bounds, no overflow). The prover **hangs** — it does not emit a specific unproved VC, it just never finishes. The hard part: coefficients grow through the NTT layers (the butterfly `a + t`, `a - t` widens the range), and that growth has to be *proved* bounded.

Alternatives tried (and why rejected):

1. **Quantified invariant** `(for all I => P(I) in -Q..Q)` — gnatprove hangs: 896 butterflies × 256 elements ≈ 229k quantified checks.
2. **Constrained coefficient type** (range baked into the type, no invariant needed) — still hangs.
3. **Unroll into straight-line code** (~9k lines) — provable, but unreviewable; the generator becomes part of the TCB, and every diff is a wall of text.
4. **64→32-bit Montgomery reduction** (the QINV trick from the C reference) — still hangs.

The chosen path — **split along the provability boundary**:

| Package | Mode | What lives there |
|---|---|---|
| `Schild_Mlkem_Ntt_Reduce` | `On`, **Level-4 proved** | Montgomery / Barrett / Fqmul — all the overflow-prone arithmetic |
| `Schild_Mlkem_Ntt` | body `Off` + **KAT** | the NTT/invntt/basemul loops — a trusted seam |

Why: the provable part (the reductions) is honestly Level-4; the unprovable loop stays ~30 lines and **readable** (checkable against the FIPS reference), and its correctness is covered by KAT (`Poly_Mul` matched schoolbook multiplication byte-for-byte). This is exactly the `schild_hmac_sha256` pattern (spec `On`, compression `Off`), but made deliberate: cut along the line of "what SMT actually copes with", rather than bloating the code to satisfy the prover or burying it under a quantified invariant.

> **Lesson.** When the prover hangs on nested loops with growing values — do not unroll them into a wall and do not pile on a quantified invariant. Find the boundary: **provable arithmetic → a separate `On` package, the unprovable loop → `Off` + KAT**. List the rejected alternatives (unroll / invariant / constrained type) in a comment — so the next person does not have to try them again.


## Chapter 19. Works ≠ proved: the runtime-green inlay that broke the proof

The moment is December 13, 2026 (the R15 passive-server inlay, commits `4decb74` and `f3ff509`). The session's own handoff reported "run_tests.sh PASS", and the machine did boot — but the CI proof gate (`verify.sh`) came back red: `schild_root_task.adb`, a `SPARK_Mode => On` Tier-A file, had seven unproved verification conditions. This is the mirror image of Chapter 4: there the proof was green while the binary hung; here the binary ran while the proof was dead.

Two defects, both invisible to a boot test and both textbook-clean.

**1. Runtime-derived capability slots.** The passive server created its objects in slots taken from the kernel's own BootInfo:

> `src/schild_core/tools/sel4/src/schild_root_task.adb` (the buggy inlay, before the fix)

```ada
Service_EP_Slot : Schild_Sel4_Syscall.Cap_Ref := BI.Empty_Start;
Reply_Obj_Slot  : Schild_Sel4_Syscall.Cap_Ref := BI.Empty_Start + 1;
IRQ_SC_Slot     : Schild_Sel4_Syscall.Cap_Ref := BI.Empty_Start + 2;
```

`Recv`/`ReplyRecv` carry `Pre => Src > 0 and Reply > 0`, and `SchedControl_ConfigureFlags`/`SchedContext_Bind` carry `Pre => SchedContext > 0`. A slot read from a C shim (`Get_BootInfo_Copy`, `Global => null`, no Post) is an arbitrary 64-bit word to the prover: it cannot prove `BI.Empty_Start + 2 > 0`. At runtime the slot *is* empty and the retype succeeds — the value is factually correct, the proof just has no way to know it. The fix is the discipline of Chapter 5: static slots, not runtime ones:

> `src/schild_core/tools/sel4/src/schild_sel4_syscall.ads`

```ada
Service_EP_Slot : constant Cap_Ref := Slot_Base + 94;  -- 4190
Reply_Obj_Slot  : constant Cap_Ref := Slot_Base + 95;  -- 4191
IRQ_SC_Slot     : constant Cap_Ref := Slot_Base + 96;  -- 4192
```

**2. A loop over a record array with no invariant, and a too-weak Post.** The dispatch loop mutates `Buckets : array (Domain_Index) of Token_Bucket` through `Dispatch`, whose `Pre` is `Buckets (Idx).Tokens <= Buckets (Idx).Capacity`. The loop had no invariant, and `Dispatch`'s Post never said "only `Idx` changed and the bucket stayed bounded", so the prover could not carry the property across iterations. The fix has three parts — a loop invariant, a strengthened Post, and the frame condition:

> `src/schild_core/tools/sel4/src/schild_root_task.adb` (loop invariant)

```ada
pragma Loop_Invariant ((for all I in Domain_Index =>
                          Buckets (I).Tokens <= Buckets (I).Capacity));
```

> `src/schild_core/tools/sel4/src/schild_passive_dispatcher.ads` (strengthened Post)

```ada
Post => Buckets (Idx).Tokens <= Buckets (Idx).Capacity
        and (for all J in Domain_Index =>
               (if J /= Idx then Buckets (J) = Buckets'Old (J)))
        and (if Action = Drop then ... else Allowed);
```

The frame condition carries a SPARK gotcha of its own: `Buckets (J)'Old` is rejected ("prefix of attribute Old cannot reference local entities") because the quantifier variable `J` is local; the correct form is `Buckets'Old (J)` — the old value of the whole array, indexed by `J`.

The same day produced a twin: `51c088f` ("restore root_task proof after IPC Pre-contract strengthening") — strengthening a `Pre` (the right thing, for security) broke the proof of every caller that could no longer show the new precondition. The two incidents are the same shape: **a change that is correct at runtime, or correct for security, is still a breaking change to the proof of the whole closure.** A module-level green is not a system-level green.

> **Lesson.** For Tier-A code (`SPARK_Mode => On`) the definition of "done" is the proof gate over the full with-closure, not `run_tests`. Runtime values — BootInfo slots, dynamic indices — break provability even when they are factually correct, so keep them out of the proved core (static constants, as in Chapter 5). Any in-place mutation of an array through a helper needs a loop invariant *and* a Post that states both the boundedness and the frame (`Buckets'Old (J)`, never `Buckets (J)'Old`). And when you strengthen a `Pre`, treat it as a breaking change: re-prove every caller.


## Chapter 20. QEMU ≠ hardware: the interrupt route the emulator accepts but the firmware never assigned

The moment — 16 December 2026 (R15 step 2: the HPET timer IRQ on a real ThinkPad T580). Code debugged on QEMU programmed HPET Timer 0 onto the IOAPIC GSI 2 route: `Get_IOAPIC(GSI 2)` plus the route bit written into the timer config. On QEMU the timer fired (`isr=1`). On the T580 the same program ran, the HPET counter reloaded fine, but `[TIMER] tick` never fired once.

The cause was not the logic but what the **firmware never assigned**. The kernel log on the T580:

> `dmesg`

```
hpet: HPET dysfunctional in PC10. Force disabled.
hpet_acpi_add: no address or irqs in _CRS
```

`no irqs in _CRS` — the HPET ACPI table has no interrupt description: the firmware never gave Timer 0 a number in the IOAPIC. `dysfunctional in PC10` is a known Kaby Lake quirk, which makes Linux disable the HPET entirely. And the MADT had no Interrupt-Source-Override entry for the HPET (only IRQ0→GSI2 for the PIT and IRQ9→GSI9 for the SCI). The written GSI 2 route was silently undelivered by the hardware — the emulator "accepted" it, the silicon did not.

The only clue on the device itself was a read-only capability bit in the Timer 0 config: `FSB_INT_DEL_CAP` (bit 15) = **1** — the chip can deliver straight over the bus (FSB/MSI). The fix is to switch to that route, like the e1000e (whose MSI works on the same hardware): `Get_MSI` instead of `Get_IOAPIC`, the vector in `FSB_INT_VAL`, the LAPIC address `0xFEE00000` in `FSB_INT_ADDR`, and `FSB_EN` (bit 14) in the config instead of the route bit.

> **Lesson.** QEMU is an emulator, not the specification of a particular board. An interrupt route or number the emulator accepts and "works" may simply not exist on real silicon, because the firmware never assigned it. Before trusting QEMU validation of an MMIO device driver, cross-check on the hardware three sources: (1) the ACPI tables — `MADT` (overrides) and `_CRS` (which IRQ was assigned); (2) `dmesg` — which quirks the kernel knows about the device; (3) the read-only capability bits (`*_CAP`) of the register itself — what the device actually supports. Works on QEMU ≠ works on hardware, and a disagreement between these three and the code is an early signal.

**Postscript (2026-12-18):** the MSI route that the capability bit promised did not hold on this board. `FSB_INT_DEL_CAP=1` (bit 15) was read correctly, `FSB_EN` was set, the vector and the LAPIC address were written — but the chipset still blocked the HPET's MSI delivery, even though the e1000e's MSI works on the same hardware. The capability bit is **necessary, not sufficient**: it says the timer can be *told* to use the FSB, not that the chipset route is wired. The residual moves to the PIT through GSI 2 (the MADT override IRQ0→GSI2) or to the MCS scheduling-clock metronome — a different clock source rather than a different delivery of the same one (pending validation). The lesson of the chapter stands, sharpened: read the capability bit, but treat it as a hypothesis until the interrupt actually fires.

## Chapter 21. The UART that never became ready: mini-UART TX-idle and the one-line serial swap

The moment is dated 18 December 2026 — the Pi 4 boot validation of the GENET net wiring (builders/checksum bound to the proved SPARK crate, commit `f200246`). U-Boot loaded the image over TFTP and printed `## Starting application at 0x10000000` — and then total silence. Not "ELF-loader started", not a fault, nothing.

The hang was in the elfloader, before its first `printf`. The seL4 elfloader's `initialise_devices()` walks the generated `devices_gen.h`, and for bcm2711 that table bound the UART to `brcm,bcm2835-aux-uart` — the mini-UART. Its putc spins on the ready bit, and the ready bit never came:

> `elfloader-tool/src/drivers/uart/bcm-uart.c` (the seL4 build tree)

```c
while (!(*UART_REG(mmio, MU_LSR) & MU_LSR_TXIDLE));  /* the first byte waits forever */
```

The mini-UART's baud clock is tied to the VPU `core_freq`, and under this boot config (`dtoverlay=disable-bt`, fixed `core_freq`) the mini-UART never set `TXIDLE`, so the very first character blocked. The fix is one line, twice, in the device tree that feeds the elfloader's device table:

> `kernel/src/plat/bcm2711/overlay-rpi4.dts` (the seL4 build tree)

```dts
chosen {
    seL4,elfloader-devices = "serial0", ...;   /* was "serial1" — the mini-UART */
    seL4,kernel-devices     = "serial0", ...;   /* was "serial1" */
};
```

`serial0` resolves to the PL011 (`arm,pl011` @ `0xfe201000`); the regenerated `devices_gen.h` bound the elfloader to the PL011, and the payload printed `ELF-loader started` on the first character.

Why read this chapter: it is the "execution environment" class of Chapters 4 and 16, but one level lower — the payload never ran, so there were no stage markers to bisect; the silence was total, and the only evidence was "U-Boot prints, the payload doesn't". The trap is that "the serial works" is not one fact. U-Boot and the elfloader are two programs bound to two different UARTs behind the same physical GPIO header: U-Boot's console was up, while the elfloader's table pointed at the mini-UART whose clock never came. A working bootloader therefore proves nothing about the payload's UART.

> **Lesson.** "The payload hangs before its first print" is a UART-selection or UART-clock problem, not a payload-logic problem. On the Pi 4 the mini-UART (`brcm,bcm2835-aux-uart`) is clocked by the VPU and can fail to set TX-idle, while the PL011 (`arm,pl011`) is the reliable primary. When a payload is silent but the bootloader is not, diff which UART each is actually bound to in the device tree — the answer is one line, twice.

## Chapter 22. The silent timer export: one kernel flag, and the delay loop died as a cap fault

The moment is dated 19 December 2026 — the Pi 4 boot validation of the GENET net wiring. The root task booted, printed `Hello from Ada`, and fell with `Caught cap fault in send phase at address 0`.

Every first instinct pointed at the capability pointer. The disassembly showed a valid page cap (`mov x0, x24`, `x0 = 0x23a`) right before the `svc`; the kernel reported the faulting cap as `0`. A `dc civac` flush of the IPC buffer changed nothing, and the bisection cleared the C-врезка and the net-врезка — the pre-врезка root task faulted identically. The fault was not in the capability.

The honest signal was the faulting PC, not the fault type. The faulting PC was `0x4005d0`:

> `src/schild_core/arm64/ada/sel4_mmio.c` (the delay helper used by `udelay`)

```asm
0x4005d0:  d53be003  mrs x3, cntfrq_el0   /* ARM generic-timer frequency */
```

That is a timer read, not a syscall. The kernel had been rebuilt with `KernelArmExportPCNTUser=OFF`, which leaves `CNTKCTL_EL1.EL0PCTEN=0`; from EL0 the `mrs cntfrq_el0` traps to the kernel, and the trap was delivered as the misleading "cap fault". The fix is two CMake flags back to ON:

```c
/* build_rpi4/CMakeCache.txt */
KernelArmExportPCNTUser:BOOL=ON   /* cntfrq_el0 / cntpct_el0 — for udelay */
KernelArmExportPTMRUser:BOOL=ON   /* cntp_tval_el0 / cntp_ctl_el0 — for the timer */
```

With both ON, the trap is gone: `timer: armed → timer: fired → genet timer: OK`.

Why read this chapter: it is the mirror image of Chapters 4 and 16 — the fault message named a capability, but the capability was innocent. The one honest datum was the faulting PC, and a `mrs cntfrq_el0` can only be a timer access, so the fault had to be an environment/config trap. Kernel config flags are part of the ABI: "it worked before, only the kernel was rebuilt" is config drift, not a code bug.

> **Lesson.** When a fault message names one thing (a cap) and the faulting PC is somewhere else (a `mrs`), believe the PC. A "cap fault at address 0" with a valid `x0` in the disassembly means the trap is not in the capability path. On AArch64, a disabled `KernelArmExportPCNTUser`/`KernelArmExportPTMRUser` turns every EL0 timer read (`cntfrq_el0`, `cntpct_el0`) into a kernel trap — diagnose it by disassembling the faulting PC, not by reading the fault type.

## Chapter 23. The silent label shift, reversed: assuming SMP and turning Mint into Move, Set into Clear

The moment is dated 19 December 2026 — the same Pi 4 boot session as Chapter 22, one step later. The GENET child booted, bound its Ethernet IRQ, and the kernel printed `Undelivered IRQ: 189`. The child's IRQ setup looked successful: every syscall returned `0`.

The cause was a label shift assumed in the wrong direction. The child's dispatcher assumed the Pi 4 kernel is SMP and set the syscall-label shift to `+1`:

> `src/schild_core/arm64/ada/genet.c` (`child_dispatch`, before the fix)

```c
schild_set_label_shift(*(volatile u64 *)0x900000 == 1 ? 1 : 0);  /* GENET => +1 */
```

But the kernel was built `SMP=OFF`. The `+1` failed nothing — it silently retargeted the syscalls. `CNodeMint`(21) became `CNodeMove`(22), which copies the cap but drops the badge; `IRQSetIRQHandler`(28) became `IRQClearIRQHandler`(29), which unbinds instead of binds. Both returned `0`, so every setup print said "ok" while the IRQ was never bound — the kernel's `Undelivered IRQ: 189` was the only honest witness.

The fix is one line: use the shift that matches the kernel build.

```c
schild_set_label_shift(0);   /* kernel built SMP=OFF */
```

Why read this chapter: it is the exact mirror of Chapter 17. Chapter 17 is the shift happening *in the kernel* (SMP ON inserts `TCBSetAffinity` and moves every label after 14 by `+1`); this chapter is the shift assumed *in the client* while the kernel did not move. Both are silent: a shifted label is still a valid syscall, so the return code stays `0` and only the semantics change — a Mint becomes a Move, a Set becomes a Clear.

> **Lesson.** A syscall-label shift never raises an error by itself — it re-points your call at a neighbouring, equally valid operation. When a setup sequence prints "all syscalls returned 0" and the feature is still absent, diff the label the client believes against the label the kernel actually enumerates; on AArch64 the deciding fact is whether the kernel was built with `SMP` (Chapter 17), and the honest signal is the kernel-side effect (`Undelivered IRQ`, a dropped badge), not the client's return code.

## Chapter 24. The DMA window overwritten by the MLS rings

The NetServer's e1000e driver placed its 9×4K DMA window (TX/RX descriptor rings + buffers) at the fixed virtual address `0x520000`, mapped into the NetServer VSpace. `Page_Map` returned 0, `Page_Get_Address` returned the right physical base, and the driver's init write to `Rx_Ring(0).Addr` read back correctly (`RxAtInit=7E804100`). Yet by the time the poll loop ran, `Rx_Ring(0).Addr` was `00000000` — the device saw `buffer_addr=0`, wrote frames to physical zero, and `RDH` advanced while the CPU read nothing.

The reason was a second mapping at the *same* VA, applied later. The R4 stage (`Init_Mls_Rings`) mapped the per-level MLS SPSC rings into the NetServer VSpace with `Data_Base = 0x520000`, after the NetServer had already been launched. Two different physical frames claimed `0x520000`; the later `Page_Map` won, so the driver's descriptors were silently overlaid by an unrelated page. No Page Fault, no `Page_Map` error — just a VA alias.

The fix moved the DMA window to the platform's `Scratch_VA` (`0x580000`) and, more importantly, the address stopped being a magic literal: it became `Schild_Platform_Config.Scratch_VA`, a single trusted constant in `hal/` that the pre-commit gate enforces.

Why read this chapter: the symptom ("the init write reads back, then later reads zero") looks like a cache-coherency or elaboration bug — the two classic suspects. It is actually a VA alias: two `Page_Map`s into the same VSpace at the same address. The distinguishing evidence was that the value stayed correct *at init* and turned zero *by the first poll tick*, even with zero packets on the wire — pure software, no DMA involved.

> **Lesson.** When a mapped page changes content between two points in the same thread with no device activity, list every `Page_Map` into that VSpace and their VAs, not just the one you wrote. A later map silently wins; seL4 returns 0 for both. Fixed VAs are a resource — allocate them once, from a single platform-constant file, and let a generator or gate check for aliases.

## Chapter 25. Thirteen kilobytes of locals on a sixteen-kilobyte thread

After the DMA-window fix, ARP and ICMP worked but the first TCP segment died silently: `[NET] RX TCP` printed, then nothing — not the parse-fail marker, not the bad-data-offset marker, not the checksum marker. Every marker the code *should* have reached was absent, which usually means the thread faulted before the marker.

The NetServer's stack was `Net_Stack = 0x404018` — inside the ELF `.text` segment (image 0x400000–0x40e4c0), leaving roughly 16 KB of room. `Handle_Tcp` declared ~13 KB of local buffers (`Reply_Buf`, `Frame_Buf`, `Tx_Buf`, `Http_Reply`, `Tcp_Out`, `Http_Frame`, `Http_Tx`) on top of the ~2 KB of caller frames. The frame allocation plus the first write into the buffers walked the stack pointer into the code segment, corrupting the very function that was running — no exception, no marker, just a silent thread death.

The fix did not enlarge the thread. It moved the large TX/reply buffers to package scope (static), shrinking `Handle_Tcp` to a few hundred bytes of locals. ARP and ICMP had worked because their buffers were tiny; TCP failed because it was the first caller with multi-kilobyte locals.

Why read this chapter: "the marker before the failure prints, the marker after does not" is normally read as a logic bug in between. Here the in-between code was fine; the stack frame itself overran the address space. The tell was the stack pointer (`0x404018`) sitting inside `.text`, and the size of the local arrays (≈13 KB) being of the same order as the remaining stack (≈16 KB).

> **Lesson.** When a function dies with no marker and no fault, add up its locals and check the thread's stack pointer against the image layout. A stack that lives inside `.text` is a bug waiting for the first multi-kilobyte frame; big per-packet buffers belong at package scope, not on the stack.

## Chapter 26. Trusted values that BIOS can shift

One BIOS toggle — Intel VT-d, flipped to debug an MSI silence — stopped the next boot dead at `----- C9: Init heartbeat -----`, with none of the three expected markers (`raw=`, an exception catch, or `OK`). The same `UntypedRetype` had returned `0` a few hundred lines earlier on Stage 6.

Disabling VT-d changed the ACPI/DMAR table, which changed the seL4 bootinfo: the reserved IOMMU region became free RAM, a new untyped descriptor appeared, and `untyped_start` moved from 77 to 449. The heartbeat and the NetServer IRQ setup both picked their untyped by a *hard-coded physical-address band* (`PAddr < 0x20000000` / `PAddr >= 0x800000`). After the shift that band pointed at a region Stage 6 had already carved, then at the low 16 MB. Raising the thresholds moved the selection (`idx` 92 → 93 → 97) but the retype still hung — because a second, independent cause (the fault handler clobbering the BootInfo page and the IPC-buffer pointer) sat between Stage 6 and C9, so the syscall itself faulted regardless of which region it targeted.

Two lessons stack here. The headline is that the bootinfo CSpace layout is a *trusted constant the firmware is free to move*: any untyped/slot selection written as a hard-coded physical-address band is a mine that a BIOS flag (VT-d, memory remap, SMT) detonates months later — select by manifest or by bounds the bootinfo itself provides. The second is diagnostic discipline: when a syscall hangs with no marker and no fault, the *region choice* can be a red herring; the first failing syscall after an earlier stage is more likely to have lost its own context (IPC buffer, TLS/GS_BASE) than to have picked a genuinely bad region.

> **Lesson.** Treat the bootinfo layout as an input, not a constant. A BIOS change that shifts the ACPI/DMAR map shifts the untyped table, so hard-coded `PAddr` bounds for untyped selection are a latent crash. And when a boot stops at the first syscall after some stage, diff the stage order — the argument you are staring at (the region) may be fine while the syscall's own context was clobbered on the way there.

## Chapter 27. A point fix that masked the class

The `[S8.4] tx_frame echo` read back `00000000` instead of the sent word. The first "fix" (`a8d9402`/`a00d341`, "R12 reply-register") rewrote the syscall stub in assembly so the reply MR travelled in a different register. The echo went green and stayed green — so the register looked like the culprit.

It was not. The reply-MR capture wrote to the global `schild_call_mr`, which the linker had placed at `0x4C2020` — inside the HPET MMIO frame `[0x4C2000, 0x4C3000)`. The store went into HPET registers, and the read returned 0. The "R12 fix" did not fix a register; it changed the code size, which moved `schild_call_mr` out of the frame. When the image grew again (port-I/O discovery), the global drifted back into the frame and the echo broke again.

Why read this chapter: a fix that changes *size* changes the *layout*, and a layout bug can disappear not because it is fixed but because the affected symbol moved. The tell was that the "register" fix altered unrelated code size, and that `nm` placed a plain `.bss` global at an MMIO address.

> **Lesson.** When a "register" fix makes a data marker pass, check *where the symbol landed* (`nm`), not just that the register is now correct. Fix the class — derive device VAs from the linker `_end`, never hardcode them — not the instance.

## Chapter 28. Correct evidence, wrong conclusion

Every piece of dynamic evidence said "QEMU-TCG `sysretq` drops R8": `dbg_r8 = 0x5a` after the kernel's `pop %r8` (108/108), the timer ruled out, the disassembly consistent with the seL4 source. The conclusion was wrong. The register was fine; the *memory* was aliased. The value was stored into `schild_call_mr` at `0x4C2020` — the HPET MMIO frame — so the write landed in HPET registers and the read returned 0, masquerading as a register loss in the emulator.

Why read this chapter: when the evidence is airtight but the conclusion points at a "magic" layer (the emulator, the compiler, the kernel), the missing check is *where the symbol lives*. One `nm` on the global explains "correct register, wrong value" in a single step — no emulator bug required.

> **Lesson.** Before blaming the emulator (or the toolchain, or the kernel), `nm` every global the failing path reads or writes. Address aliasing produces "correct low-level fact, wrong high-level value" and is invisible until you look at where the byte landed.

## Chapter 29. Prove the predicate, not just the function

`Ipv4_Checksum` was proved and correct. The caller still rejected valid packets, because it compared the folded sum against the stored checksum *field* instead of against zero — a misuse one caller at a time. Proving the computation proved nothing about the property the caller needed.

The fix added the validity *predicate* to the proved layer — `Ipv4_Header_Valid` with `Post => Valid = (Ipv4_Checksum = 0)` — and rewired the caller to use only that predicate. The same pattern then carried TCP: `Tcp_Header_Valid` with `Post => Valid = (Tcp_Checksum = 0)`.

Why read this chapter: the contract that matters is the one the caller *actually uses*. A proved function plus an unproved comparison is a seam exactly where the semantics live.

> **Lesson.** Move the semantics the caller consumes (validity, not the raw checksum) into the proved layer as a predicate, and make callers use only the predicate. A proved function is not a proved *use* of that function.

## Chapter 30. Placement as data, not as constants

Two rounds of the same class. First the capability-slot map: ~119 `Xxx_Slot : constant Cap_Ref := Slot_Base + N;` lived inline in the syscall package, and a checker grepped the file for duplicate offsets — a checker that *catches* a collision, not one that *prevents* it. Then the device VAs: HPET/LAPIC/BootInfo were fixed literals (`0x700000`/…) that drift into the growing `.bss`.

The fix made placement *data*. The slot map moved to `slot_map.toml` (one entry per slot) and a generator emits `schild_slot_map.ads`, failing on any duplicate name or offset — collision is now impossible by construction. The device VAs are derived from the linker `_end` (`round_up(_end, 4K)`), so they track the image instead of guessing a constant. The bootstrap overrides `schild_image_end` to parse the embedded root task's PT_LOAD, because its own `_end` is ~1 MiB larger.

> **Lesson.** Hardcoded placement (slots, VAs) is a mine that a growing image detonates. Make placement *data* — a manifest + a generator (impossible-to-collide) or a derivation from a linker symbol (impossible-to-drift) — instead of a constant plus a checker that only catches it later.

## Chapter 31. Certification is a process, not a proof

An auditor read the two assurance documents and found them too confident. The corrections are all boundaries: gnatprove proves *source-level* contracts, **not** binary equivalence (the compiler can still mis-codegen); coverage is a gap (runtime + host-KAT, no gnatcov); tool qualification is "not performed — research prototype, not a certified product". And the two niches are different models: a data diode is MLS (no-write-down), avionics is ARINC 653 (temporal/spatial partitioning) — claiming both in one sentence is overreach.

Why read this chapter: "0 unproved VCs" is easy to read as "proven correct", but it means "proved within a human-defined scope, at source level, with an unqualified compiler". SPARK is *part* of the DO-178C evidence — traceability, tool qualification, object-code coverage, and reviews are not optional extras.

> **Lesson.** State the boundaries explicitly — source vs binary, the coverage gap, "not certified". An assurance case that omits them reads as "almost certified" when it is not, and the omission, not the proof, is what a certification reviewer attacks first.

## Appendix A. The verified basis of this collection: where every number comes from

The collection is grounded in a clone of the repository at commit `8d67ecc` (November 20, 2026, 21:15 +0300). All code quotes were verified by reading the files; all numbers come from the project's canonical artifacts or from saved gate runs. The table below lists the key claims and their sources so the reader can re-verify any chapter.

**Table 2.** Claim → source in the repository

| Claim in the collection | Source |
|---|---|
| Link_Audit_Record contract (chapter 1) | src/…/03_crypto/schild_audit_chainer.ads:25–39 |
| HTTP core constrained types (chapter 2) | src/…/04_userland/schild_http_core.ads:11–34, .adb:88–100 |
| Parse_Arp / Parse_Ipv4 guards (chapter 3) | schild_arp_handler.adb:31; schild_ipv4_handler.adb:33 |
| Stack alignment andq $-16 (chapter 4) | tools/sel4/src/fs_daemon.S:7 |
| Slot map and Slot_Base=4096 (chapter 5) | tools/sel4/src/schild_sel4_syscall.ads:28–82 |
| Slot uniqueness checker (chapter 5) | scripts/check_slot_layout.sh:17–24 |
| Slots 4128/4129 and the H112 threat (chapter 6) | schild_sel4_syscall.ads:78–82 |
| The 2ULL<<60 encoding (chapter 7) | mls_server.c:55 (and 3 more daemons) |
| The #ifdef SCHILD_SELFTEST gating (chapter 8) | mls_server.c:77–92; build.sh:165 |
| The echelon table (chapter 9) | docs/methodology/cases.md, "Common pattern" |
| The v0.46 slot-collision entry (chapter 10) | docs/technical/CHANGELOG.md |
| 132/48/8, 0 not-proved | [`README.md`@8d67ecc §"Formal verification"](https://github.com/Nik0laic4/SchildTCB/blob/8d67ecc/README.md); metrics.json canon |
| 280 checks for the private daemons | a verify_private.sh run (saved log) |
| 99 checks for Schild_Root_Task | a gnatprove run (saved summary log) |
| Generation_Counter and the PID formula (chapter 11) | src/…/02_security/schild_process_manager.ads:25–28 |
| Persist_Audit_Log stub (chapter 12) | tools/sel4/src/schild_audit_logger.adb:64–71 |
| check_build_lists checker (chapter 13) | scripts/check_build_lists.sh |
| Eight patches, risk classes (chapter 14) | patches/; SEL4_PATCHES_ANALYSIS.md |
| verify.sh medium/high gate (chapter 15) | scripts/verify.sh:55–66 |
| SCHILD_LABEL_SHIFT syscall-label shift (chapter 17) | src/schild_core/arm64/ada/sel4_mmio.c |
| The serial1→serial0 UART swap (chapter 21) | kernel/src/plat/bcm2711/overlay-rpi4.dts (seL4 build tree) |
| The KernelArmExportPCNTUser/PTMRUser timer export (chapter 22) | sel4proj build_rpi4/CMakeCache.txt + kernel/src/arch/arm/armv/armv8-a/64/user_access.c |
| The non-SMP syscall-label shift in the child (chapter 23) | src/schild_core/arm64/ada/genet.c (child_dispatch) + build_rpi4/kernel/gen_headers/api/invocation.h |

*Paths shortened to the last meaningful directory; full paths are in the chapter bodies*

---

## Appendix B. How to reproduce what you read

Everything below runs in a clone of the repository and needs no GNATprove, except the last item. Step one — reading the slot map as in chapter 5: open `tools/sel4/src/schild_sel4_syscall.ads` and read the first hundred lines together with the comments; then run `scripts/check_slot_layout.sh` and look at its output — the one gate that works without any toolchain. Step two — the gates: read `scripts/verify.sh` (67 lines) and `scripts/prove_kernel.sh` (120 lines) back to back; notice where each takes its "truth" from (stdout with medium/high for the first, the machine output gnatprove.out for the second) — two different engineering answers to the same fact (gnatprove returns success even with unproved conditions).

Step three — check the "dishonest" patterns of chapter 1 across the tree: `grep -rn 'Post *=> *True' src/schild_core/src` must come back empty, as must `grep -rn 'pragma Assume'` — that is the "zero tautologies and zero assumptions" of our chapters, checkable in seconds. Step four — the canonical numbers: README, CHANGELOG, and ASSURANCE must agree on the arithmetic 188 = 180 + 8 and 180 = 132 + 48; that check is what `check_metrics_consistency.sh` is for (run after prove_kernel). Step five, for those with Alire and an hour to spare: `alr install gnatprove`, then `bash scripts/prove_kernel.sh` — and you will see the very report this collection operates on; its full mechanical re-verification is the boundary between "static reading" (this collection) and "checking the proofs" (the next step up).

For those who want to keep going, the reading order inside the repository: first `INDEX.md` in docs/technical (it has the "reading order for a new engineer", eight chapters), then `SPARK_PROOF_TECHNIQUES.md` §4 (the gallery of prover traps with solutions), then `cases.md` (eight cases) and `ASSURANCE.md` §9 (the residuals table with closure dates). This collection deliberately does not duplicate them — it leads toward them: the chapters correspond to changelog entries, and the documents correspond to the layers in which those entries are verified.

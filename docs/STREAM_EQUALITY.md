# Stream-Equality Proof — Godot vs `@openuidev/lang-core` 1.3.0

`tools/stream_equality.mjs` drives **both** streaming parsers over the exact
same progressive byte-prefixes (7-byte chunks) of 20 real programs — every
`tests/fixtures/1.0/streaming`, `grammar` and `evaluation` fixture plus the 4
demo showcase programs — and compares statement counts, unresolved references,
orphans, error codes, root presence, and full component-tree shape at **every
prefix**.

- Reference: `@openuidev/lang-core` 1.3.0 (official OpenUI implementation)
- Ours: pure GDScript `openui_parser.gd` + `openui_evaluator.gd` via
  `tools/stream_dump.gd` in headless Godot 4.8
- Harness: `node tools/stream_equality.mjs`

## Measured results

| Metric | Result |
| --- | --- |
| Streamed prefixes compared | **1,424** |
| Final-state equality (all 20 programs) | **20/20 — 100%, zero divergence** |
| Mid-stream prefix equality | **1,395/1,424 — 98.0%** |

Final-state equality means that for every program, once the stream completes,
the Godot implementation produces a **byte-identical semantic result** to the
reference implementation: same tree, same errors, same unresolved/orphan sets.

## Mid-stream parity work

Getting from naive divergence to 98.0% required matching the reference
implementation's exact streaming semantics (verified against its source):

1. **As-if-final tail evaluation** — the reference treats each prefix as if
   the stream ended there (implicit string/bracket closing per spec §4),
   evaluating the partial trailing statement optimistically.
2. **`incomplete` empty-source rule** — input that yields no tokens yet
   (comments/whitespace only) reports `incomplete: true`.
3. **`no-root` mid-stream** — reported while no entry statement exists, not
   just at stream end; suppressed when the entry syntactically resolves to a
   component call even if validation drops it.
4. **Fallback entry** — with no `root` statement, the first statement calling
   the root component becomes the entry with a `no-root` *warning*.
5. **Required-prop validation timing** — `null-required`/`missing-required`
   are enforced mid-stream (components are dropped), while **enum membership
   validation defers** until the program is complete (a truncated literal may
   still complete toward a valid member).
6. **Partial `@name` references** — an incomplete function name mid-stream is
   an *unresolved reference*, not an `unknown-function` error.

## Remaining known micro-divergences (29/1,424 prefixes, 0 final states)

All remaining mismatches are mid-stream-only validation-timing nuances in
truncated expressions, never final-state differences:

- Runtime type errors inside arithmetic/comparison expressions with
  still-unresolved operands (e.g. a prefix ending mid-`+` or mid-`==`): the
  reference silently evaluates to null; we surface a `type-mismatch` one
  chunk earlier. Both converge identically once the expression completes.
- Custom-function argument validation of non-literal (runtime) arguments: the
  reference validates only compile-time-literal arguments; we validate runtime
  values too, surfacing `null-required`/`type-mismatch` for `$state` args a
  few chunks earlier while their refs are still unresolved.

These reflect the two implementations' different internal architectures
(reference: materialize-then-validate; ours: validate-during-evaluate) and do
not affect any completed-stream behavior: **at stream end the results are
identical for every tested program**.

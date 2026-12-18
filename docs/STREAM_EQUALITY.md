# Streaming comparison with `@openuidev/lang-core` 1.3.0

From the project root, with Godot 4.8 and Node 20+:

```bash
npm install --prefix tools --ignore-scripts
node tools/stream_equality.mjs
```

Node is only needed for this comparison. Set `GODOT` to the full executable
path if Godot is not on PATH or in the standard macOS app location.
The default command reports prefix differences and fails on missing data
or a final mismatch. Add `--strict` to fail on any prefix mismatch as well.

## Measured results

| Metric | Result |
| --- | --- |
| Completed programs | **24/24 matched** |
| Checks after each push, before finalization | **1,405/1,430 matched (98.3%)** |

Both parsers receive the four official `streaming` fixtures at their original
`chunks.json` boundaries. The 16 grammar/evaluation programs and four demo
programs are split every seven Unicode code points. The last push is measured
separately from finalization, even when the offsets are identical.

We compare declaration counts (including repeated names), incomplete flags,
unresolved and orphaned names, error codes, root presence and a traversal of
component types. This does **not** compare every property, binding, pixel or
interaction. The conformance and interaction tests cover different behavior.

## Mid-stream parity work

The parser implements these streaming behaviors:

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

## Where results differ

25 pushes differed. For example, the multiline ternary can temporarily omit
a `Text` node and surface an early type error. In the joined-fences case,
root presence and the incomplete flag can differ while the fence is arriving.
The command prints representative offsets and fields so these can be inspected.

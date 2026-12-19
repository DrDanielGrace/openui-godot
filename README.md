# StreamScope | The final test passed. Rewind.

**All 24 programs finished with matching results. Nine disagreements lasted just one character and escaped four sampling schedules.** StreamScope shows where a streaming UI parser disagrees with a second implementation, then checks Savant's claims against both engines.

**4,097,710 input tokens in one completed SubQ Savant 1.4 request.** The [six-schedule audit](streamscope-words.json) included both engines' observations at 24,088 intermediate checkpoints plus final states, selected source code, tests and the specification. We supplied four positions. Savant correctly identified the affected field and whether checking word endings would catch it in all four. At `@Set(` the word ends after `t`; inside `@SetCamera` it does not. The recorded disagreement at `@Set` disappears one character later.

The 4.10M figure is the provider-reported input of that single completed request. A previous six-schedule attempt hit its output limit; we narrowed the follow-up to verifying specific positions. Separate discovery and test-generation calls below are not added to this figure. Local deterministic checks, not model output, establish the counts.

## Find the blind spots

Open the [standalone replay](index.html) by downloading the raw file and opening it in a browser. Compare the three adjacent positions in each example. Switch to **Replay the probes** to step through new inputs. These are saved results: no key or live server required.

![StreamScope blind spots](streamscope-deep.png)

### How much did we miss?

[Five schedules](streamscope-deep.json) in one **3,886,376-input-token** SubQ Savant 1.4 request: 22,736 paired intermediate checkpoints across 24 programs. Savant was asked to find three isolated cases in different files, with a hint to inspect builtin names. It returned three valid locations. The exhaustive checker, not the model, enumerated the complete set.

- Replaying every Unicode code point found 187 differing intermediate positions after correcting the root metric. Four coarser checks (2, 3, 4 and 7 code points per push; four fixtures keep their supplied boundaries at 3 and 7) jointly missed 62 of those. Nine matched on both adjacent characters. Comparing identical prefixes across schedules found no history-dependent change in these seven fields.
- In a separate follow-up, a sixth schedule pushed after ASCII word runs and at stream end. It caught five of those nine. The other four ended inside longer names like `@SetCamera`. Checking the end of `@` names and the point before a lowercase-to-uppercase transition covers all nine at 46 selected positions **in retrospect**. That is a projection on the same trace, not a held-out benchmark, a speed measurement or a substitute for the full suite.
- Review the exact fields and surrounding characters. A missing unresolved-name entry does not necessarily mean the engine executed or even resolved the call. The checks show a difference, not which engine is correct.

## A separate test-generation run

**One split out of 38. Savant called it before the replay.**

Send `@Coun` and both parsers report an unresolved name. Add `t` and only the OpenUI reference reports `Count`. Add `(` and they agree again. A test of the completed program never sees that disagreement.

![StreamScope replay at the predicted split](streamscope.png)

**Try it:** Switch to **Replay the probes**. Start at **Builtin name at edge**, press **Prev**, **Next**, **Next**, then **Finish stream**. Try the conditional example to see a missing Text node. The page shows recorded data, not live model calls or rendered pixels.

## What Savant did

StreamScope adds a development tool to this existing OpenUI Godot port. One SubQ Savant 1.4 request (959,322 input tokens) included both complete sets of paired checkpoints, selected Godot and reference sources, the language spec, two libraries and the comparison tools. Savant received passing cases alongside differences, not just a list of failures. It proposed four new two-part inputs, a split and a field expected to disagree for each. Those new runs were not in the prompt. The prompt suggested families of examples and asked for a root measurement check. This is a guided case study, not a blind benchmark or proof shorter prompts cannot work.

- **Before:** all 24 finished programs matched in both schedules. At 7 code points per push, 25 of 1,430 intermediate checks differed. At 3, 90 of 3,312 differed. Four fixtures use their own chunk boundaries in both. These counts overlap; they are not unique bugs.
- **Measurement check:** the old comparator tested a non-null internal value instead of the published root. Comparing the published root left 20 and 50 differing checkpoints, respectively. The replay retains the raw counts. No parser was patched.
- **New tests:** all four predicted fields differed at the proposed first split, with matching error-free Stack roots at the end. Testing all 170 possible nonempty two-part splits across those four programs produced matching endings. Only split 30 of 38 triggered the predicted unresolved-name difference in the `@Count` case. Read [the saved answer and replays](streamscope.json).

The checks compare statement count, incomplete flag, unresolved names, orphans, error codes, root presence and component type order. They do not compare all values or prove a particular implementation is wrong. Code locations and explanations are model hypotheses. The bundled language document identifies itself as 1.1; the fixtures are labeled 1.0.

## Reproduce the replay

Node 20+, Godot 4.8 and the pinned reference package. From this checkout, set `GODOT` to your Godot binary if the macOS launcher is unavailable.

```bash
npm install --prefix tools --ignore-scripts --no-package-lock
node tools/streamscope.mjs --check
node tools/render-scope.mjs
```

`--check` replays the saved proposals and original schedules locally, checks the input digest and compares results to the snapshot. It does not authenticate API usage. To run a fresh analysis in a separate checkout, first check pricing and quota and set `SUBQ_API_KEY` privately. Review `.streamscope/answer.json` before replay. Generated input is treated as fixture text, never as shell commands. Replay overwrites the snapshot. Results may vary.

```bash
node tools/streamscope.mjs --capture
node tools/streamscope.mjs --live
node tools/streamscope.mjs --replay
node tools/render-scope.mjs
```

Built on [OpenUI](https://github.com/thesysdev/openui), its language documentation and fixtures, and `@openuidev/lang-core` 1.3.0 (Thesys Inc., MIT). Reference parser source used for the request comes from the package's source maps. The Godot port itself does not need Node or Savant.

### Rebuild the larger audit

`node tools/streamscope.mjs --dense-check` replays the five recorded schedules locally. The comparison checks the same input strings, seven normalized fields, both neighboring positions, the final result, and absence from every coarser schedule. Matching snapshots do not authenticate the provider. The optional live commands below can consume millions of input tokens each. Use a fresh checkout and check current quota first. Only use trusted public fixture data; the live commands send source, fixture and trace text to SubQ.

```bash
node tools/streamscope.mjs --capture
node tools/streamscope.mjs --dense-capture
node tools/streamscope.mjs --dense-live
node tools/streamscope.mjs --dense-review
node tools/render-scope.mjs
```

For the six-schedule offline verification use `node tools/streamscope.mjs --word-check`. To repeat just the six-schedule model request, run `--capture` then `--dense-capture` as above to prepare the five base traces; then:

```bash
node tools/streamscope.mjs --word-capture
node tools/streamscope.mjs --word-live
node tools/streamscope.mjs --word-review
node tools/render-scope.mjs
```

The viewer prefers the six-schedule snapshot if present. Live answers can vary. An earlier five-schedule connection also ended before the response could be saved; only completed responses are shown.

---

# openui-godot

**A pure GDScript OpenUI Lang 1.0 engine + native Godot 4 renderer.** Zero Node, zero Python, zero WebView, zero bridge — streaming AI-generated UI straight into real `Control` nodes and a diegetic in-world 3D holoscreen.

```bash
git clone https://github.com/DrDanielGrace/openui-godot
cd openui-godot
./run-demo.sh    # requires Godot 4.8 — launches the demo immediately
```

![3D Planet Studio — Midnight Flight Deck](docs/screenshots/1_planet_midnight.png)
![Warm Archival Paper theme hot-swap](docs/screenshots/2_planet_paper.png)
![Native vector charts + SVG + scatter showcase](docs/screenshots/3_charts_svg.png)
![RPG Merchant & Loadout HUD](docs/screenshots/4_shop_hud.png)

## Conformance

| Suite | Result |
|---|---|
| Level 1 — official OpenUI 1.0 program/validation fixtures | **64/64 passing** |
| Level 2 — official interaction fixtures | **12/12 passing** |
| Builtin functions — concrete assertions for all 73 | **101/101 passing** |
| Streaming skeleton placeholders | **7/7 passing** |
| UI smoke (95 components, 3 themes, reactive bindings, URL security) | **30/30 passing** |
| Selected fields vs `@openuidev/lang-core` 1.3.0 — [details](docs/STREAM_EQUALITY.md) | **24/24 completed programs · 1,405/1,430 pushes (98.3%)** |
| Streaming benchmark — [details](docs/BENCH.md) | **p50 0.22 ms eval / 11 ms parse per push (200 stmts)** |
| CI — `.github/workflows/tests.yml` runs headless on Linux | ✅ |

**Coverage: 95 native Godot 4 components and 73 builtin functions — every one a real implementation, zero stubs.** Full list: [docs/COVERAGE.md](docs/COVERAGE.md).

Run them yourself (headless, no display needed):

```bash
./run-demo.sh --headless --script res://tests/run_conformance.gd
./run-demo.sh --headless --script res://tests/run_interactions.gd
./run-demo.sh --headless --script res://tests/run_functions.gd
./run-demo.sh --headless --script res://tests/run_streaming_placeholders.gd
./run-demo.sh --headless --script res://tests/run_ui_smoke.gd
# Optional comparison only, requires Node 20+:
npm install --prefix tools --ignore-scripts
node tools/stream_equality.mjs
```

## Try the demo

```bash
./run-demo.sh          # launches the 3D Planet Studio demo
```

Presets stream real OpenUI Lang 1.0 into a **2D HUD dock and an in-world 3D holoscreen simultaneously**. Every preset is a deterministic local stream you can replay with **⟳ Replay Stream** — no key needed. One optional mode uses a real model:

1. **3D Planet Studio** — sliders bind `$sun_elevation` and `$thruster_power` and drive the procedural planet scene live: sun position and sky lighting, thruster plume intensity on the orbital satellite, bloom, plus a red-alert mode and camera moves — all through custom `@SetWorldLight` / `@SetCamera` / `@SetThrusters` / `@SetAlertMode` actions. Drag the sliders in the streamed panel itself and watch the world react.
2. **RPG Merchant & Loadout HUD** — reactive `$credits`, `@Set` buy/equip actions, `RadarChart` loadout comparison, table.
3. **Native Vector Charts & SVG Showcase** — all six `_draw()` charts + full native SVG primitives (`Svg`/`Circle`/`Path`/`Polygon`/`SvgText`), `ScatterChart`, click-to-flip `Flashcard`, confetti `Celebration` + Tabs, Accordion, Table, TodoList, Form, CodeBlock, Markdown.
4. **Live AI Prompt** — the one non-preset mode: streams from a real gateway if a key is configured (`THESYS_API_KEY`, `NEBIUS_API_KEY`, `OPENAI_API_KEY`, or local `OLLAMA_URL` — see `.env.example`), otherwise falls back to a prompt-matched local stream. Keys are read from `.env`, never committed.

Extras in the top bar: **3-theme hot-switch** (◐ Midnight / ☀ Paper / ◆ Emerald — flips both the 2D HUD *and* the 3D holoscreen without losing reactive `$state`), surface mode (**Dual 2D + 3D** / **3D Holoscreen Focus** / **2D HUD Focus**), a live `<> OpenUI Lang` source inspector with an FPS/statements/errors pill, and **⟳ Replay Stream**. While a program streams, incomplete containers render as shimmering themed **skeleton placeholders** that resolve into real controls the moment their statements complete. Right-drag orbits the scene, scroll zooms, and the holoscreen panel itself is *clickable* — a raycast-to-UV mapper pushes real pointer input into its SubViewport.

## Using it in your own project

Copy `addons/openui/` into any Godot 4.8+ project:

```gdscript
const Library = preload("res://addons/openui/core/openui_library.gd")
const Renderer = preload("res://addons/openui/ui/openui_renderer.gd")

var lib = Library.load_from_file("res://addons/openui/spec/standard_library.json")
var renderer = Renderer.new(lib)
add_child(renderer)

renderer.world_command.connect(_on_world_command)   # custom @Actions -> your game
renderer.state_changed.connect(_on_state_changed)   # live $variable updates

# batch or streaming, identical results:
renderer.render_program(oui_text)
# renderer.push_chunk(delta); renderer.end_stream()
```

Drop in `OpenUIWorldScreen3D` to project the same renderer onto a framed 3D glass panel with full raycast pointer input.

## Architecture

```
addons/openui/
  core/   openui_library.gd    LibrarySpec loader (slot/binding/action props)
          openui_lexer.gd      §1.2 fences, §1.4 statements, §4 implicit closing
          openui_parser.gd     batch + push_chunk streaming, §7 merge_patch, serialize
          openui_evaluator.gd  ECMA-262 coercions, 73 builtins, §8.2 recovery
          openui_runtime.gd    reactive $state, @Set/@Run/@OpenUrl, host events
  ui/     openui_theme.gd      Midnight Flight Deck Theme (programmatic)
          openui_charts.gd     6 pure _draw() vector charts, zero libraries
          openui_renderer.gd   95-component native Control renderer + skeletons
  net/    openui_gateway_client.gd   pure HTTPClient SSE streamer (no bridge)
          openui_demo_streamer.gd    token-by-token local replay
  3d/     openui_world_screen_3d.gd  SubViewport->emissive panel + raycast input
  spec/   standard_library.json      95 components + world-director actions
demo/     hangar_world.gd / cockpit_sfx.gd / main.gd+tscn / showcase/*.oui
tests/    run_conformance / run_interactions / run_functions / run_streaming_placeholders / run_ui_smoke
tools/    stream_equality.mjs / stream_dump.gd / bench.gd / capture_docs.gd
```

Security notes: `@OpenUrl` only ever opens `https://` URLs (`javascript:`, `file:` and friends are blocked), API keys stay in `.env`, and the renderer never instantiates non-Control nodes.

## Requirements

- Godot **4.8-stable** (tested on `4.8.stable.official.6b1d9928d`, macOS arm64)
- No other dependencies.

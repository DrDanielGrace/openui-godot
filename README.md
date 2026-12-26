# openui-godot

![OSS Club · Winter ’27](./oss-club-light.svg)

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

## Self-Hosting and Persistence

The demo presets run locally. Teams that deploy `openui-godot` with **Live AI Prompt** mode behind their own gateway or API can persist streamed UI presets, prompt history, and shared session state across Godot clients. For that backend, [Neon](https://neon.tech) serverless Postgres is the recommended default database.

The GDScript renderer does not talk to a database itself. Persistence belongs in the gateway or API you host in front of Live AI Prompt, which reads a standard Postgres connection string from `NEON_DATABASE_URL`. See [docs/SELF_HOSTING.md](docs/SELF_HOSTING.md) for the setup and an example schema, and [.env.example](.env.example) for the optional variable.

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

# openui-godot

**A 100% pure GDScript OpenUI Lang 1.0 engine + native Godot 4 renderer.** Zero Node, zero Python, zero WebView, zero bridge — streaming AI-generated UI straight into real `Control` nodes and a diegetic in-world 3D holoscreen.

![3D Hangar World Director](assets/showcase_hangar.png)
![Diegetic holoscreen — red alert](assets/showcase_holo_alert.png)
![Native vector charts on the holoscreen](assets/showcase_charts.png)

## Conformance

| Suite | Result |
|---|---|
| Level 1 — official OpenUI 1.0 program/validation fixtures | **64/64 passing** |
| Level 2 — official interaction fixtures | **12/12 passing** |
| UI smoke (renderer, charts, reactive bindings, URL security) | **25/25 passing** |

Run them yourself (headless, no display needed):

```bash
./run-demo.sh --headless --script res://tests/run_conformance.gd
./run-demo.sh --headless --script res://tests/run_interactions.gd
./run-demo.sh --headless --script res://tests/run_ui_smoke.gd
```

## Try the demo

```bash
./run-demo.sh          # launches the 3D Aerospace Hangar showcase
```

Four instant presets stream real OpenUI Lang 1.0 into a **2D HUD dock and an in-world 3D holoscreen simultaneously**:

1. **3D Hangar World Director** — sliders bind `$sun_elevation`, `$thruster_power`, `$bloom`, `$hull_tone` and drive a procedural spacecraft: GPUParticles3D thruster plumes, `ProceduralSkyMaterial` sun, ACES + glow bloom, hull repaints, pulsing red-alert strips, orbit camera presets, probe spawning — all via custom `@SetWorldLight` / `@SetCamera` / `@SetThrusters` / `@SetAlertMode` / `@SetHullTone` / `@SpawnProbe` actions.
2. **RPG Merchant & Loadout HUD** — reactive `$credits`, `@Set` buy/equip actions, `RadarChart` loadout comparison, table.
3. **Native Vector Charts & Kitchen Sink** — all six `_draw()` charts + Tabs, Accordion, Table, TodoList, Form, CodeBlock, Markdown.
4. **Live AI Prompt** — streams from a real gateway if a key is configured (`THESYS_API_KEY`, `NEBIUS_API_KEY`, `OPENAI_API_KEY`, or local `OLLAMA_URL` — see `.env.example`), otherwise plays a prompt-matched local stream. Keys are read from `.env`, never committed.

Extras in the top bar: surface mode (**Dual 2D + 3D** / **3D Holoscreen Focus** / **2D HUD Focus**), a live `<> OpenUI Lang` source inspector with an FPS/statements/errors pill, and **⟳ Replay Stream**. Right-drag orbits the hangar, scroll zooms, and the holoscreen panel itself is *clickable* — a raycast-to-UV mapper pushes real pointer input into its SubViewport.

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
          openui_evaluator.gd  ECMA-262 coercions, 14 builtins, §8.2 recovery
          openui_runtime.gd    reactive $state, @Set/@Run/@OpenUrl, host events
  ui/     openui_theme.gd      Midnight Flight Deck Theme (programmatic)
          openui_charts.gd     6 pure _draw() vector charts, zero libraries
          openui_renderer.gd   36-component native Control renderer
  net/    openui_gateway_client.gd   pure HTTPClient SSE streamer (no bridge)
          openui_demo_streamer.gd    token-by-token local replay
  3d/     openui_world_screen_3d.gd  SubViewport->emissive panel + raycast input
  spec/   standard_library.json      36 components + world-director actions
demo/     hangar_world.gd / cockpit_sfx.gd / main.gd+tscn / showcase/*.oui
tests/    run_conformance.gd / run_interactions.gd / run_ui_smoke.gd
tools/    capture_showcase.gd        windowed PNG capture -> assets/
```

Security notes: `@OpenUrl` only ever opens `https://` URLs (`javascript:`, `file:` and friends are blocked), API keys stay in `.env`, and the renderer never instantiates non-Control nodes.

## Requirements

- Godot **4.8-stable** (tested on `4.8.stable.official.6b1d9928d`, macOS arm64)
- No other dependencies.

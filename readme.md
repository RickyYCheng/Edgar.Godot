# Edgar.Godot

> [!IMPORTANT]
> **Development version, not yet on the Asset Library.** [Asset Library #3770](https://godotengine.org/asset-library/asset/3770) lists version 0.5.9 for Godot 4.5. The installation and kernel API below describe the source in this repository.

## Overview

Edgar.Godot brings [Edgar-DotNet](https://github.com/OndrejNepozitek/Edgar-DotNet) level generation to Godot. Connect rooms in a `*.edgar-graph`, supply [Godot 2D scenes](addons/edgar.godot/reference.md#godot-2d-scenes) (`.tscn` / `.scn`) or Tiled maps (`.tmx` / `.tmj`), and get a layout you can render on `TileMapLayer`. Both editions use the same nodes, scenes and public GDScript API.

## Play Pip's Isles

Open this checkout with standard Godot 4.8, let the editor import the assets, then press **F5**. Sail with **WASD** or a click, collect the stars and press **G** to generate another route. Switch demonstrations with **1–7**. [Example scenes and controls](examples/README.md) · [Plugin guide](addons/edgar.godot/reference.md) · [Vest tests](tests/README.md)

![Pip's Isles running in Godot](docs/images/minimap.png)

All artwork is hand-authored SVG. The examples and Vest are included in a Git checkout. The Asset Library archive and plugin ZIPs contain only the selected Edgar installation.

## Quick Start

Choose **one** ZIP. To make them locally from a checkout, run `pwsh -File ./packaging/build.ps1 -OutputDirectory ../edgar-packages` with PowerShell 7 and a fresh destination. The checkout contains both source trees for development but always uses GDScript.

| Package | Requirements |
|---|---|
| **`edgar.godot-gdscript.zip` (default)** | Standard Godot or Godot .NET. Only the GDScript kernel. No SDK or build needed. |
| `edgar.godot-managed.zip` | Godot .NET and a compatible .NET SDK. Only the C# kernel. Build your project assembly before use. The [sample host](edgar.godot.csproj) targets `net10.0` with `Godot.NET.Sdk/4.6.3`. |

1. Close Godot. If switching editions or upgrading from the old C# plugin (#3770), remove **only** the old `addons/edgar.godot/` directory. Never merge the two packages. Keep your scenes, graphs, other addons and project files.
2. Copy the ZIP's inner `addons/edgar.godot/` directory to `res://addons/edgar.godot/`. If C# sources changed or were removed, clean and rebuild the affected .NET project to drop stale classes.
3. Open Godot, wait for import, then enable **Edgar.Godot** under **Project Settings → Plugins**.

Each installation binds just its packaged kernel. A missing or incompatible kernel is an error. Installing .NET or a GDExtension cannot change the binding. Native is a [local source integration for users who build the extension themselves](packaging/README.md#native), not a download.

### Generate a layout

Assign your graph to **Level** on `EdgarRenderer2D` or `LoadableEdgarRenderer2D`. Click **Generate Layout**, then **Rerender Layout**. For runtime use, enable **Generate On Ready** or call `renderer.generate_and_render()`. Failure leaves the previous layout in place. See [renderer settings and scripting](addons/edgar.godot/reference.md#renderer-backend). `Edgar/kernel/edgar_kernel_proxy` controls only room template loading.

### Check which kernel ran

For an existing renderer, check `renderer.generator.get_backend()` when `renderer.generator` is non-null.

To check a specific call, pass an imported graph resource, such as the sample project's [two-room graph](examples/shared/scene_2d_graph.edgar-graph), to this function:

```gdscript
func make_layout(level: Resource) -> Dictionary:
	var generator := EdgarGodotGenerator.from_resource(level)
	if generator == null:
		push_error("Check the graph, templates and installed kernel.")
		return {}
	print("Bound kernel: ", generator.get_backend())
	var layout := generator.generate_layout_with_seed_injection(42)
	if layout.is_empty():
		push_error("Layout generation failed.")
		return {}
	print("Generated rooms: ", layout.rooms.size())
	return layout
```

Only a nonempty result from the generator confirms generation.

## Core Features
- 🗺️ Converts **Godot scene** or **[Tiled](https://www.mapeditor.org/) map files** into Godot-compatible templates, complete with metadata for procedural map generation. 
- ⚙️ Custom `JSON` room graph format (`*.edgar-graph`) for defining room connectivity.
- 📝 **Visual Graph Editor**: Built-in editor for designing room graphs with layer-based room categorization and per-graph layer management.
- 🔄 Generate `Dictionary` layouts with C#, GDScript or a compatible GDExtension.
- [Layer rendering and streaming](addons/edgar.godot/reference.md#built-in-renderers) with marker callbacks, pivot placement and manual, target or viewport activation.
- 🌑 **Fog of War (FOW)**: Dynamic visibility system that reveals explored areas while hiding unexplored regions.
- 🗺️ **Minimap**: Real-time minimap display for navigation and overview of generated dungeons.

![Edgar Designer](docs/images/edgar_designer.png)
> Edgar Designer

![Lantern Watch](docs/images/lantern-watch.png)
> [Fog of war](addons/edgar.godot/reference.md#fog-of-war) with shared exploration and a [custom minimap](addons/edgar.godot/reference.md#minimap).

## Meta Reference

The [YATI](https://github.com/Kiamo2/YATI) runtime is bundled via `preload`. The separate addon is optional and can coexist with Edgar.Godot. Use [YATI's custom properties](https://github.com/Kiamo2/YATI/blob/main/Reference.md) (e.g. `godot_node_type`, `godot_group`) directly in Tiled.

For Edgar.Godot-specific fields, see [reference](addons/edgar.godot/reference.md).

## Kernel API

Use `EdgarGodotGenerator` for shared input and result validation. Direct calls to internal adapters don't provide the same checks. With resolved template dictionaries, you can skip graph import and rendering:

```gdscript
var generator := EdgarGodotGenerator.cons(nodes, edges, layers)
if generator:
	generator.inject_seed(42)
	var layout := generator.generate_layout()
	if not layout.is_empty():
		print(generator.get_backend(), ": ", layout.rooms.size(), " rooms")
```

- `cons(nodes, edges, layers)` defaults to `0, -1, -1` for `minimum_room_distance`, `room_template_repeat_mode_default` and `room_template_repeat_mode_override`. Pass all six arguments to override them.
- `from_resource(level)` resolves template names through `EdgarGodot.get_proxy()` or, without a proxy, the scene root's `metadata/lnk`. `resource_valid(level)` only checks the graph marker.
- The optional seventh `cons` argument or second `from_resource` argument only asserts the installed kernel ID. A different ID is rejected.
- Both factories return `null` on failure. A bare `EdgarGodotGenerator.new()` is uninitialized. Generation is **synchronous** and returns `{}` on failure. `inject_seed(seed)` sets the seed without generating; `generate_layout_with_seed_injection(seed)` does both on the same instance. The same 32-bit seed need not produce identical layouts across kernels.

Repeat modes are `-1` (unspecified), `0` (allow), `1` (no immediate repeat), `2` (no repeat). Priority is graph override, node setting, graph default, then kernel default (`2`).

### Kernel sources

The [pure GDScript algorithm](addons/edgar.godot/kernel/edgar.gdscript/edgar/) lives in this repository at `addons/edgar.godot/kernel/edgar.gdscript/edgar/`. It works with in-memory room graphs and returns `LayoutGrid2D` without the plugin UI, renderer or main scene. The [adapter](addons/edgar.godot/kernel/edgar_gdscript_generator.gd) handles editor integration; the algorithm scripts don't need `@tool`. Keep the [LICENSE](addons/edgar.godot/kernel/edgar.gdscript/LICENSE) in the parent directory when redistributing the algorithm. Keep only one copy of the global classes in a project.

For the public dictionary API without the editor tools, keep the selected ZIP's entire `addons/edgar.godot/kernel/` including `edgar_binding.gd`, UIDs and licenses. Avoid older bindings that register the same public names.

[Examples](examples/) · [Kernel tests](tests/kernel_contract/README.md) · [Test guide (中文)](tests/README.md) · [GDScript benchmarks (中文)](benchmarks/README.md) · [GDScript algorithm guide (中文)](docs/gdscript-port.md) · [Kernel interoperability and proposed frame slicing (中文)](docs/kernel-interop.md)

Edgar.Godot © 2025 RickyYC ([MIT](LICENSE)). Kernel licenses by edition: [Edgar.Aot](addons/edgar.godot/kernel/edgar.aot/LICENSE) and [Edgar.GDScript](addons/edgar.godot/kernel/edgar.gdscript/LICENSE), © 2018 Ondřej Nepožitek.

## Roadmap

### Primitives
- [x] Runtime external loading for tmx/tmj files
  - [x] Remove bundled `YATI` addon version

### Godot 2D
- [x] Godot 2D Scene Support — Alternative to Tiled files for room definitions
  - [x] Add proxy support to customize loading procedures
  - [x] Add `*.tscn/*.scn` support for main screen graph-edit
  - [x] Add edgar extractor for godot scenes
  - [x] Make proxy suitable for processing scenes

### Godot 3D (experimental)
- [ ] 3D Renderer Support — Integration with GridMap and other 3D tile systems

### Edgar-Dotnet Functionalities
- [x] Cover `Edgar-Dotnet`'s minimun room distance
- [x] Cover `Edgar-Dotnet`'s repeat mode for rooms
- [ ] Simplify `Edgar-Dotnet` corridor design

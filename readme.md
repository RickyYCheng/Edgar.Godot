<p align="center">
  <img src=".github/banner.png" width="640" alt="Edgar Dungeon Generator. The Vault's seven rooms in the graph editor and in the generated dungeon.">
</p>

<h1 align="center">Edgar.Godot</h1>

Edgar.Godot is a procedural level generator for Godot. It combines a **room graph** with **handcrafted room templates** to create different layouts that preserve the routes, branches and shortcuts you design.

<p align="center">
  <a href="#installation">Installation</a> ·
  <a href="#graph-editor">Graph editor</a> ·
  <a href="#async-generation">Async generation</a> ·
  <a href="#examples">Examples</a> ·
  <a href="addons/edgar.godot/reference.md">API reference</a>
</p>

![A room graph on the left and a generated dungeon on the right. Matching numbers show how the layout preserves each connection.](.github/secret-passages.png)

The graph defines which rooms connect. Templates define their shapes, doors and contents. Edgar picks compatible templates, aligns their doors and joins rooms directly or through corridors. Change the seed to try a different floor plan with the same connections.

The generator returns room positions, outlines, transformations and door connections. You choose how to render them.

- **2D** — Use `EdgarRenderer2D` to paint Godot or Tiled room templates onto `TileMapLayer` nodes.
- **3D** — Map the floor plan onto the XZ plane in your own renderer. For each room, instantiate the matching `Node3D` scene and apply the room's position and orientation.

| [Room streaming](addons/edgar.godot/reference.md#streaming) | [Fog of war and minimaps](addons/edgar.godot/reference.md#fog) |
| --- | --- |
| ![The player's room and three neighbors are loaded. Dashed outlines mark unloaded rooms.](.github/room-streaming.png) | ![The current room is lit, the previous room is shaded and the minimap remembers the explored route.](.github/fog-of-war.png) |
| Preload rooms a few doors ahead of each player. Keep rooms inside the camera view or an `Area2D` loaded. Set an unload delay or supply your own rules. | Reveal a circle around the player or let walls block sight. A clickable minimap can share the world's exploration history at a lower resolution. |

For **multiplayer**, extend the renderer to receive a seed or a complete layout. Your game decides [which actors share a room](addons/edgar.godot/reference.md#room-interest) and whose [fog data](addons/edgar.godot/reference.md#fog-data-and-saves) to share. The [network examples](examples/shared/network/README.md) use Godot RPCs and handle packet limits, retries and delivery outside the plugin.

## Installation

Get Edgar.Godot from the Godot Asset Library ([GDScript](https://godotengine.org/asset-library/asset/5675) or [C#](https://godotengine.org/asset-library/asset/3770)), the [Godot Asset Store](https://store.godotengine.org/) or the [latest release](https://github.com/RickyYCheng/Edgar.Godot/releases/latest). Install one edition.

The GDScript edition runs in standard Godot. For C#, build the project in Godot .NET first. The optional [C++ kernel](https://github.com/RickyYCheng/Edgar.GDExtension) builds separately. After importing the project, enable **Edgar.Godot** in **Project Settings → Plugins**.

A source checkout uses GDScript by default. To use C# from source, keep the managed sources in the plugin and replace the contents of [edgar_binding.gd](addons/edgar.godot/kernel/internal/edgar_binding.gd) with [managed.gd.in](tests/integration/kernel_backends/managed.gd.in). Keep the binding’s UID, build with dotnet and reopen the project. Both editions use the same generator API.

## Upgrading existing graphs

Edgar now reads and writes `.edgar-graph` as a Godot resource. For projects that still have `.edgar-graph.import` files, close the editor and run this once from the project directory after updating the plugin.

```sh
godot --headless --script res://addons/edgar.godot/editor/internal/migrate_graphs.gd
```

The command moves the original UID into a `.edgar-graph.uid` file, verifies it and removes only the corresponding old importer sidecar. It leaves the graph JSON untouched. Commit the sidecar changes with your project. If a conflicting UID is reported, check both files before retrying.

## Graph editor

Create an **EdgarGraphResource** in the FileSystem dock or choose **New** in Edgar. Open the `.edgar-graph` file to edit its rooms and templates. The Inspector exposes room spacing and template repetition. The editor saves directly to the JSON source, which you can also `load` or `preload` in GDScript. No separate JSON plugin is required.

Use **Save** in Edgar or the Inspector to write both the canvas and Inspector edits. If the graph changed on disk, use **Save Resource As** in the Inspector to keep a separate copy of your draft. If the source disappears or the plugin is disabled during a conflict, the Inspector receives an unsaved copy of the draft. Enable Edgar to save it as an `.edgar-graph` file.

Connect rooms by dragging between their ports. Assign a layer to each room to control which templates it can use. In [the graph below](examples/shared/dungeon/vault.edgar-graph), **Chambers** provides three room templates and **Passages** provides the corridors.

![The Edgar workspace with template layers on the left and seven connected rooms on the canvas. The anchor marks Entry as the layout pivot.](.github/vault-editor.png)

- Select a room and enable **Pivot** to place its anchor at the layout origin. Choosing another pivot clears the previous one.
- Right-click a connection and choose **Insert corridor**. Click the line to edit the corridor or its link icon to expand it. Use the collapse button in the corridor title bar to fold it back into the line.
- Use **Flip sides** to move a connection to the other side of each room. Rearranging the graph leaves the generated layout unchanged.
- Right-click a folded corridor and choose **Replace with direct connection** to keep the rooms linked, or **Delete corridor and disconnect** to break the link.

### Your first level

1. **Make a room.** Choose **Project → Tools → Create Edgar Room Template Scene 2D**. Assign a tile set to `col` and paint the floor. Under `lnk`, mark the boundary and add doors on opposite walls. Save the scene.
2. **Connect two rooms.** In **Edgar**, choose **New** and save an `.edgar-graph` file. Use **Add template** to put the scene in the first layer. In the Inspector, set **Room Template Repeat → Default** to **Allow Repeat** so both rooms can use it. Click **Add room** twice, drag between the ports and save.
3. **Render the level.** Add an `EdgarRenderer2D` and a `TileMapLayer` named `col` to your scene. Give `col` the same tile set. Assign the graph to **Level**, add `col` to **Tile Map Layers** and enable **Generate On Ready**.

**Seed** gives repeatable layouts. To roll a new floor, call `renderer.generate_and_render(randi())`. Save the seed if you want to replay the floor. An explicit seed leaves the Inspector value unchanged.

## Async generation

Leave **Generate On Ready** off and use `await` to spread the search across frames. This example gives each step up to 64 iterations and a target of 2 milliseconds.

```gdscript
extends Node2D

func _ready() -> void:
	var renderer: EdgarRenderer2D = $EdgarRenderer2D
	var success := await renderer.generate_and_render_async(7, 64, 2)
	if not success:
		push_warning("Edgar could not build the level.")
```

Edgar checks the time between operations and paints the tiles once the search succeeds. For manual stepping, cancellation and the `generation_finished` signal, see [Frame budgets](addons/edgar.godot/reference.md#frame-budgets).

## Examples

Open this repository in Godot 4.8 and press **F5** to launch the [example browser](examples/examples.tscn). Use **Tab** or **1–7** to switch examples.

To run one example, open its scene below and press **F6**. To try it in a project with Edgar installed, copy its folder and [`shared`](examples/shared) into `res://examples/`. The examples use a 1280 × 720 viewport with **Canvas Items** stretch mode.

| Key | Example | What to try |
| --- | --- | --- |
| **1** | [The Vault](examples/minimap/the_vault.tscn) | Press **M** to see the level in the banner. Click the minimap to walk. |
| **2** | [Lantern Light](examples/fog_of_war/lantern_light.tscn) | Turn a corner and watch explored rooms dim on the map. |
| **3** | [Room by Room](examples/streaming/room_by_room.tscn) | Press **T** to tune when rooms load and unload. |
| **4** | [The Belfry](examples/physics_streaming/the_belfry.tscn) | Press **F** to follow a beetle across Tiled rooms. Watch collision load independently of scenery. |
| **5** | [Secret Passages](examples/random_graph/secret_passages.tscn) | Click a card to walk there. Press **L** for a new layout or **G** for new connections. |
| **6** | [The Old Mine](examples/scene_rooms/the_old_mine.tscn) | Explore two Godot room scenes. Press **V** to fold away the chart and reopen it to see where you've been. |
| **7** | [Two Wicks](examples/multiplayer/two_wicks.tscn) | Run two instances. Press **H** to host and **J** to join. Split up, compare bat counts and press **Space** to strike. |

<details>
<summary>Run the tests</summary>

Run these commands from the project root with Godot 4.8. [Vest](addons/vest/LICENSE) is included.

```sh
godot --headless --import
godot --headless --script res://tests/run.gd
godot --headless --script res://tests/gdscript/run.gd
godot --headless --script res://tests/standalone.gd
```

The first two test runners cover the plugin and the solver. The standalone runner installs the GDScript edition in temporary projects and checks editor writes, restarts, runtime generation and incomplete installations. Append `-- minimal` to check scene startup with only Edgar and a two-room graph, or `-- plugin` to run the editor and example checks. All Godot subprocesses reuse the current executable and run headlessly.

To test the C# kernel from a source checkout, run `godot --headless --script res://tests/standalone.gd -- managed` with the .NET editor executable, a local dotnet SDK and cached NuGet packages. It builds an isolated C# installation and runs the managed and shared kernel checks without changing your project’s binding. Use `-- names` to test GDScript in a host that declares its own classes with names used inside the solver.

`tests/visual/preview.gd` is a separate, opt-in capture tool for an isolated graphical session. It requires an existing output directory and accepts zero-based example indices. The standard runners never start a graphical session.

</details>

[MIT license](LICENSE) · [Edgar-DotNet](https://github.com/OndrejNepozitek/Edgar-DotNet) · [YATI](addons/edgar.godot/third_party/yati/LICENSE)

<p align="center">
  <img src=".github/banner.png" width="640" alt="Edgar Dungeon Generator. The Vault's seven rooms in the graph editor and in the generated dungeon.">
</p>

<h1 align="center">Edgar.Godot</h1>

<p align="center">
  Build 2D dungeons and platformers from room graphs and handcrafted templates in Godot 4.8.
</p>

<p align="center">
  <a href="#installation">Installation</a> ·
  <a href="#your-first-level">Your first level</a> ·
  <a href="#graph-editor">Graph editor</a> ·
  <a href="#examples">Examples</a> ·
  <a href="addons/edgar.godot/reference.md">API reference</a>
</p>

![Secret Passages pairs numbered room cards with the matching rooms in the playable dungeon.](.github/secret-passages.png)

In **[Secret Passages](examples/random_graph/random_graph_test.tscn)**, two routes lead from the Forge (2) to the Gallery (4). One goes through the Shrine (3), the other through the Crypt (6). Follow the numbers to trace both routes in the dungeon on the right.

Open this project in Godot 4.8 and press **F5**, then **5** to play. Click a card to walk to that room. Press **L** to rearrange the dungeon while keeping both routes, or **G** to change the connections.

The **graph** defines which rooms connect. **Room templates** define their shapes, doors and contents. Edgar picks compatible templates, lines up their doors and paints the level onto Godot `TileMapLayer` nodes. You can build templates in Godot or Tiled.

## Installation

Download Edgar.Godot from the Godot Asset Library ([GDScript](https://godotengine.org/asset-library/asset/5675) or [C#](https://godotengine.org/asset-library/asset/3770)), or search for **Edgar.Godot** in the [Godot Asset Store](https://store.godotengine.org/). Install one edition and enable **Edgar.Godot** in **Project Settings → Plugins**.

The GDScript edition runs in the standard Godot editor. The C# edition requires Godot .NET. For the optional C++ kernel, follow the [Edgar.GDExtension build instructions](https://github.com/RickyYCheng/Edgar.GDExtension).

## Your first level

1. **Make a room.** Choose **Project → Tools → Create Edgar Room Template Scene 2D**. Assign a tile set to `col`, paint the floor and mark the boundary and doors under `lnk`. Save the scene.
2. **Connect two rooms.** In **Edgar**, choose **New** and save an `.edgar-graph` file. Use **Add template** to put the scene in the first layer. Set **Level Properties → Repeat Default** to **AllowRepeat** so both rooms can use it. Click **Add room** twice, drag between the ports and save.
3. **Render the level.** Add an `EdgarRenderer2D` and a `TileMapLayer` named `col` to your scene. Give `col` the same tile set. Assign the graph to **Level**, add `col` to **Tile Map Layers** and enable **Generate On Ready**.

## Graph editor

Open [`vault.edgar-graph`](examples/dungeon/vault.edgar-graph) to explore the graph in the banner. The **Chambers** layer offers three room templates. The **Passages** layer supplies the corridors between them.

![The Edgar workspace with the template layers on the left and all seven rooms of The Vault on the canvas. The pin marks Entry as the pivot.](.github/vault-editor.png)

- Right-click a connection and choose **Insert corridor**. Each corridor connects exactly two rooms.
- Click a corridor line to edit its properties. Click **+** to expand the corridor or **−** to fold it back into the line.
- Use **Flip sides** to change which side of each room the line attaches to. Moving rooms and flipping sides leave the generated layout unchanged.
- Right-click a folded corridor and choose **Replace with direct connection** to keep the rooms linked, or **Delete corridor and disconnect** to break the link.

## Generate across frames

To spread generation across frames, leave **Generate On Ready** off and call the renderer from the parent scene.

```gdscript
extends Node2D

func _ready() -> void:
    var renderer: EdgarRenderer2D = $EdgarRenderer2D
    renderer.seed = 7
    var success := await renderer.generate_and_render_async()
    if not success:
        push_warning("Edgar could not build the level.")
```

The [API reference](addons/edgar.godot/reference.md) covers frame budgets, custom rendering, room streaming and multiplayer fog.

## Examples

Run the [example browser](examples/examples.tscn) with **F5**. Press **Tab** to open the menu or use a number key to jump to a scene.

| Key | Example | What to try |
| --- | --- | --- |
| **1** | [The Vault](examples/minimap/minimap-test.tscn) | Press **M** to see the level in the banner. Click the minimap to walk. |
| **2** | [Lantern Light](examples/fog_of_war/fow-test.tscn) | Turn a corner and watch explored rooms dim on the map. |
| **3** | [Room by Room](examples/loadable/loadable_test.tscn) | Press **T** to tune when rooms load and unload. |
| **4** | [The Belfry](examples/custom_renderer/edgar_renderer_2d.tscn) | Climb ropes and jump between ledges in rooms built with Tiled. |
| **5** | [Secret Passages](examples/random_graph/random_graph_test.tscn) | Change the layout with **L** or the connections with **G**. |
| **6** | [The Old Mine](examples/scene_2d/scene_room_level_test.tscn) | Cross the doorway between two Godot room scenes. |
| **7** | [Two Wicks](examples/network/network_test.tscn) | Run two instances. Press **H** to host and **J** in the other to join and share sight. |

<details>
<summary>Run the tests</summary>

Run these commands from the project root with Godot 4.8. [Vest](addons/vest/LICENSE) is included.

```sh
godot --headless --import
godot --headless --script res://tests/run.gd
godot --headless --script res://tests/gdscript/run.gd
```

</details>

[MIT license](LICENSE) · [Edgar-DotNet](https://github.com/OndrejNepozitek/Edgar-DotNet) · [YATI](addons/edgar.godot/proxy/yati/runtime/LICENSE)

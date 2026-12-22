<h1 align="center">Edgar.Godot</h1>

<p align="center">
  Build 2D dungeons and platformers from room graphs and handcrafted templates in Godot 4.8.
</p>

<p align="center">
  <a href="#try-it">Try it</a> ·
  <a href="#installation">Installation</a> ·
  <a href="#your-first-level">Your first level</a> ·
  <a href="addons/edgar.godot/reference.md">API reference</a>
</p>

![Secret Passages shows a graph of seven rooms beside the playable dungeon generated from it. Matching numbers identify the same room in both views.](.github/secret-passages.png)

In **Secret Passages**, you can reach the Gallery (4) from the Forge (2) through either the Shrine (3) or the Crypt (6). Regenerate the layout and both routes stay intact.

The **graph** defines which rooms connect. **Room templates** define the shape, doors and contents of each room. Edgar picks compatible templates, fits them together and paints the result onto Godot `TileMapLayer` nodes. Templates can be Godot scenes or Tiled maps.

## Try it

Open this repository in Godot 4.8 and press **F5** to launch the [example browser](examples/examples.tscn), then **5** for [Secret Passages](examples/random_graph/random_graph_test.tscn). Press **L** to rearrange the same rooms, **G** to generate new connections or **R** to replay the current layout. Click a room card to walk there.

Press **Tab** to explore all seven examples, including [a side-scrolling platformer](examples/custom_renderer/edgar_renderer_2d.tscn), [a clickable dungeon map](examples/minimap/minimap-test.tscn), [fog of war on the world and minimap](examples/fog_of_war/fow-test.tscn), [room streaming](examples/loadable/loadable_test.tscn) and [shared sight in co-op](examples/network/network_test.tscn).

## Installation

Download Edgar.Godot from the Godot Asset Library ([GDScript](https://godotengine.org/asset-library/asset/5675) or [C#](https://godotengine.org/asset-library/asset/3770)), or search for **Edgar.Godot** in the [Godot Asset Store](https://store.godotengine.org/). Install one edition and enable **Edgar.Godot** in **Project Settings → Plugins**.

The GDScript edition runs in the standard editor. The C# edition requires Godot .NET. For the optional C++ kernel, follow the [Edgar.GDExtension build instructions](https://github.com/RickyYCheng/Edgar.GDExtension).

## Your first level

1. Choose **Project → Tools → Create Edgar Room Template Scene 2D**. Paint the `col` layer, mark the room boundary and doors, then save.
2. In **Edgar**, choose **New**. Assign templates to a layer, add rooms and drag between their ports to connect them. Right-click a connection and choose **Insert corridor** to place a corridor between two rooms.
3. Add an `EdgarRenderer2D` and a matching `col` tile layer to your scene. Set **Level** and **Tile Map Layers**, then enable **Generate On Ready**.

![The Vault in the Edgar workspace. Seven rooms share a layer of chamber templates. Each plus on a connection represents a collapsed corridor.](.github/vault-editor.png)

Click a corridor line to edit its properties or **+** to expand it. Right-click the line and choose **Flip sides** to swap its endpoints on the canvas without changing generation.

See the [API reference](addons/edgar.godot/reference.md) for seeded generation, custom rendering, minimaps, streaming and multiplayer fog.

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

# Edgar.Godot

Generate connected 2D rooms and corridors from a graph and reusable Godot or Tiled templates.

Copy `addons/edgar.godot` to your project and enable **Edgar.Godot** under **Project Settings → Plugins**. The default kernel uses GDScript. Open this repository in Godot 4.8 and press **F5** to run the examples.

**Tab** opens the example list. **1–7** switch directly, **G** changes the seed and **R** replays it. For co-op, run the same example (**2**, **3** or **7**) twice. Press **H** in one window and **J** in the other. Set the **Party** address and port for LAN play.

1. Use **Project → Tools → Create Edgar Room Template Scene 2D**. Paint the `col` layer, edit the boundary and doors, then save.
2. In **Edgar**, create a graph, add templates to layers and connect rooms. Give each corridor two neighbors.
3. Add **EdgarRenderer2D**, set **Level** and **Tile Map Layers**, and enable **Generate On Ready**. See the [plugin API](addons/edgar.godot/reference.md).

## Tests

Run from the project root with Godot 4.8. [Vest](addons/vest/LICENSE) is included for development.

```sh
godot --headless --import
godot --headless --script res://tests/run.gd
godot --headless --script res://tests/gdscript/run.gd
```

[MIT](LICENSE) · [Edgar-DotNet](https://github.com/OndrejNepozitek/Edgar-DotNet) · [YATI](addons/edgar.godot/proxy/yati/runtime/LICENSE)

# Edgar.Godot Reference

## Proxy System

A **proxy** is a GDScript that handles loading room templates. It decouples the renderer from the file format — swap the proxy to support different room sources (Tiled maps, Godot scenes, etc.) without changing the renderer.

### Contract

A proxy script must expose these static methods:

| Method | Returns | Description |
|---|---|---|
| `load_room(template: String, post_processor: String) -> Node` | `Node` | Load a room template, run post-processing, return the node tree |
| `get_anchor(template: String) -> Vector2` | `Vector2` | Return the room's anchor position in tile coordinates |
| `get_lnk(template: String) -> Dictionary` | `{ "boundary", "doors", "transformations" }` | Return the room's lnk topology metadata |

> [!NOTE]  
> The proxy contract is duck-typed — there is no base class to extend. Any `.gd` script with the three methods above qualifies.

### Configuration

Set via **Project Settings** → `Edgar/kernel/edgar_kernel_proxy` (a file path to a `.gd` script). This only controls room loading. The [installed package](#renderer-backend) supplies the generator.

Default: `res://addons/edgar.godot/proxy/yati/edgar_yati_proxy.gd`

### Built-in: YATI Proxy

The default proxy handles Tiled maps (`.tmx` / `.tmj`). It bundles YATI runtime under `proxy/yati/runtime/` and extracts room metadata via `EdgarMetaParser` without creating Godot nodes for the metadata pass.

### Writing a Custom Proxy

Create a `.gd` script implementing the three contract methods, then set `Edgar/kernel/edgar_kernel_proxy` to its path.

---

## Making room templates

### Godot 2D scenes

Choose **Project → Tools → Create Edgar Room Template Scene 2D**. The starter opens with a 16 × 12 room, four openings and a centered anchor. Assign a TileSet to `col` and paint the room. Add optional gameplay objects under `markers`.

The `lnk` node is an `EdgarDesigner2D`. Its tile size comes from **Source Layer**, the unique `%col` layer, a sibling named `col`, or its fallback **Tile Size**. Edit the polygon, line segments and anchor in the 2D viewport. Keep corners and door endpoints on grid lines. A door must lie on the boundary. Red edges indicate non-orthogonal segments.

Save the scene or press **Bake Room** to write `lnk`, `anchor` and `tile_size` to the root. The designer accounts for transforms relative to that root. For procedural construction, assign the designer's `owner` to the room root and call `bake()` before packing. The designer hides its guides at runtime.

#### lnk

> [!IMPORTANT]  
> `lnk` is used to define the topology of the room connections, which is a `Dictionary`. 

##### Boundary

The boundary must be a clock-wise polygon, with each segment being orthogonal. 

#### Door

> [!NOTE]  
> The `Door` objects is a polyline with multiple segments.  
> Each segment is considered as the length of the door.  
> Example: The total height of the opening is 6, the usable height of a single door is 2. The default segments are [0,2], [2,4], [4,6], so the cooperative movement step between the two rooms is 2.  
> If an additional independent `Door` is added with overlapping segments [1,3], [3,5], then the full set of usable segments becomes [0,2], [1,3], [2,4], [3,5], [4,6], and the minimal alignment step decreases to 1. This makes the movement unit along that edge smaller, increases the number of alignment positions, and enriches possible generation combinations.  
> Summary: Adding overlapping segments reduces the minimal step size, enabling finer control and more generation possibilities.

The doors segments must be orthogonal. 

#### Anchor

> [!NOTE]  
> An `Anchor` marks the pivot point of a room.
> During rendering, the position of each `TileMapLayer` is offset by the anchor of the **pivot room**.

### Tiled Map Layers

Alternatively, you could use the `Tiled-mapeditor` instead of [godot scene](#godot-2d-scenes). 

---

"col": The main brick layer of the map.  
"markers": The marker layer for defining special objects for later use.  
"lnk": The layer defining the topology of room connections.  
xxx: Custom layers defined by the user.

#### lnk
> [!IMPORTANT]  
> `lnk` is used to define the topology of the room connections, which is a object layer.  
> Only the first object in the layer is considered.  

A valid `lnk` layer should be:
1. name = "lnk"

##### Boundary
A valid `Boundary` should be:
1. class = "polygon" (built-in in `YATI`, not `Edgar.Godot`)
2. property `lnk` = "boundary" or name = "Boundary"

##### Door
A valid `Door` should be:
1. class = "line" (built-in in `YATI`, not `Edgar.Godot`)
2. property `lnk` = "door"

> [!NOTE]  
> The `Door` objects is a polyline with multiple segments.  
> Each segment is considered as the length of the door.  
> Example: The total height of the opening is 6, the usable height of a single door is 2. The default segments are [0,2], [2,4], [4,6], so the cooperative movement step between the two rooms is 2.  
> If an additional independent `Door` is added with overlapping segments [1,3], [3,5], then the full set of usable segments becomes [0,2], [1,3], [2,4], [3,5], [4,6], and the minimal alignment step decreases to 1. This makes the movement unit along that edge smaller, increases the number of alignment positions, and enriches possible generation combinations.  
> Summary: Adding overlapping segments reduces the minimal step size, enabling finer control and more generation possibilities.

##### Anchor
A valid `Anchor` should be:
1. property `lnk` = "anchor" or name = "Anchor"

> [!NOTE]  
> An `Anchor` marks the pivot point of a room.
> During rendering, the position of each `TileMapLayer` is offset by the anchor of the **pivot room**.

##### Transformations
To enable transformations, add the following meta-data to the `lnk` layer:
1. `transformations`: A string json containing the transformation parameters.
	- e.g. `[0, 4]`

> [!NOTE]  
> 0: Identity  
> 1: Rotate90  
> 2: Rotate180  
> 3: Rotate270  
> 4: MirrorX  
> 5: MirrorY  
> 6: Diagonal13  
> 7: Diagonal24  

#### col
See [col](#col-1) in Renderer section for details.

## Room Graph Format

`Edgar.Godot` uses a custom JSON format (`.edgar-graph`) to define room connectivity, room type categories, and their associated Tiled map files.

### Structure

```json
{
    "edges": [...],
    "layer_names": [...],
    "layers": [...],
    "nodes": {...}
}
```

#### edges
Array of connection objects defining the topology between rooms:
```json
{"from_node": "Room 1", "to_node": "Room 2"}
```

#### layer_names
Array of strings defining room type categories (e.g., `["combat", "limit"]`).  
Each room is assigned to one category via the `edgar_layer` index in its node data.

> [!NOTE]  
> Since v0.4.0, layer names are stored per-graph under the `layer_names` key. Older graphs automatically migrate from ProjectSettings on import.

#### layers
Array of arrays containing paths to room scenes (`*.tscn` / `*.scn`) or Tiled maps (`*.tmj` / `*.tmx`) for each room type.
Index 0 corresponds to `layer_names[0]`, and so on.

#### nodes
Dictionary mapping room names to their properties:

| Property | Type | Description |
|---|---|---|
| `edgar_layer` | `int` | Index into `layer_names` for this room's type |
| `is_corridor_room` | `bool` or `0`/`1` | `false` or `0` = normal room; `true` or `1` = corridor |
| `is_pivot` | `bool` | Whether this room serves as the pivot for coordinate offsets |
| `position_offset` | `Object(x, y)` | Position in the graph editor |

### Graph Editor

Open the **Edgar** screen, create a graph and choose **Add template** in the layer panel. **Add room** places a node near the center. Right-click the canvas to place one at the pointer. Drag from one port to another, use the pencil to rename and choose **Pivot** on the room that defines the origin. Gold marks the pivot, blue a corridor and mint a regular room. **Fit** frames all rooms. Switching graphs saves changes. An unchanged graph keeps its original file contents.

#### Layer Management
- **Add layers**: Choose **Add layer**
- **Rename layers**: Use the pencil on the layer header
- **Delete layers**: Use the remove button on the layer header
- **Assign rooms**: Use the layer dropdown on each room node

> [!NOTE]  
> When a layer is deleted, nodes on that layer are reassigned to layer 0, and nodes above shift down by one.

## Renderer

A renderer converts an Edgar.Godot layout into Godot nodes (typically `TileMapLayer`). It supports tile and room filtering via metadata and emits signals for post‑processing.

### Renderer Backend

`EdgarRenderer2D` and `LoadableEdgarRenderer2D` use the installed kernel. The default package uses GDScript, including in Godot .NET. The Managed package requires Godot .NET and a built project assembly. Neither renderer stores a kernel choice. If the installed kernel is unavailable, generation reports an error and `renderer.generator` stays null.

To switch editions or migrate from the old C# plugin, close Godot and **replace only `addons/edgar.godot/`**. Never merge the two directories. Keep your graphs, scenes and other addons. Clean and rebuild any affected .NET project, reopen and wait for import.

With **Level** assigned, select **Generate Layout** to compute a layout and **Rerender Layout** to draw it. The equivalent script calls for a configured renderer are:

```gdscript
var previous := renderer.layout
renderer.generate_layout()
if renderer.generator != null:
	print("Bound kernel: ", renderer.generator.get_backend())
if not is_same(previous, renderer.layout):
	renderer.render()
```

Changing **Seed** keeps the instance. A graph change rebuilds it with the current seed.

`generate_layout()` returns `void`. Success replaces the layout dictionary, even when replaying the same seed. Failure preserves the previous layout, anchor offset and tiles. The example checks dictionary identity so it won't redraw an old layout after a failed request.

Enable **Generate On Ready** to generate and draw at runtime, or call `generate_and_render() -> bool`. The latter reports whether generation and rendering succeeded. Rendering checks every included template before clearing any target layer. A missing template leaves the previous tiles intact and emits `render_failed`. When streaming is automatic the initial generation waits for activation to draw.

### Placement and markers

`OFFSET_CELL_COORD` shifts integer cell coordinates. `OFFSET_TILEMAP` preserves cell addresses and adds the pivot translation in pixels to each layer's original position. Use this second mode for fractional anchors. `cell_offset()` returns only the offset applied to cell addresses.

`EdgarRoomTransform2D` is a standalone mapping between source and destination rectangles. Use `cell()` for tile addresses and `point()` or `points()` for continuous coordinates. The mapping follows the layout's numeric axes. Operation 1 maps (x, y) to (y, −x) before translation. Mirror X (4) flips y, and Mirror Y (5) flips x. This corrects rotated and mirrored output from older releases. Review custom tile-swap rules when upgrading.

Markers are delivered in destination cell units. Marker2D yields a Vector2. Line2D and Polygon2D yield PackedVector2Array. Copy data you need during the callback, since room template instances are temporary. To interpret a layout door directly, add `room.position` and `Vector2(renderer.cell_offset())` to each local door endpoint.

### col
Use one output TileMapLayer per source layer or filtered view.

To achieve this, you need to set the meta-data `tiled_layer` on each `TileMapLayer` node of a renderer, specifying which Tiled layer it corresponds to.  

For example, if you have two tilemaps in Tiled named "Ground" and "Decorations", you would create two `TileMapLayer` nodes under the renderer, each with the `tiled_layer` meta-data set to "Ground" and "Decorations" respectively.

> [!NOTE]  
> For simplicity, you can name the `TileMapLayer` nodes the same as their corresponding Tiled layers. For example, a `TileMapLayer` node named "col" would have the `tiled_layer` meta-data set to "col".

### Signals

- `layout_generated(result: Dictionary)` after generation and pivot placement
- `room_rendered(layer: TileMapLayer, room: Dictionary, placement: EdgarRoomTransform2D)` for each included room
- `render_completed()` after all layers, or `render_failed(reason: String)` on a preparation failure
- `post_process(renderer: EdgarRenderer2D, tile_map_layer: TileMapLayer, tiled_layer: String)`
- `marker_post_process(renderer: EdgarRenderer2D, tile_map_layer: TileMapLayer, marker: Node, data: Variant)`
- `custom_post_process(renderer: EdgarRenderer2D, tile_map_layer: TileMapLayer, layer: Node)`
- `clear_tiles(renderer: EdgarRenderer2D, tile_map_layer: TileMapLayer)`

You can connect to or await these signals to run custom logic after rendering.

#### Ways to integrate

1) Script-based (override methods)
- Extend `EdgarRenderer2D` and override:
```gdscript
extends EdgarRenderer2D

func _post_process(tile_map_layer: TileMapLayer, tiled_layer: String) -> void:
	# Custom per-layer post-processing
	pass

func _marker_post_process(tile_map_layer: TileMapLayer, marker: Node, data: Variant) -> void:
	# Custom marker post-processing
	pass

func _custom_post_process(tile_map_layer: TileMapLayer, layer: Node) -> void:
	pass

func _clear_tiles(tile_map_layer: TileMapLayer) -> void:
	# Custom tile clearing behavior
	# Default implementation: tile_map_layer.clear()
	pass
```
- Alternatively, implement hooks directly on a `TileMapLayer`. The renderer will detect and call them:
```gdscript
# On the TileMapLayer script
func _post_process(renderer: EdgarRenderer2D, tiled_layer: String) -> void:
	# Adjust this layer after rendering
	pass
```

> [!NOTE]  
> Overrides are executed via signals under the hood, so you can still `await` them even when using the override approach.

Call `clear(tile_map_layer)` from outside the hook to dispatch the signal. In `_clear_tiles`, use `super(tile_map_layer)` for the default clearing behavior. Calling `clear` in the hook would dispatch the same signal recursively.

2) Signal-based (connect handlers)

> [!NOTE]  
> If you connect to the `clear_tiles` signal, the default clearing behavior will still run because the default handler is already connected.  

To fully override the default behavior without overriding the method, you must disconnect the default connection first:

```gdscript
for conn in renderer.clear_tiles.get_connections():
	renderer.clear_tiles.disconnect(conn.callable) # or concrete connection that you want

# Connects to your own handler
renderer.clear_tiles.connect(_my_custom_clear_method)
```

### Tile Swapping
Most of the time, you would want to re-map / swap the tiles according to the transformation applied to the room.  
To achieve this, you can use tile meta-data to define the swapping rules.  

> [!IMPORTANT]  
> These properties must be defined on the **Tileset** in the **Tiled Map Editor (tiled)** or **Tileset Panel (godot)**, specifically on the individual tiles themselves.

- In **Godot** *Custom Data Layer*, `tileswap4` = `Vector4i(source_id, atlas_x, atlas_y, alternative_tile)` defines the swapping rule for MirrorX (4) transformation.  
> [!NOTE]  
> To disable the swapping for some tiles, set the `x` component of it to be negative (e.g. `-1`)
- In **Tiled** *Custom Properties*, `tileswap4` = `Color(source_id, atlas_x, atlas_y, alternative_tile)` defines the swapping rule for MirrorX (4) transformation.  

When a tile is rendered in a room with MirrorX transformation, it will be swapped to the tile defined in the `tileswap4` meta-data.

## Filters
A filter is a set of conditions to determine which tiles or rooms should be rendered in the final map. This is especially useful when you have multiple layers in Tiled but only want to render specific parts in Godot, e.g., multi-layered tilemaps.  

### Tile Filters
To enable a tile filter, add the following meta-data to the target `TileMapLayer` node of a renderer:  
1. `tile_exceptions`: An `Dictionary[Vector4i, bool]` to filter the tiles that you do not want to render.  
2. `tile_inclusions`: An `Dictionary[Vector4i, bool]` to filter the tiles that you do **only** want to render.  

> [!NOTE]  
> You can only use either `tile_exceptions` or `tile_inclusions` at a time.  
> If both are provided, only `tile_inclusions` will be considered.  

> [!IMPORTANT]  
> The key of the dictionaries should be a `Vector4i` representing the tile's source ID and alternative tile, formatted as `(source_id: int, atlas_coord: Vector2i, alternative_tile: int)`.  

### Room Filters
To enable a room filter, add the following meta-data to the target `TileMapLayer` node of a renderer:  
1. `room_exceptions`: An `Dictionary[String, bool]` to filter the rooms that you do not want to render.  
2. `room_inclusions`: An `Dictionary[String, bool]` to filter the rooms that you do **only** want to render.

> [!NOTE]  
> You can only use either `room_exceptions` or `room_inclusions` at a time.  
> If both are provided, only `room_inclusions` will be considered.  

### Edgar Layer Filters
To enable an edgar layer filter (filter by room type), add the following meta-data to the target `TileMapLayer` node of a renderer:  
1. `edgar_layer_exceptions`: An `Dictionary[int, bool]` to filter the edgar layers that you do not want to render.  
2. `edgar_layer_inclusions`: An `Dictionary[int, bool]` to filter the edgar layers that you do **only** want to render.

> [!NOTE]  
> You can only use either `edgar_layer_exceptions` or `edgar_layer_inclusions` at a time.  
> If both are provided, only `edgar_layer_inclusions` will be considered.  
> This is useful for filtering rooms by their type (e.g., "BossRoom", "TreasureRoom") rather than individual room instances.

> See [Room Graph Format](#room-graph-format) for how `edgar_layer` indices map to layer names.

### Layer filter
See [col](#col-1) in Renderer section for details.

## Built-in Renderers

### EdgarRenderer2D

> This is the base class for all 2D renderers in Edgar.Godot. See the [Renderer](#renderer) section for signals, filters, and usage details.

### LoadableEdgarRenderer2D

A loadable renderer keeps its layout and mounts a **Payload Scene** when needed. The default payload can be a TileMapLayer or any scene containing nested TileMapLayers. A root layer keeps its original scene name as its source unless you set `tiled_layer` explicitly. To select a subset, set the root's `tile_map_layers` metadata to a nonempty array of unique relative NodePaths. Invalid entries reject the whole payload. Existing permanent layers are preserved.

| Stream mode | Activation |
| --- | --- |
| Manual | Call `load_content()` to mount only, or `render()` to mount and draw. Call `unload_content()` to release. |
| Target | Assign a Node2D such as the player. The renderer checks its position against **Bounds** in renderer-local pixels. |
| Viewport | The transformed bounds intersect the viewport. The active canvas transform includes camera motion. |

Grow the activation region with **Preload Margin**. **Unload Margin** adds a second margin while mounted, so hovering at the edge won't keep reloading the scene. Automatic modes run in game only. Provide a saved layout or enable **Generate On Ready** with **Level** assigned. The generated layout survives unloading.

```gdscript
func attach_chunk(chunk: LoadableEdgarRenderer2D, actor: Node2D) -> void:
	chunk.target = actor
	chunk.bounds = Rect2(0, 0, 512, 384)
	chunk.stream_mode = LoadableEdgarRenderer2D.StreamMode.TARGET
	chunk.content_loaded.connect(func(scene): print("Mounted ", scene.name))
	chunk.load_failed.connect(func(reason): push_warning(reason))
	chunk.refresh_streaming()
```

`load_content()` returns success. Repeated calls are idempotent. `is_loaded()` and `payload` track the instance even when renamed. `content_unloaded` fires after detaching its layers. Automatic loading pauses after failure until the scene is replaced or `refresh_streaming()` retries. Override `wants_content()` for a custom policy or `collect_layers(root)` to bind layers differently. Loading and generation are synchronous. Unloading releases the instance, while the PackedScene remains assigned.

## Fog of war

Add a **FogOfWarSprite2D** above the world, leave its texture empty and set width, height and tile size in pixels. Set **Observer** to the player and choose **Vision Radius** in cells. **Dim Explored** preserves the trail at reduced opacity. Turn it off to leave revealed cells clear. Enable **Editor Preview** to see the bounds. A partial last row or column remains addressable.

For wall shadows, assign a **Blocker Layer** to the automatic observer. Every occupied tile blocks by default. To distinguish walls from floors on one layer, set **Blocker Property** to the name of a Boolean TileSet custom data layer. The view samples each fog cell center in the tile layer's local coordinates. Use matching cell sizes and alignment for a tile-accurate result. A stationary observer checks the cells in the last scan every 0.15 seconds. Set **Blocker Refresh Interval** to zero for static maps or call `refresh_observer()` for immediate updates after a door changes.

The view draws small luminance/alpha textures for modified regions. **Soft Edges** blends across neighboring cells. The original shader resources and always-running SubViewport have been removed. Clear legacy shader material overrides when upgrading.

For multiple observers, leave **Observer** empty and drive one shared `EdgarFogGrid` (RefCounted). Calling `begin_visibility_pass()` once per turn moves visible cells to explored. All subsequent reveals contribute to that turn's visibility.

```gdscript
func reveal_party(fog: FogOfWarSprite2D, actors: Array[Node2D]) -> void:
	fog.field.begin_visibility_pass()
	for actor in actors:
		var cell := fog.global_to_grid(actor.global_position)
		fog.unfog(cell, 6)
```

For a custom obstruction policy, replace the brush call with `fog.field.reveal_sight(cell, 6, fog.blocks_sight)` when a wall layer is assigned, or pass a pure predicate such as `func(p): return walls.has(p)` for a dictionary keyed by Vector2i. The observer must be in bounds. Sight reaches the first wall, stops at its edge and cannot pass through corners. The logical visibility mask is independent of edge smoothing.

- `fog.field.state_at(cell)` returns `HIDDEN`, `EXPLORED` or `VISIBLE`. Use `field.changed(cells)` to update a separate view. One visibility pass can emit several rectangles for distant observers. A newly attached view can fill with `field.base_state` and read just `field.modified_regions()`. Call `refresh_observer()` after restoring data under a stationary player.
- `unfog` and `refog` paint a cell or circle. `unfog_area` and `refog_area` accept a polygon in cell coordinates. `unfog_all` and `refog_all` reset the entire field. Brushes do not calculate line of sight through walls.
- `global_to_grid` and `grid_to_global` account for centering, offset and node transforms. The latter returns the center of the clipped cell.
- Save `field.size` and `field.snapshot()` together. The mask is row-major, low bit first, padded to 32 bits. Restore into a field of the same dimensions with `field.restore(bytes, false)` to start with explored cells and no active observers. A wrong byte count returns false. The legacy `grid` property reads and writes a whole snapshot.
- Assign `other.field = fog.field` to share exploration. Changing a view's grid resolution detaches that view. Calling `field.resize()` changes the shared dimensions and clears exploration.

## Minimap

Add **EdgarMinimap2D** to a CanvasLayer, size the Control and assign its **Renderer**. It fits outlines and door centers automatically. Set **Source Layer** and **Target** to track a moving Node2D, or supply `marker` in map coordinates. `Vector2.INF` hides a manual marker. Use **Excluded Layers** to omit containment rings.

`project(cell)` and `unproject(pixel)` convert between cells and local control pixels. `pan` is in cells. `zoom` scales relative to the fitted bounds. Handle `cell_pressed(cell)` for navigation, or override `draw_room(room, polygon)` and `draw_marker(pixel)` to restyle the map. Replacing a saved layout manually requires `refresh()`. New generation updates the control automatically.

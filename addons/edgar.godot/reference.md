# Edgar.Godot API

Public plugin types use the `Edgar` prefix. The `2D` suffix marks canvas nodes and transforms. Layouts, fog data and room membership work independently of the scene tree. Scripts without a global class name are internal helpers.

## Room graphs

`EdgarGraphResource` represents a graph in memory. Create one in the editor, load a project file or construct a draft with `EdgarGraphResource.from_dictionary(data)`. A draft may have disconnected rooms or empty layers. Generation requires a connected layout and usable templates for its rooms.

```gdscript
const FLOOR: EdgarGraphResource = preload("res://floor.edgar-graph")

func make_floor(seed_value: int) -> Dictionary:
    var generator := EdgarGodotGenerator.from_resource(FLOOR)
    return generator.generate_layout_with_seed_injection(seed_value) if generator else {}
```

In a custom `--script` entry point, call `load()` inside `_initialize()`. Godot parses the entry script before registering scripted resource loaders. Scene scripts can use `preload()` as shown above.

- `nodes` maps room names to their properties. `edges` contains pairs of `from_node` and `to_node`. `layers` contains template references grouped by layer. `layer_names` labels the groups in the editor.
- `minimum_room_distance` uses grid cells. `room_template_repeat_mode_default` applies to rooms without an explicit policy. `room_template_repeat_mode_override` can replace all room policies. Values are -1 (inherit), 0 (allow repeat), 1 (no immediate repeat) and 2 (no repeat).
- `get_edgar_graph_data()` returns a dictionary whose nested containers belong to the graph. Use `.duplicate(true)` before changing a shared definition. `replace_data(data)` validates and applies a complete edit, emits one `changed` signal and returns a Boolean. After in-place edits to collections, call `emit_changed()` once.
- Save project graphs with `ResourceSaver.save(graph, path)`. Only the graph fields and JSON extension data are stored. File order is preserved for editing. File-backed graphs generate in sorted room-name order to keep older seeded layouts reproducible.
- Graph files belong to the project. Use `res://` template paths or scene UIDs. The loader reads data without constructing objects named in JSON. Only use trusted templates and project proxies. Generating and rendering can load project scenes and instantiate their scripts.

## Templates

Godot room scenes store a grid-aligned, orthogonal boundary, door segments and an optional anchor under `lnk`. Save the scene or run **Bake Room** to update its metadata. Opening a template leaves inherited properties intact. For a room built off tree, add the designer directly to the room and call `bake()` after adding its boundary and doors. For Tiled, put the polygon and polylines in an object layer named `lnk`. Mark them with the `lnk` property set to `boundary` or `door`. Use `anchor` for the pivot point.

Change room and streaming guides in **Project Settings → Edgar → Editor Colors**. A door or boundary can override its color in the Inspector.

To support another format, set `Edgar/kernel/edgar_kernel_proxy` to a script with static `get_lnk(path)`, `get_anchor(path)` and `load_room(path)` methods.

## Layout and rendering

An `EdgarRenderer2D` can repaint a saved layout without loading its generation backend. It resolves templates and creates a generator when you first access `generator` or request a layout. Replacing or editing the graph cancels an active request and invalidates the generator. The last accepted layout remains available until a new one succeeds.

```gdscript
var generator := EdgarGodotGenerator.from_resource(level)
if generator:
    var layout := generator.generate_layout_with_seed_injection(42)
```

`generator.get_backend()` returns the installed kernel ID (`&"gdscript"`, `&"managed"` or `&"native"`). The optional final `backend` argument to `cons()` and `from_resource()` checks the installation. A mismatch or an unavailable kernel returns `null` and reports an error. The binding stays fixed for the installation.

For a graph built in code, call `EdgarGodotGenerator.cons(nodes, edges, layers)`. The `nodes` dictionary maps room names to their properties. Each room defaults to `edgar_layer = 0` and `is_corridor_room = false`, matching the graph editor. Each edge has `from_node` and `to_node`. Each entry in the `layers` array maps template names to their `lnk` dictionaries.

- Each room has a name, template, position, outline, transformation, corridor flag and doors. Add the room position to local outline and door points. An empty layout indicates failure.
- `EdgarRenderer2D.generate_layout() -> Dictionary` and `await renderer.generate_layout_async()` return the accepted layout or `{}` on failure, cancellation or replacement. Check the result before painting. `renderer.layout` may still hold the previous layout.
- `apply_layout(value: Dictionary) -> bool` accepts a layout from your own generator, a saved game or another instance. It uses the same pivot calculation and `layout_generated` signal as local generation. A level and generator are optional. Assigning `layout` directly only changes stored data.
- Supply trusted local template identifiers. Validate saved or received data against the project's allowed rooms and templates before calling `apply_layout()`. The renderer checks room geometry and metadata. It rejects a malformed layout or a busy renderer without replacing the current layout. Call `render()` after a successful application.
- `render() -> bool` paints the current layout. `generate_and_render()` and `await renderer.generate_and_render_async()` return true when both steps succeed. Overrides must match the return types. Use `layout_generated`, `room_rendered`, `marker_post_process` and `post_process` for customization. `render_failed(reason)` reports painting errors.
- A target TileMapLayer reads the template layer of the same name. Set `tiled_layer` metadata to override it. Use Boolean filter dictionaries keyed by room name (`room_inclusions`), integer layer index (`edgar_layer_inclusions`) or `Vector4i(source, atlas_x, atlas_y, alternative)` (`tile_inclusions`). The corresponding `*_exceptions` apply when the inclusion dictionary is empty.
- `cell_offset()` accounts for the graph pivot in cell mode. Use **Offset Tilemap** for fractional anchors. `EdgarRoomTransform2D.cell()` maps cell addresses and `point()` maps continuous positions.
- `EdgarLayoutGrid.from_layout(renderer.layout, renderer.cell_offset())` indexes floor cells and paired doors. Use `room_at(cell)`, `can_step(a, b)` or `path(start, goal, blocked)`. The optional blocker receives one cell.
- `grid.rooms_within_hops(["Entry"], 1)` returns room names and hop counts. Connections work both ways. A corridor and the next room count as one hop. Pass multiple starting rooms for a team, or a third argument `blocked(door)` that returns true to skip a direction.
- `EdgarMinimap2D` refreshes on `layout_generated`. Call `refresh()` after editing a layout by hand. Assign **Target** and **Source Layer** for tracking, or set `marker` in cell coordinates (`Vector2.INF` hides it). Use `cell_pressed`, `project()`, `unproject()` and `draw_room()` for interaction and styling.

### Frame budgets

```gdscript
var layout := await generator.generate_layout_async(42, 64, 2)
```

All three kernels support one active search per generator. The arguments are the seed, maximum iterations per frame and a time budget in milliseconds. Omit the seed or pass `null` to continue the random stream. The clock checks between operations, so a single operation can exceed the budget. Zero disables the time budget.

Call `begin_generation(seed)` and `step_generation(64, 2)` to schedule slices yourself. Each step reports `done`, `status`, cumulative `iterations`, active `elapsed_ms`, `layout` and `error`. Only `success` contains a layout. An `invalid_budget` leaves the search active. `cancel_generation()` releases the search and resolves a pending await with `{}`.

For signal-only use, connect before starting the search. No renderer or `await` is required.

```gdscript
generator.generation_finished.connect(func(report): print(report.status, report.layout))
generator.generate_layout_async(42)
```

Each accepted search emits one final report on success, failure or cancellation, including synchronous and manually stepped runs. Rejected starts, such as a second search on a busy generator, return `{}` from `generate_layout_async()` without emitting a report. Polling after cancellation returns the report once.

On a renderer, set `renderer.seed` separately. Its two async arguments are iterations and milliseconds. Changing the seed or level or leaving the tree cancels only the run started by that renderer. Painting runs on the main thread.

When sharing a generator, pass the same requester to `generator.generate_layout_async(seed, 64, 2, self)` and `generator.cancel_generation(self)` to cancel only your own frame run. The generator stores the instance ID. Calling `cancel_generation()` without a requester cancels any active search.

## Streaming

In [Room by Room](../../examples/streaming/room_by_room.tscn), edit **Stream Config** on the scene root or press **T** during play. Dashed outlines mark unloaded rooms. **Room Hops** expands from players' rooms only. Press **V** and aim with the mouse to load rooms in sight. Change the shapes under `World/Sight` to adjust its coverage. **Smooth** keeps the camera view loaded. **Reset** restores the streaming settings.

Assign a **Payload Scene** on `EdgarLoadableRenderer2D`. Its root or descendants must include a TileMapLayer. Optional root metadata `tile_map_layers` selects layers by relative NodePath. **Bounds** and both margins use local pixels. The unload margin adds distance only while loaded.

- **Target** checks any live **Target** or member of **Targets**. **Viewport** follows the canvas camera. **Preload Margin** expands player points or the primary viewport.
- Enable **Include Viewport** in **Target** or **Manual** to keep the camera frame loaded. Every mode accepts an **Activation Area**. Keep the Area2D outside the payload so it can detect bodies or areas while the room is unloaded. Use its collision mask and shapes to control coverage.
- In **Manual**, call `refresh_for_positions(global_points)` on each simulation update. Supply all relevant players on the server and only local ones on each client. Optional world rectangles in the second argument use their own extents. Camera and area checks keep using the latest sample across automatic unloads. An empty sample or explicit `unload_content()` clears it.
- A positive **Unload Delay** reveals **Unload Clock**. The delay starts after the last match and cancels on return. Game time follows pause and time scale. Real time uses a monotonic clock and catches up on resume. Manual time advances only with `advance_unload(seconds)`. Explicit `unload_content()` always releases immediately.

By default any hit keeps a room loaded. Set `interest_policy` or override `accepts_interest(hits)` to combine the flags and game state. Call `refresh_streaming()` when that state changes between events. Override `wants_content()` to replace automatic checks entirely.

```gdscript
chunk.unload_delay = 60.0
chunk.interest_policy = func(room, hits):
    return hits != 0 or room == current_quest_room
```

`load_content()` mounts the payload without painting. `render()` mounts it if needed and paints the current layout. Handle `load_failed(reason)` for mounting errors. Restore state in `content_loaded(payload)` and save in `content_unloading(payload)` while the layers are attached. `content_unloaded` signals cleanup, including external removal that bypasses the save hook.

[The Belfry](../../examples/physics_streaming/the_belfry.tscn) uses [separate loaders](../../examples/physics_streaming/streamed_room.tscn) for scenery and collision. The player requests both. Beetles request only collision. Both sides of a door stay solid while a body crosses. Press **F** to follow a beetle or **M** for the overview. The camera has no effect on loading.

## Multiplayer actors

`EdgarRoomInterest` tracks which actors share a room with each observer. Your game supplies stable IDs, decides which rooms to allow and chooses when to send state. The same index works without nodes or a network connection.

```gdscript
var interest := EdgarRoomInterest.new()

func update_player(player: int, cell: Vector2i, grid: EdgarLayoutGrid) -> void:
    var nearby := grid.rooms_within_hops([grid.room_at(cell)], 1)
    interest.set_observer_rooms(player, PackedStringArray(nearby.keys()))

func update_guard(in_doorway: bool) -> void:
    var rooms := PackedStringArray(["Crypt"])
    if in_doorway:
        rooms.append("Vault")
    interest.set_actor_rooms(&"Guard", rooms)
```

- **Batch** both sides of a tick with `interest.update_rooms({player: ["Vault"]}, {&"Guard": ["Vault"]})`. A player and guard crossing together stay visible throughout. Omitted IDs keep their rooms.
- **Snapshot** `actors_for(player)` or `observers_for(actor)` at the tick you want to publish. Results are unordered. Each ID appears once, including at doorways.
- **Filter** one pair with `is_visible(player, actor)`. For example, a Netfox visibility filter can take `interest.is_visible.bind(&"Guard")`. Choose its update mode in Netfox.
- **Subscribe** to `visibility_changed(player, actor, visible)` for changes in overlap. Refresh cached filters in your networking layer.
- **Remove** an actor or observer by passing an empty room list. `clear_observers()` keeps the actors. Losing visibility leaves simulation, ownership and rollback history under your control.

[Two Wicks](../../examples/multiplayer/two_wicks.tscn) intersects each guest request with the rooms the host allows. **U** switches between local and team loading. The host keeps simulating the bats. The [Godot spawner](../../examples/multiplayer/godot/room_spawner.tscn) creates replicas with current cell and health. Replace its scene and the [round synchronizer](../../examples/shared/network/godot/round_sync.tscn) to use another replication system.

In a custom adapter, write a complete [round](../../examples/shared/network/round_state.gd) and call `party.apply_round(tick)` on the guest. The tick must increase within a map. Omit it for reliable, ordered delivery.

With Godot's [MultiplayerSynchronizer](https://docs.godotengine.org/en/stable/classes/class_multiplayersynchronizer.html), replicate a value such as `.:stats:hp` when each peer already owns a local `stats` object. Godot cannot replicate the `RefCounted` or `Resource` instance itself.

## Fog

Set the pixel dimensions and cell size on `EdgarFogOfWar2D`. Assign a **Node2D** to **Observer** for automatic sight. **Reveal Config** selects the rule. You can share a preset across views. Each observer keeps its own motion history and wall samples. With **Dim Explored** enabled, clearing the observer or config dims its last pass and preserves later updates from other sources.

- **EdgarFogCellSightConfig2D** is the default. **Vision Radius** counts cells. An optional **Blocker Layer** blocks sight at occupied cells or at tiles with the named **Blocker Property**. Call `refresh_observer()` after immediate wall edits.
- **EdgarFogRadiusConfig2D** paints a disk with **Brush Radius** in local pixels. **Sweep Limit** stops teleports from drawing trails. Wall edits leave the stroke intact.

```gdscript
var disk := EdgarFogRadiusConfig2D.new()
disk.brush_radius = 48.0
disk.sweep_limit = 96.0
fog.reveal_config = disk
```

Save a preset as a project resource under `res://` to reuse it later. Selecting another preset starts a fresh observation without connecting it to the previous stroke.

For a generated map, set `blocker_query` to the same function you pass to `EdgarFogGrid.reveal_sight`. It receives a grid cell and returns `true` for a wall. The observer checks sampled cells at **Blocker Refresh Interval**. Set the interval to zero for static walls. Clear the query with `Callable()` to resume using the layer.

```gdscript
var walls := {Vector2i(4, 2): true, Vector2i(4, 3): true}
fog.blocker_query = func(cell: Vector2i) -> bool: return walls.has(cell)
```

For multiple observers leave **Observer** empty. Use one synchronous pass per turn so the minimap and delta sender see the whole team together.

```gdscript
field.batch_update(func(grid: EdgarFogGrid):
    grid.begin_visibility_pass()
    for cell in observers:
        grid.reveal_sight(cell, radius, blocks)
)
```

Use `grid.paint_circle(cell, radius)` for unobstructed sight. `field.state_at(cell)` returns hidden, explored or visible. Save `field.size` with `field.snapshot()` and load exploration with `field.restore(bytes, false)`.

In Lantern Light and Two Wicks, [TeamSight](../../examples/shared/dungeon/team_sight.gd) owns the field. **World/Fog** and **Minimap/Veil** are independent views. Keep **FogSync** for shared history, or remove it on both peers to compute sight locally from replicated player positions. Local history starts when the guest joins.

To add a rule, extend `EdgarFogRevealConfig2D` and return a fresh `EdgarFogReveal2D` from `create_reveal()`. Give the config a `class_name` for the resource picker. Emit `changed` when its parameters change. For wall queries, use a config with `@tool` and return `true` from `uses_blockers()` to expose the layer in the Inspector.

Implement `paint(brush)` on the runtime instance. It receives the observer's local `transform`, the corresponding `cell`, `dim_explored` and an optional `blocker_query`. Override `needs_update(delta)` to skip redundant passes after the first sample. The view starts the visibility pass and batches changes. For an offscreen team, fill in those same inputs and call each instance's `paint(brush)` inside one shared pass.

[The Old Mine](../../examples/scene_rooms/the_old_mine.tscn) tracks exploration on the chart alone. Press **V** to fold it away.

Use `EdgarFogBrush` without a node to map arbitrary coordinates to a mask. Choose its resolution independently of the level. For a team, start one pass and paint each player's motion and sight.

```gdscript
var field := EdgarFogGrid.new(Vector2i(512, 256))
var brush := EdgarFogBrush.new(field, world_bounds)
# Each update
field.begin_visibility_pass()
brush.paint_stroke(previous, current, radius, EdgarFogGrid.State.EXPLORED)
brush.paint_circle(current, radius)
```

Assign the same field to a world view and minimap. **Partition Size** groups source samples for display. At `(2, 2)` a minimap cell covers up to four source cells. A visible sample lights the block, then any exploration keeps it dim. Use `field` for gameplay and saves. `display_field` is the read-only projection and can change when you adjust the partition. Views with the same partition size share a GPU mask. **Soft Edges**, **Fog Color** and **Explored Opacity** stay local. For a custom finish, define `vec4 fog_ink(vec4 fog, vec2 pixel)` and include the fog shader as in [Lantern Light](../../examples/shared/dungeon/charcoal.gdshader). Visibility queries and saves work without a renderer.

## Saves and multiplayer

**EdgarFogDataFormat** converts a fog grid to bytes and applies saved bytes to a grid of the same size. Disable **Include Visibility** to keep only exploration. The project chooses the format. Use `FileAccess` for save files outside the project. The file contains only the encoded grid.

```gdscript
const SAVE_PATH := "user://fog.bin"

func save_fog(field: EdgarFogGrid) -> Error:
    var bytes := EdgarFogDataFormat.new().encode(field)
    if bytes.is_empty():
        return ERR_INVALID_DATA
    var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
    if not file:
        return FileAccess.get_open_error()
    return OK if file.store_buffer(bytes) else ERR_FILE_CANT_WRITE

func restore_fog(field: EdgarFogGrid) -> bool:
    if not FileAccess.file_exists(SAVE_PATH):
        return false
    var bytes := FileAccess.get_file_as_bytes(SAVE_PATH)
    return EdgarFogDataFormat.new().apply(field, bytes)
```

For multiplayer, assign matching **Data Format** resources on the publisher and readers. Override `encode()` and `apply()` together to support a different format. Override `sparse_edit_limit()` to choose when to send whole regions instead of single cells. A limit of zero requests regions only. The sync node handles timing and packet delivery. Switching formats discards unsent fragments and starts the next publication with a complete snapshot.

For a map-only feed, keep `var map := EdgarFogPartition.new(field, Vector2i(4, 3))` alive and sync `map.field`. An optional third argument is a reducer `(source, rect) -> EdgarFogGrid.State` for mixed blocks. A client that already receives the full field can project it locally.

Use one **EdgarFogSync** per shared field. Bind the publisher and readers to grids of the same size. Use a new generation ID on both sides when replacing a map or changing its resolution. `bind_field(null)` releases the grid and discards queued packets. Send packets only to team members over a reliable ordered channel.

```gdscript
publisher.bind_field(team_field, generation)
publisher.packet_ready.connect(send_to_team)
reader.bind_field(local_field, generation, false)
# Feed received bytes to reader.receive_packet(packet).
```

**Send Deltas** keeps the last published masks on the sender, using one bit per cell for exploration and another for optional visibility. Unchanged passes send nothing. With **Compress** enabled, sparse edits use absolute cell states and dense edits can use compressed rectangles. Disable **Send Deltas** for full snapshots without a comparison copy.

**On Change** batches edits per frame. Choose **Interval** to set the time between updates in game seconds. **Manual** waits for `flush()`. **Max Packet Bytes** includes the fragment header. **Max Bytes Per Second** paces packets in real time. Zero sends immediately. The budget allows one initial packet and up to 100 ms of catch-up.

Call `flush()` or `snapshot_packets()` after `batch_update` returns. During the update they return zero or an empty array. `flush()` returns the framed size of a new revision. While `transmitting` is true, another request returns zero and coalesces edits until the current transfer finishes. Even in manual mode, let the node process to drain a paced transfer. The `published` signal reports the revision, packet count and bytes before transport overhead.

For a late join or `snapshot_needed`, use `flush(true)` to send a paced baseline to the team. For one reader, `snapshot_packets()` returns immediate packets that your transport schedules separately.

In **Two Wicks**, **T** changes the host's timing and **P** sends pending changes. **U** toggles local and team loading. **F** toggles the optional hatching shader without changing the field.

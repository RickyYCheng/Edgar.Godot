# Edgar.Godot API

## Templates

Godot room scenes store a grid-aligned, orthogonal boundary, door segments and an optional anchor under `lnk`. Save the scene or run **Bake Room** to update its metadata. For Tiled, put the polygon and polylines in an object layer named `lnk`. Mark them with the `lnk` property set to `boundary` or `door`. Use `anchor` for the pivot point.

To support another format, set `Edgar/kernel/edgar_kernel_proxy` to a script with static `get_lnk(path)`, `get_anchor(path)` and `load_room(path)` methods.

## Layout and rendering

```gdscript
var generator := EdgarGodotGenerator.from_resource(level)
if generator:
    var layout := generator.generate_layout_with_seed_injection(42)
```

- Each room has a name, template, position, outline, transformation, corridor flag and doors. Add the room position to local outline and door points. An empty layout indicates failure.
- `EdgarRenderer2D.generate_and_render()` returns success. Use `generate_layout()` and `render()` separately to inspect or modify the layout. Listen to `layout_generated`, `room_rendered`, `marker_post_process`, `post_process` or `render_failed` for custom behavior.
- A target TileMapLayer reads the template layer of the same name. Set `tiled_layer` metadata to override it. Filter by `room_inclusions`, `edgar_layer_inclusions` or `tile_inclusions` dictionaries. The corresponding `*_exceptions` apply when the inclusion dictionary is empty. Tile keys are `Vector4i(source, atlas_x, atlas_y, alternative)`.
- `cell_offset()` accounts for the graph pivot in cell mode. Use **Offset Tilemap** for fractional anchors. `EdgarRoomTransform2D.cell()` maps cell addresses and `point()` maps continuous positions.
- `EdgarMinimap2D` fits the renderer's rooms. Assign **Target** and **Source Layer** for tracking. Use `cell_pressed`, `project()`, `unproject()` and `draw_room()` for interaction and styling.

## Streaming

Assign a **Payload Scene** on `LoadableEdgarRenderer2D`. Its root or descendants must include a TileMapLayer. Optional root metadata `tile_map_layers` selects layers by relative NodePath. Target and viewport modes use local **Bounds**, **Preload Margin** and **Unload Margin**. Override `wants_content()` for other policies. In manual mode, `render()` mounts and draws, and `unload_content()` releases the instance. Listen for `content_loaded`, `content_unloaded` and `load_failed`.

## Fog

Set pixel dimensions and cell size on `FogOfWarSprite2D`. Assign an observer for automatic reveals. An optional **Blocker Layer** blocks sight on occupied cells or a named Boolean **Blocker Property**. Call `refresh_observer()` after immediate wall edits.

For multiple observers leave **Observer** empty. Call `field.begin_visibility_pass()` once per turn, then `field.paint_circle(cell, radius)` or `field.reveal_sight(cell, radius, blocks)` for each observer. `field.state_at(cell)` returns hidden, explored or visible. Save `field.size` with `field.snapshot()` and load exploration with `field.restore(bytes, false)`.

# Multiplayer examples

Run [Two Wicks](../../multiplayer/two_wicks.tscn) twice. Press **H** to host and **J** to join. **U** switches between local and team loading. The host uses **T** to change the fog schedule and **P** to publish pending edits. **F** changes the local hatching effect.

Godot RPCs, player roles and the delivery schedule live in the examples. The plugin works with the entire `examples` directory removed.

## Adding RPCs with `super`

On each peer, attach this script to a renderer with the same node path. The host is the authority. Match the graph, generation settings, kernel and templates for local generation.

```gdscript
extends EdgarRenderer2D

@rpc("authority", "call_local", "reliable")
func generate_and_render(map_seed: int = seed) -> bool:
    return super(map_seed)

@rpc("authority", "call_local", "reliable")
func apply_layout(value: Dictionary) -> bool:
    return super(value)
```

Call `renderer.generate_and_render.rpc(map_seed)` on the host with the same seed for everyone. Each peer, including the host, generates and renders once. Calling `renderer.generate_and_render()` directly still runs locally. Use `layout_generated` or `render_completed` for local results. An RPC does not return the other peer's result.

For a trusted layout, `renderer.apply_layout.rpc(layout)` updates the pivot and minimap on both peers without running a generator. Call `render()` to paint the accepted layout. Validate any untrusted input before applying it. The project chooses allowed templates.

The same pattern works on a fog view with matching grid dimensions. Give the views a common node path and call `sight.unfog.rpc(cell, radius)` on the host.

```gdscript
extends EdgarFogOfWar2D

@rpc("authority", "call_local", "reliable")
func unfog(coord: Vector2i, radius: int = 0) -> void:
    super(coord, radius)
```

## Sending a result after local generation

If only the host generates, use this alternative renderer script for a trusted host. Call `generate_and_render()` locally on the host. Both synchronous and asynchronous generation pass through `apply_layout()`. The host sends an accepted result once with `call_remote`, so applying it never repeats the host's work.

```gdscript
extends EdgarRenderer2D

@rpc("authority", "call_remote", "reliable")
func apply_layout(value: Dictionary) -> bool:
    if not super(value):
        return false
    if is_multiplayer_authority():
        apply_layout.rpc(value)
    return true
```

On a receiving peer, connect `renderer.layout_generated.connect(renderer.render.unbind(1))` once to paint each incoming layout. The receiving renderer can leave its level empty.

## Starting a round

For a random round, roll `var map_seed := randi()` once on the host and pass it to the RPC. An omitted argument uses each node’s own Inspector seed. [Party](party.gd) and [Coop](coop.gd) also compare a stamp of the walkable map before accepting movement and shared sight.

For a layout received from outside the project, validate room IDs and bounds. Resolve remote template IDs against approved local templates before calling `apply_layout(value)`.

## Sharing sight

[TeamSight](../dungeon/team_sight.gd) owns one field. The world and minimap are independent views. Remove **FogSync** on both peers to calculate sight locally from player positions. A guest's local history begins when it joins.

For an occasional snapshot, send `EdgarFogDataFormat.new().encode(field)` using your transport. Apply it to a same-sized field with `data_format.apply(field, bytes)`. Choose who may see each field at creation. Use separate fields for teams with separate knowledge.

[The example channel](fog_channel.gd) extends [the sample sender and reader](fog/fog_sync.gd) and connects the RPCs in one node. The node handles one field. Choose matching formats and a new stream ID when starting a map, changing the resolution or format, or changing teams. Send packets in reliable order to authorized peers.

```gdscript
publisher.bind_field(team_field, generation)
publisher.packet_ready.connect(send_to_team)
reader.bind_field(local_field, generation, false)
# Deliver each packet to reader.receive_packet(packet).
```

- **Send Deltas** compares changed areas with the last publication. Reverted edits cost no bandwidth. Disable it to publish whole fields without retaining a comparison copy.
- **On Change** coalesces edits per frame. **Interval** uses game time. **Manual** waits for `flush()`. Call it after `batch_update` returns.
- **Max Packet Bytes** includes fragment headers. **Max Bytes Per Second** uses elapsed real time. Zero sends immediately. Keep processing enabled during a paced transfer. `published` reports the revision, packet count and byte count before transport overhead.
- For late joins or `snapshot_needed`, call `flush(true)` to pace a complete snapshot. `snapshot_packets()` produces an immediate snapshot for a single reader that your transport schedules separately.
- `bind_field(null)` releases the grid and discards queued packets. Leaving the scene tree disconnects inputs and drops partial transfers. A returning reader needs a fresh snapshot before accepting deltas.

## Replicating actors

Two Wicks intersects guest requests with rooms allowed by the host. The host continues to simulate bats. The [spawner](../../multiplayer/godot/room_spawner.tscn) creates replicas with current cell and health. Replace it and the [round synchronizer](godot/round_sync.tscn) to use another replication system.

A custom adapter writes a complete [round](round_state.gd) and calls `party.apply_round(tick)` on the guest. Ticks must increase within a map. Reliable ordered delivery can omit the tick. Replicate values on each peer's local objects, such as `.:stats:hp`.

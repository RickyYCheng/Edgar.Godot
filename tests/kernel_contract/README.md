# Public kernel API contract

Use a fresh directory **outside** the host for each setup. Install only the inner `addons/edgar.godot/` from [one ZIP](../../packaging/README.md), GD unless stated otherwise. Do not copy this folder's `.gdignore`, caches or assemblies. Run each command from the consumer root and wait for import to finish. Counts below are expectations, not evidence of a particular release run. See [separate installations, same layout checks](../integration/kernel_backends/README.md).

Require exit 0, the expected summary with zero failures, and no script errors. Check stderr as well as the exit code. Only the announced negative cases should emit `ERROR: Edgar:`. The Editor import diagnostics are separate from the Game results.

## Real GDScript Game

Copy `project.godot.in` as `project.godot`, plus `game.gd` and `room.tscn` from here to the GD consumer root. The sole GDScript kernel lives at `addons/edgar.godot/kernel/edgar.gdscript/edgar/`, with stable `.gd.uid` files and an adjacent `edgar.gdscript/LICENSE`. Do not install another tree at `res://edgar/`: it would register duplicate global classes. No editor plugin activation is needed for this test.

```text
godot --headless --path . --import
godot --headless --path . --verbose --script res://game.gd -- plugin
```

`GDScript Game` (34 checks): verify the verbose trace has no `.cs` resource loads. The public test checks the GD package binding, absence of Managed sources, coincident opposite door segments, a corridor, template choice, seed replay and independent sequences. It expects `null` for mismatched IDs or invalid geometry and `{}` for incompatible doors, with the binding unchanged.

For the **no-proxy** consumer (32 checks), use the same three root files but only the GD ZIP's `kernel/` at the same path. After import, run `godot --headless --path . --verbose --script res://game.gd` without `-- plugin`.

### Optional GD identity test (white-box)

Copy `gdscript_identity.gd` beside `game.gd` in the full consumer before import. Run `godot --headless --path . --script res://gdscript_identity.gd` separately. `GD identity (white-box)` (12 checks) reuses the fixture but does not run the public suite. Only this entry inspects private adapter and solver state to compare template references before generation can relax repeat policies. It checks effective modes, distinct entries, layers and level instances.

## Host integration

Use the **host's** `project.godot` (graph importer enabled, omit the Vest plugin entry if copying only Edgar), `icon.svg` and its `.import`, complete plugin and `examples/` in an isolated copy. The `examples/scene_2d/` scene and `examples/shared/scene_2d_graph.edgar-graph*` are not required. Copy `host.gd` from here to its root.

```text
godot --headless --path . --import
godot --headless --path . --script res://host.gd
```

`GDScript host` (10 checks) uses a duplicate of the imported graph with two connected rooms. It checks `basic.tmj`, then `scene_room.tscn` through the real Renderer, including pivot, tile data and post-processing. The default minimap has a separate regression below.

### Default minimap and single-corner holes

Use the isolated host setup above with the unmodified `level.edgar-graph`, `basic.tmj`, `limit.tmj` and minimap scene. Copy `limit_regression.gd` to the consumer root before import. Use standard 4.8 or a GD-only 4.6.3 Mono consumer (omit C# sources, project and assemblies).

```text
godot --headless --path . --import
godot --headless --path . --quit-after 12
godot --headless --path . --quit-after 120 --script res://limit_regression.gd -- gdscript
godot --headless --path . --quit-after 120 --script res://limit_regression.gd -- negative
```

Require `SUMMARY gdscript checks=169 failures=0` and `SUMMARY negative checks=50 failures=0`. Only `negative` should log rejections: crossing, repeated closure, fractional coordinates and exterior opposite-winding rings. It also verifies recovery with the original graph. In a separately built Managed host use `-- managed`, or `-- native` for a self-built local integration. These run the public checks without the GD-only partition tests or negative suite.

Startup alone can exit 0 on failure. The test clears any existing layout and both tile layers before `_ready()`, then checks four rooms against seed 10, six reciprocal door records, exact outlines, containment, overlap and both post-process callbacks. `limit.tmj` has a 70×60 hole meeting the outer ring at one corner; all eight transformed partitions must match the independent 263-cell wall mask.

## Editor and Game parity

In another clean consumer copy the plugin, `examples/shared/` (the scene graph file is not needed), and this folder's `editor/` as `addons/edgar_editor_contract/`. Enable both plugins in the temporary `project.godot`:

```ini
[editor_plugins]
enabled=PackedStringArray("res://addons/edgar.godot/plugin.cfg", "res://addons/edgar_editor_contract/plugin.cfg")
```

```text
godot --headless --path . --editor --max-fps 60 --quit-after 480
godot --headless --path . --editor --max-fps 60 --quit-after 480
godot --headless --path . --script res://addons/edgar_editor_contract/verify.gd
```

The first two invocations exercise cold and warm editor startup. The test plugin loads its runner once scanning and class registration are complete. Require `Generation PASS: editor_hint=true` in **both** editor runs and `editor_hint=false` in Game, with `backend=gdscript` and matching digests. A timeout, aborted scan or missing summary is not a pass, even if the editor exits 0. `--import` alone is not a substitute for the editor runs.

The test uses neutral `cons` and `from_resource`, then checks the actual Generate Layout button callable on one `EdgarRenderer2D` with the same three-room graph and seeds 42, 123, 42. It checks room data, doors, pivot, anchor and replay, not GUI interaction. For a separate installation require its expected ID instead of `gdscript`. No test plugin is required for normal use.

`renderer_backend.gd` additionally needs the legacy `scene_2d` sample and its imported graph in a test host. Run it as `--script` or as the editor test's `verify.gd`. Both renderer types must lack a `backend` property, preserve saved layouts, rebuild on graph change and replay after save/reload. The intentionally broken graph causes two expected rejections; layout, anchor and tiles must survive and generation must recover.

## Public wrapper regression

For each mode, copy `project.godot.in` as `project.godot` and copy `run.gd` from here to the root, and the GD binding `edgar_binding.gd`, the two `edgar_godot*.gd` files and their UIDs to `addons/edgar.godot/kernel/`.

| Mode | Checks | Additional files |
|---|---:|---|
| `empty` | 21 | None |
| `absent` | 22 | Copy the real `edgar_gdscript_generator.gd` and UID to the kernel folder, without `edgar.gdscript/`. |
| `incompatible` | 21 | Copy `recording_proxy.gd` to `addons/edgar.godot/kernel/edgar_gdscript_generator.gd` to supply a script with the wrong interface. |
| `recording` | 86 | Copy `recording_proxy.gd` and `room.tscn` to the root. Copy `recording_generator.gd` to `addons/edgar.godot/kernel/edgar_gdscript_generator.gd`. |

From each temporary directory, substitute the corresponding mode:

```text
godot --headless --path . --import
godot --headless --path . --script res://run.gd -- MODE
```

Check `API contract (MODE)` for each run. The first three modes must reject both neutral and explicitly GD construction. The recorder checks dispatch and supplied fixtures only. None of these four modes generates real rooms.

## Managed identity checks

The standard Godot runs above do not cover managed identity. In a separate managed test of `GetLevelDescription`, compare `RoomDescriptionGrid2D.RoomTemplates` entries by reference before generation can relax constraints:

| Node modes | Default | Override | Same layer and entry |
|---|---|---|---|
| `-1`, `2` | `-1` | `-1` | Same object, `NoRepeat` |
| `-1`, `1` | `1` | `-1` | Same object, `NoImmediate` |
| `0`, `2` | `1` | `-1` | Different objects, `AllowRepeat` and `NoRepeat` |
| `0`, `2` | `1` | `0` | Same object, `AllowRepeat` |

Different entries with identical geometry, different layers, and different level descriptions must not share template objects.

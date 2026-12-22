// SPDX-FileCopyrightText: 2026 RickyYCheng
// SPDX-License-Identifier: MIT

using System.Collections.Generic;
using System.Diagnostics.Contracts;
using System.Linq;

using Edgar.Geometry;
using Edgar.GraphBasedGenerator.Common;
using Edgar.GraphBasedGenerator.Grid2D;

using Godot;
using Godot.Collections;

[Tool, GlobalClass]
public partial class EdgarManagedGenerator : RefCounted
{
    GraphBasedGeneratorGrid2D<string> _captured_generator;
    Godot.Collections.Dictionary<string, Dictionary> _nodes;
    Array<Dictionary> _edges;
    Array<Godot.Collections.Dictionary<string, Dictionary>> _layers;
    int _minimum_room_distance;
    int? _room_template_repeat_mode_default;
    int? _room_template_repeat_mode_override;

    public EdgarManagedGenerator() { }

    private EdgarManagedGenerator(Godot.Collections.Dictionary<string, Dictionary> nodes, Array<Dictionary> edges, Array<Godot.Collections.Dictionary<string, Dictionary>> layers, int minimum_room_distance, int? room_template_repeat_mode_default, int? room_template_repeat_mode_override)
    {
        _nodes = nodes;
        _edges = edges;
        _layers = layers;
        _minimum_room_distance = minimum_room_distance;
        _room_template_repeat_mode_default = room_template_repeat_mode_default;
        _room_template_repeat_mode_override = room_template_repeat_mode_override;
    }

    private void PrepareGenerator(int? seed)
    {
        if (_captured_generator == null)
        {
            var level_description = GetLevelDescription(_nodes, _edges, _layers, _minimum_room_distance, _room_template_repeat_mode_default, _room_template_repeat_mode_override);
            if (level_description == null)
                throw new System.InvalidOperationException("Managed generator is not initialized. Use cons() first.");
            _captured_generator = new GraphBasedGeneratorGrid2D<string>(level_description);
        }
        if (seed.HasValue)
            _captured_generator.InjectRandomGenerator(new System.Random(seed.Value));
    }

    [Pure]
    private static LevelDescriptionGrid2D<string> GetLevelDescription(Godot.Collections.Dictionary<string, Dictionary> nodes, Array<Dictionary> edges, Array<Godot.Collections.Dictionary<string, Dictionary>> layers, int minimum_room_distance = 0, int? room_template_repeat_mode_default = null, int? room_template_repeat_mode_override = null)
    {
        if (nodes == null || edges == null || layers == null)
            return null;

        var level_description = new LevelDescriptionGrid2D<string>()
        {
            MinimumRoomDistance = minimum_room_distance,
            RoomTemplateRepeatModeOverride = EdgarManagedKernel.FromInt(room_template_repeat_mode_override)
        };
        // An unspecified graph default must not erase LevelDescriptionGrid2D's own default.
        if (EdgarManagedKernel.FromInt(room_template_repeat_mode_default) is { } defaultMode)
            level_description.RoomTemplateRepeatModeDefault = defaultMode;

        var layer_template_builders = new List<List<System.Func<RoomTemplateRepeatMode?, RoomTemplateGrid2D>>>(layers.Count);
        foreach (var layer in layers)
        {
            var builders = new List<System.Func<RoomTemplateRepeatMode?, RoomTemplateGrid2D>>(layer.Count);
            foreach (var kv in layer)
            {
                var name = kv.Key;
                var lnk = kv.Value;
                var boundary = new PolygonGrid2D(lnk["boundary"].AsVector2Array().Reverse().Select(pt => new Vector2Int((int)pt.X, (int)pt.Y)));
                var doors = lnk["doors"].AsGodotArray<Vector2[]>().Select(door => door.Select(pt => new Vector2Int((int)pt.X, (int)pt.Y)).ToArray()).ToArray();

                var doors_list = new List<DoorGrid2D>(doors.Length);
                foreach (var door in doors)
                {
                    var pt = door[0];
                    for (var i = 1; i < door.Length; i++)
                    {
                        doors_list.Add(new DoorGrid2D(pt, door[i]));
                        pt = door[i];
                    }
                }

                var transformations = lnk.ContainsKey("transformations") ? lnk["transformations"].AsInt32Array().Select(e => (TransformationGrid2D)e).ToList() : [TransformationGrid2D.Identity];

                var manual_door = new ManualDoorModeGrid2D(doors_list);
                builders.Add(repeatMode => new RoomTemplateGrid2D(boundary, manual_door, name, allowedTransformations: transformations, repeatMode: repeatMode));
            }
            layer_template_builders.Add(builders);
        }

        // The shape handler groups transformations by template reference, not name or geometry.
        // Each layer keeps one distinct object per template entry and effective policy.
        var templates = new System.Collections.Generic.Dictionary<(int Layer, RoomTemplateRepeatMode Mode), RoomTemplateGrid2D[]>();
        foreach (var node_name in nodes.Keys)
        {
            var node = nodes[node_name];
            var layer = node["edgar_layer"].AsInt32();
            var is_corridor = node["is_corridor_room"].AsBool();

            var repeatMode = level_description.RoomTemplateRepeatModeOverride
                ?? EdgarManagedKernel.FromInt(node.ContainsKey("repeat_mode") ? node["repeat_mode"].AsInt32() : -1)
                ?? level_description.RoomTemplateRepeatModeDefault
                ?? RoomTemplateRepeatMode.NoRepeat;
            if (!templates.TryGetValue((layer, repeatMode), out var roomTemplates))
            {
                roomTemplates = layer_template_builders[layer].Select(build => build(repeatMode)).ToArray();
                templates.Add((layer, repeatMode), roomTemplates);
            }
            var room_description = new RoomDescriptionGrid2D(is_corridor, roomTemplates.ToList());
            level_description.AddRoom(node_name, room_description);
        }

        foreach (var connection in edges)
        {
            var from_node = connection["from_node"].AsString();
            var to_node = connection["to_node"].AsString();
            level_description.AddConnection(from_node, to_node);
        }

        return level_description;
    }

    public static EdgarManagedGenerator cons(
        Godot.Collections.Dictionary<string, Dictionary> nodes,
        Array<Dictionary> edges,
        Array<Godot.Collections.Dictionary<string, Dictionary>> layers,
        int minimum_room_distance, int room_template_repeat_mode_default, int room_template_repeat_mode_override)
        => new(nodes, edges, layers, minimum_room_distance, room_template_repeat_mode_default, room_template_repeat_mode_override);

    public Dictionary generate_layout()
        => Generate(null);

    public Dictionary generate_layout_with_seed_injection(int seed)
        => Generate(seed);

    private Dictionary Generate(int? seed)
    {
        try
        {
            PrepareGenerator(seed);
            return ReadLayout();
        }
        catch (System.Exception ex)
        {
            GD.PushError($"Managed layout generation failed: {ex}");
            return [];
        }
    }

    private Dictionary ReadLayout()
    {
        var layout = _captured_generator.GenerateLayout();
        if (layout == null) return [];
        return new Dictionary {
            { "rooms", new Array(layout.Rooms.Select(room => (Variant)new Dictionary
                {
                    { "room", room.Room },
                    { "position", new Vector2(room.Position.X, room.Position.Y) },
                    { "outline", new Array(room.Outline.GetPoints().Select(pt => (Variant)new Vector2(pt.X, pt.Y))) },
                    { "is_corridor", room.IsCorridor },
                    { "transformation", (int)room.Transformation },
                    { "doors", new Array(room.Doors.Select(door => (Variant)new Dictionary{ { "from_room", door.FromRoom }, { "to_room", door.ToRoom }, { "door_line", new Dictionary { { "from", new Vector2(door.DoorLine.From.X, door.DoorLine.From.Y) }, { "to", new Vector2(door.DoorLine.To.X, door.DoorLine.To.Y) } } } })) },
                    { "template", room.RoomTemplate.Name },
                }))
            }
        };
    }

    public void inject_seed(int seed)
    {
        try
        {
            PrepareGenerator(seed);
        }
        catch (System.Exception ex)
        {
            GD.PushError($"Managed seed injection failed: {ex}");
        }
    }
}

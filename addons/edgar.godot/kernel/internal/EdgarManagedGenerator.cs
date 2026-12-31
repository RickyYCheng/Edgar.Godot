// SPDX-FileCopyrightText: 2026 RickyYCheng
// SPDX-License-Identifier: MIT

using System.Linq;
using Edgar.Geometry;
using Edgar.Generators.Common;
using Edgar.Generators.Grid2D;
using Godot;
using Godot.Collections;
using Templates = System.Collections.Generic.List<Edgar.Generators.Grid2D.RoomTemplateGrid2D>;

namespace Edgar.Kernel;

[Tool]
internal partial class EdgarManagedGenerator : RefCounted
{
    private const int IterationLimit = 12000;

    private GraphBasedGeneratorGrid2D<string> _generator;
    private readonly GodotRandom _random = new();

    public static EdgarManagedGenerator cons(Dictionary nodes, Array edges, Array layers,
        int minimum_room_distance = 0, int room_template_repeat_mode_default = -1,
        int room_template_repeat_mode_override = -1)
    {
        try
        {
            var level = ReadLevel(nodes, edges, layers, minimum_room_distance,
                room_template_repeat_mode_default, room_template_repeat_mode_override);
            var adapter = new EdgarManagedGenerator
            {
                _generator = new(level, new() { EarlyStopIfIterationsExceeded = IterationLimit }),
            };
            adapter._generator.InjectRandomGenerator(adapter._random);
            return adapter;
        }
        catch (System.Exception ex)
        {
            GD.PushError($"Edgar: invalid managed level. {ex.Message}");
            return null;
        }
    }

    private static LevelDescriptionGrid2D<string> ReadLevel(Dictionary nodes, Array edges, Array layers,
        int distance, int defaultMode, int overrideMode)
    {
        var level = new LevelDescriptionGrid2D<string>
        {
            MinimumRoomDistance = distance,
            RoomTemplateRepeatModeOverride = EdgarManagedKernel.FromInt(overrideMode),
        };
        if (EdgarManagedKernel.FromInt(defaultMode) is { } fallback)
            level.RoomTemplateRepeatModeDefault = fallback;

        // Each template is shared within one layer and effective repeat policy.
        var cache = new System.Collections.Generic.Dictionary<(int, RoomTemplateRepeatMode?), Templates>();
        foreach (var (key, value) in nodes)
        {
            var node = value.AsGodotDictionary();
            var layer = node["edgar_layer"].AsInt32();
            var mode = level.RoomTemplateRepeatModeOverride
                ?? EdgarManagedKernel.FromInt(node.TryGetValue("repeat_mode", out var repeat) ? repeat.AsInt32() : -1)
                ?? level.RoomTemplateRepeatModeDefault;
            if (!cache.TryGetValue((layer, mode), out var templates))
            {
                templates = [];
                foreach (var (name, link) in layers[layer].AsGodotDictionary())
                    templates.Add(ReadTemplate(name.AsString(), link.AsGodotDictionary(), mode));
                cache.Add((layer, mode), templates);
            }
            level.AddRoom(key.AsString(), new RoomDescriptionGrid2D(node["is_corridor_room"].AsBool(), templates));
        }

        foreach (var item in edges)
        {
            var edge = item.AsGodotDictionary();
            level.AddConnection(edge["from_node"].AsString(), edge["to_node"].AsString());
        }
        return level;
    }

    private static RoomTemplateGrid2D ReadTemplate(string name, Dictionary link, RoomTemplateRepeatMode? mode)
    {
        static Vector2Int Point(Vector2 point) => new((int)point.X, (int)point.Y);

        var boundary = new PolygonGrid2D(link["boundary"].AsVector2Array().Reverse().Select(Point));
        var doors = new System.Collections.Generic.List<DoorGrid2D>();
        foreach (var line in link["doors"].AsGodotArray())
        {
            var points = line.AsVector2Array();
            for (var i = 1; i < points.Length; ++i)
                doors.Add(new(Point(points[i - 1]), Point(points[i])));
        }

        var transforms = link.TryGetValue("transformations", out var allowed)
            ? allowed.AsInt32Array().Select(x => (TransformationGrid2D)x).ToList()
            : [TransformationGrid2D.Identity];
        return new RoomTemplateGrid2D(boundary, new ManualDoorModeGrid2D(doors), name,
            allowedTransformations: transforms, repeatMode: mode);
    }

    public void inject_seed(Variant seed) => ApplySeed(seed);

    private bool ApplySeed(Variant seed)
    {
        if (_generator == null || is_generating() || seed.VariantType is not (Variant.Type.Int or Variant.Type.Float))
            return false;
        var value = seed.AsDouble();
        if (!double.IsFinite(value) || value != System.Math.Truncate(value) ||
            value < int.MinValue || value > uint.MaxValue)
            return false;
        _random.Reset(unchecked((int)(long)value));
        return true;
    }

    public bool is_generating() => _generator?.IsGenerating == true;

    public bool begin_generation(Variant seed = default) =>
        _generator != null && !is_generating() &&
        (seed.VariantType == Variant.Type.Nil || ApplySeed(seed)) && _generator.BeginGeneration();

    public void cancel_generation() => _generator?.CancelGeneration();

    public Dictionary step_generation(long max_iterations = 64, long max_milliseconds = 2)
    {
        try
        {
            if (_generator == null)
                return Report("idle", true);
            // Preserve idle and pending cancellation even when the supplied budget is invalid.
            var iterations = max_iterations is > 0 and <= int.MaxValue ? (int)max_iterations : 0;
            var milliseconds = max_milliseconds is >= 0 and <= int.MaxValue ? (int)max_milliseconds : -1;
            var step = _generator.Step(iterations, milliseconds);
            var (status, error) = step.Status switch
            {
                GenerationStatus.Idle => ("idle", ""),
                GenerationStatus.Running => ("running", ""),
                GenerationStatus.Success => ("success", ""),
                GenerationStatus.Cancelled => ("cancelled", "Cancelled."),
                GenerationStatus.IterationLimit => ("iteration_limit", "Iteration limit exceeded."),
                GenerationStatus.TimeLimit => ("time_limit", "Time limit exceeded."),
                GenerationStatus.NoSolution => ("no_solution", "No compatible layout."),
                GenerationStatus.InvalidBudget => ("invalid_budget", "Invalid generation budget."),
                _ => ("error", "Unknown generation status."),
            };
            return Report(status, step.Done, step.Iterations, step.ElapsedMilliseconds, step.Layout, error);
        }
        catch (System.Exception ex)
        {
            return Report("error", true, _generator.IterationsCount, _generator.TimeTotal, error: ex.Message);
        }
    }

    private static Dictionary Report(string status, bool done, int iterations = 0, long elapsed = 0,
        LayoutGrid2D<string> layout = null, string error = "") => new()
    {
        ["status"] = status, ["done"] = done, ["iterations"] = iterations, ["elapsed_ms"] = elapsed,
        ["layout"] = Encode(layout), ["error"] = error,
    };

    public Dictionary generate_layout_with_seed_injection(Variant seed) =>
        ApplySeed(seed) ? generate_layout() : new Dictionary();

    public Dictionary generate_layout()
    {
        if (!begin_generation())
            return new();
        Dictionary step;
        do
        {
            step = step_generation(int.MaxValue, 0);
        } while (!step["done"].AsBool());
        return step["layout"].AsGodotDictionary();
    }

    private static Dictionary Encode(LayoutGrid2D<string> layout)
    {
        if (layout == null)
            return new();
        static Vector2 Point(Vector2Int p) => new(p.X, p.Y);

        var rooms = new Array<Dictionary>();
        foreach (var room in layout.Rooms)
        {
            var doors = new Array<Dictionary>();
            foreach (var door in room.Doors)
            {
                doors.Add(new Dictionary
                {
                    ["from_room"] = door.FromRoom, ["to_room"] = door.ToRoom,
                    ["door_line"] = new Dictionary
                    {
                        ["from"] = Point(door.DoorLine.From), ["to"] = Point(door.DoorLine.To),
                    },
                });
            }
            rooms.Add(new Dictionary
            {
                ["room"] = room.Room, ["position"] = Point(room.Position),
                ["outline"] = room.Outline.GetPoints().Select(Point).ToArray(),
                ["is_corridor"] = room.IsCorridor, ["transformation"] = (int)room.Transformation,
                ["doors"] = doors, ["template"] = room.RoomTemplate.Name,
            });
        }
        return new Dictionary { ["rooms"] = rooms };
    }
}

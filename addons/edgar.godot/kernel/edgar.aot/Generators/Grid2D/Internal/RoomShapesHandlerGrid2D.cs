using System;
using System.Collections.Generic;
using System.Linq;
using Edgar.Generators.Common;
using Edgar.Generators.Common.Configurations;
using Edgar.Generators.Common.LayoutOperations;
using Edgar.Generators.Common.Layouts;
using Edgar.Graphs;

namespace Edgar.Generators.Grid2D.Internal;

internal sealed class RoomShapesHandlerGrid2D<TRoom> :
    IRoomShapesHandler<ILayout<RoomNode<TRoom>, ConfigurationGrid2D<TRoom, EnergyData>>, RoomNode<TRoom>,
        RoomTemplateInstanceGrid2D>
{
    private readonly IGraph<RoomNode<TRoom>> rooms;
    private readonly ILevelDescription<RoomNode<TRoom>> level;
    private readonly RoomTemplateRepeatMode? overrideMode;
    private readonly RoomTemplateRepeatMode? defaultMode;
    private readonly Dictionary<RoomNode<TRoom>, List<RoomTemplateInstanceGrid2D>> shapes;

    public RoomShapesHandlerGrid2D(
        ILevelDescription<RoomNode<TRoom>> level,
        Dictionary<RoomNode<TRoom>, List<RoomTemplateInstanceGrid2D>> shapes,
        RoomTemplateRepeatMode? repeatModeOverride, RoomTemplateRepeatMode? repeatModeDefault)
    {
        this.level = level;
        rooms = level.GetGraphWithoutCorridors();
        this.shapes = shapes;
        overrideMode = repeatModeOverride;
        defaultMode = repeatModeDefault;
    }

    public List<RoomTemplateInstanceGrid2D> GetPossibleShapesForNode(
        ILayout<RoomNode<TRoom>, ConfigurationGrid2D<TRoom, EnergyData>> layout, RoomNode<TRoom> node,
        bool tryToFixEmpty = false)
    {
        var available = shapes[node];
        if (level.GetRoomDescription(node).IsCorridor)
            return [.. available];

        var mode = overrideMode;
        while (mode != RoomTemplateRepeatMode.AllowRepeat)
        {
            var excluded = new HashSet<RoomTemplateGrid2D>();
            foreach (var placed in layout.GetAllConfigurations())
            {
                if (placed.Room.Equals(node))
                    continue;
                var template = placed.RoomShape.RoomTemplate;
                var rule = mode ?? template.RepeatMode ?? defaultMode;
                if (rule == RoomTemplateRepeatMode.NoRepeat ||
                    (rule == RoomTemplateRepeatMode.NoImmediate && rooms.HasEdge(node, placed.Room)))
                    excluded.Add(template);
            }
            var choices = available.Where(shape => !excluded.Contains(shape.RoomTemplate)).ToList();
            if (choices.Count > 0 || !tryToFixEmpty)
                return choices;
            mode = mode == RoomTemplateRepeatMode.NoImmediate
                ? RoomTemplateRepeatMode.AllowRepeat : RoomTemplateRepeatMode.NoImmediate;
        }
        return [.. available];
    }

    public RoomTemplateInstanceGrid2D ChooseInitialShape(RoomNode<TRoom> node,
        List<RoomTemplateInstanceGrid2D> shuffled, Random random)
    {
        // A template with four rotations has the same weight as a symmetric one.
        var templates = ((RoomDescriptionGrid2D)level.GetRoomDescription(node)).RoomTemplates;
        var selected = templates[random.Next(templates.Count)];
        return shuffled.FirstOrDefault(shape => shape.RoomTemplate == selected) ?? shuffled[0];
    }

    public bool CanPerturbShape(RoomNode<TRoom> node) => shapes[node].Count > 2;
}

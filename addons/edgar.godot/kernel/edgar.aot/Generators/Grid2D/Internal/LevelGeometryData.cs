using System;
using System.Collections.Generic;
using System.Linq;
using Edgar.Geometry;
using Edgar.Generators.Common;
using Edgar.Algorithms.DataStructures.Common;

namespace Edgar.Generators.Grid2D.Internal
{
    public class LevelGeometryData<TRoom>
    {
        public Dictionary<TRoom, RoomDescriptionGrid2D> RoomDescriptions { get; set; }

        public List<RoomTemplateGrid2D> RoomTemplates { get; set; }

        public Dictionary<RoomTemplateGrid2D, List<RoomTemplateInstanceGrid2D>> RoomTemplateInstances { get; set; }

        public static LevelGeometryData<TRoom> Create(
            ILevelDescription<TRoom> levelDescription,
            Func<RoomTemplateGrid2D, List<RoomTemplateInstanceGrid2D>> roomTemplateInstanceFactory,
            List<RoomTemplateGrid2D> additionalRoomTemplates = null)
        {
            var descriptions = levelDescription.GetGraph().Vertices
                .ToDictionary(x => x, x => (RoomDescriptionGrid2D)levelDescription.GetRoomDescription(x));
            var templates = descriptions.Values.SelectMany(x => x.RoomTemplates)
                .Concat(additionalRoomTemplates ?? []).Distinct().ToList();
            var instances = templates.ToDictionary(x => x, roomTemplateInstanceFactory);
            var index = 0;
            foreach (var variants in instances.Values)
            {
                if (variants.Count == 0)
                    throw new ArgumentException("A template needs at least one orientation.");
                foreach (var shape in variants)
                    shape.RoomShapeAlias = new IntAlias<PolygonGrid2D>(index++, shape.RoomShape);
            }

            return new LevelGeometryData<TRoom>
            {
                RoomDescriptions = descriptions,
                RoomTemplates = templates,
                RoomTemplateInstances = instances,
            };
        }
    }
}

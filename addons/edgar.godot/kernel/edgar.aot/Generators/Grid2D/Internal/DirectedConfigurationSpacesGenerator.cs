using System.Collections.Generic;
using Edgar.Geometry;
using Edgar.Generators.Common.Doors;

using Edgar.Algorithms.Algorithms.Common;
using Edgar.Algorithms.Algorithms.Polygons;

namespace Edgar.Generators.Grid2D.Internal
{
    public class DirectedConfigurationSpacesGenerator
    {
        private readonly ConfigurationSpacesGenerator generator;
        private readonly ILineIntersection<OrthogonalLineGrid2D> lineIntersection;

        public DirectedConfigurationSpacesGenerator(IPolygonOverlap<PolygonGrid2D> polygonOverlap,
            ILineIntersection<OrthogonalLineGrid2D> lineIntersection, DefaultDoorSocketResolver doorSocketResolver = null)
        {
            this.lineIntersection = lineIntersection;
            generator = new ConfigurationSpacesGenerator(polygonOverlap, DoorHandler.DefaultHandler, lineIntersection,
                new GridPolygonUtils(), doorSocketResolver);
        }

        public ConfigurationSpace GetConfigurationSpaceOverCorridors(RoomTemplateInstanceGrid2D roomTemplateInstance,
            RoomTemplateInstanceGrid2D fixedRoomTemplateInstance, List<RoomTemplateInstanceGrid2D> corridors,
            ConfigurationSpaceDirection direction)
        {
            var configurationSpaceLines = new List<OrthogonalLineGrid2D>();

            foreach (var corridor in corridors)
            {
                var corridorConfigurationSpace = GetConfigurationSpaceOverCorridor(
                    roomTemplateInstance.RoomShape, roomTemplateInstance.DoorLines,
                    fixedRoomTemplateInstance.RoomShape, fixedRoomTemplateInstance.DoorLines,
                    corridor.RoomShape, corridor.DoorLines, direction);

                configurationSpaceLines.AddRange(corridorConfigurationSpace.Lines);
            }

            configurationSpaceLines = lineIntersection.RemoveIntersections(configurationSpaceLines);

            return new ConfigurationSpace()
            {
                Lines = configurationSpaceLines,
            };
        }

        public ConfigurationSpace GetConfigurationSpaceOverCorridor(PolygonGrid2D polygon, IDoorModeGrid2D doorsMode,
            PolygonGrid2D fixedPolygon, IDoorModeGrid2D fixedDoorsMode, PolygonGrid2D corridor,
            IDoorModeGrid2D corridorDoorsMode, ConfigurationSpaceDirection direction)
        {
            var doorLines = doorsMode.GetDoors(polygon);
            var doorLinesFixed = fixedDoorsMode.GetDoors(fixedPolygon);
            var doorLinesCorridor = corridorDoorsMode.GetDoors(corridor);

            return GetConfigurationSpaceOverCorridor(polygon, doorLines, fixedPolygon, doorLinesFixed, corridor,
                doorLinesCorridor, direction);
        }

        public ConfigurationSpace GetConfigurationSpaceOverCorridor(PolygonGrid2D polygon,
            List<DoorLineGrid2D> doorLines, PolygonGrid2D fixedPolygon, List<DoorLineGrid2D> fixedDoorLines,
            PolygonGrid2D corridor, List<DoorLineGrid2D> corridorDoorLines, ConfigurationSpaceDirection direction)
        {
            return generator.OverCorridor(polygon, doorLines, fixedPolygon, fixedDoorLines, corridor,
                corridorDoorLines, direction);
        }

        public ConfigurationSpaceGrid2D GetConfigurationSpace(PolygonGrid2D polygon, IDoorModeGrid2D doorsMode,
            PolygonGrid2D fixedCenter,
            IDoorModeGrid2D fixedDoorsMode, ConfigurationSpaceDirection direction, List<int> offsets = null)
        {
            var doorLinesFixed = fixedDoorsMode.GetDoors(fixedCenter);
            var doorLines = doorsMode.GetDoors(polygon);

            return generator.GetConfigurationSpace(polygon, doorLines, fixedCenter, doorLinesFixed, offsets, direction);
        }

        public ConfigurationSpaceGrid2D GetConfigurationSpace(RoomTemplateInstanceGrid2D roomTemplateInstance,
            RoomTemplateInstanceGrid2D fixedRoomTemplateInstance, ConfigurationSpaceDirection direction,
            List<int> offsets = null)
        {
            return generator.GetConfigurationSpace(roomTemplateInstance.RoomShape, roomTemplateInstance.DoorLines,
                fixedRoomTemplateInstance.RoomShape, fixedRoomTemplateInstance.DoorLines, offsets, direction);
        }
    }
}

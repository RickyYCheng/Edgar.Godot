using System;
using System.Collections.Generic;
using System.Linq;
using Edgar.Geometry;
using Edgar.Generators.Common;
using Edgar.Generators.Common.Doors;

using Edgar.Algorithms.Algorithms.Common;
using Edgar.Algorithms.Algorithms.Polygons;
using IRoomDescription = Edgar.Generators.Common.RoomTemplates.IRoomDescription;

namespace Edgar.Generators.Grid2D.Internal
{
    /// <summary>
    /// Class responsible for generating configuration spaces.
    /// </summary>
    public class ConfigurationSpacesGenerator
    {
        private readonly IPolygonOverlap<PolygonGrid2D> polygonOverlap;
        private readonly ILineIntersection<OrthogonalLineGrid2D> lineIntersection;
        private readonly IPolygonUtils<PolygonGrid2D> polygonUtils;
        private readonly DefaultDoorSocketResolver doorSocketResolver;

        public ConfigurationSpacesGenerator(
            IPolygonOverlap<PolygonGrid2D> polygonOverlap,
            IDoorHandler<DoorLine> doorHandler,
            ILineIntersection<OrthogonalLineGrid2D> lineIntersection,
            IPolygonUtils<PolygonGrid2D> polygonUtils,
            DefaultDoorSocketResolver doorSocketResolver = null)
        {
            this.polygonOverlap = polygonOverlap;
            this.lineIntersection = lineIntersection;
            this.polygonUtils = polygonUtils;
            this.doorSocketResolver = doorSocketResolver ?? new DefaultDoorSocketResolver();
        }

        public Dictionary<Tuple<TNode, TNode>, IRoomDescription> GetNodesToCorridorMapping<TNode>(
            ILevelDescription<TNode> mapDescription)
        {
            var mapping = new Dictionary<Tuple<TNode, TNode>, IRoomDescription>();

            var graph = mapDescription.GetGraph();

            foreach (var room in graph.Vertices)
            {
                var roomDescription = mapDescription.GetRoomDescription(room);

                if (roomDescription.IsCorridor)
                {
                    var neighbors = graph.GetNeighbors(room).ToList();
                    mapping.Add(new Tuple<TNode, TNode>(neighbors[0], neighbors[1]), roomDescription);
                    mapping.Add(new Tuple<TNode, TNode>(neighbors[1], neighbors[0]), roomDescription);
                }
            }

            return mapping;
        }

        public ConfigurationSpace GetConfigurationSpaceOverCorridors(RoomTemplateInstanceGrid2D roomTemplateInstance,
            RoomTemplateInstanceGrid2D fixedRoomTemplateInstance, List<RoomTemplateInstanceGrid2D> corridors)
        {
            var configurationSpaceLines = new List<OrthogonalLineGrid2D>();

            foreach (var corridor in corridors)
            {
                var corridorConfigurationSpace = GetConfigurationSpaceOverCorridor(
                    roomTemplateInstance.RoomShape, roomTemplateInstance.DoorLines,
                    fixedRoomTemplateInstance.RoomShape, fixedRoomTemplateInstance.DoorLines,
                    corridor.RoomShape, corridor.DoorLines);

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
            IDoorModeGrid2D corridorDoorsMode)
        {
            var doorLines = doorsMode.GetDoors(polygon);
            var doorLinesFixed = fixedDoorsMode.GetDoors(fixedPolygon);
            var doorLinesCorridor = corridorDoorsMode.GetDoors(corridor);

            return GetConfigurationSpaceOverCorridor(polygon, doorLines, fixedPolygon, doorLinesFixed, corridor,
                doorLinesCorridor);
        }

        public ConfigurationSpace GetConfigurationSpaceOverCorridor(PolygonGrid2D polygon,
            List<DoorLineGrid2D> doorLines, PolygonGrid2D fixedPolygon, List<DoorLineGrid2D> fixedDoorLines,
            PolygonGrid2D corridor, List<DoorLineGrid2D> corridorDoorLines)
        {
            return OverCorridor(polygon, doorLines, fixedPolygon, fixedDoorLines, corridor, corridorDoorLines, null);
        }

        internal ConfigurationSpace OverCorridor(PolygonGrid2D moving, List<DoorLineGrid2D> movingDoors,
            PolygonGrid2D fixedRoom, List<DoorLineGrid2D> fixedDoors, PolygonGrid2D corridor,
            List<DoorLineGrid2D> corridorDoors, ConfigurationSpaceDirection? direction)
        {
            // Keep the door that produced each interval until the two legs have been paired.
            var entry = Placements(corridor, corridorDoors, fixedRoom, fixedDoors, direction, true);
            var exit = Placements(moving, movingDoors, corridor, corridorDoors, direction, false);
            var lines = new List<OrthogonalLineGrid2D>();
            foreach (var (outgoing, exitDoor) in exit)
            foreach (var (incoming, entryDoor) in entry)
            {
                if (entryDoor.Equals(exitDoor) ||
                    (entryDoor.Length == 0 && exitDoor.Length == 0 && entryDoor.Line.Length == 0 &&
                     exitDoor.Line.Length == 0 && entryDoor.Line.From == exitDoor.Line.From))
                    continue;

                var x = incoming.GetNormalized();
                var y = outgoing.GetNormalized();
                if (x.Length < y.Length)
                    (x, y) = (y, x);

                // Parallel translations span an interval. Perpendicular ones span a rectangle.
                if (y.Length == 0 || x.GetDirection() == y.GetDirection())
                {
                    var sum = new OrthogonalLineGrid2D(x.From + y.From, x.To + y.To, x.GetDirection());
                    if (sum.Length != 0 && outgoing.GetDirection() == OrthogonalLineGrid2D.GetOppositeDirection(sum.GetDirection()))
                        sum = sum.SwitchOrientation();
                    AddNonOverlapping(moving, fixedRoom, sum, lines);
                }
                else
                {
                    foreach (var point in y.GetPoints())
                        AddNonOverlapping(moving, fixedRoom, x + point, lines);
                }
            }

            return new ConfigurationSpace { Lines = lineIntersection.RemoveIntersections(lines) };
        }

        private List<(OrthogonalLineGrid2D, DoorLineGrid2D)> Placements(PolygonGrid2D moving,
            List<DoorLineGrid2D> movingDoors, PolygonGrid2D fixedRoom, List<DoorLineGrid2D> fixedDoors,
            ConfigurationSpaceDirection? direction, bool entering)
        {
            var result = new List<(OrthogonalLineGrid2D, DoorLineGrid2D)>();
            var parts = new List<OrthogonalLineGrid2D>();
            foreach (var source in Sources(movingDoors, fixedDoors, direction, null))
            {
                parts.Clear();
                AddNonOverlapping(moving, fixedRoom, source.ConfigurationSpaceLine, parts);
                foreach (var line in parts)
                    result.Add((line, entering ? source.OtherDoorLine : source.DoorLine));
            }

            return result;
        }

        private IEnumerable<ConfigurationSpaceSourceGrid2D> Sources(List<DoorLineGrid2D> movingDoors,
            List<DoorLineGrid2D> fixedDoors, ConfigurationSpaceDirection? direction, List<int> offsets)
        {
            if (offsets is { Count: 0 })
                throw new ArgumentException("There must be at least one offset if they are set", nameof(offsets));

            var forward = direction == ConfigurationSpaceDirection.FromFixedToMoving;
            var merged = DoorUtils.MergeDoorLines(fixedDoors);
            foreach (var a in DoorUtils.MergeDoorLines(movingDoors))
            {
                if (direction.HasValue && a.Type == (forward ? DoorType.Exit : DoorType.Entrance))
                    continue;

                var step = -1 * a.Line.GetDirectionVector();
                foreach (var b in merged)
                {
                    if (direction.HasValue && b.Type == (forward ? DoorType.Entrance : DoorType.Exit))
                        continue;
                    if (a.Length != b.Length || b.Line.GetDirectionVector() != step ||
                        !doorSocketResolver.AreCompatible(a.DoorSocket, b.DoorSocket))
                        continue;

                    var origin = b.Line.From - a.Line.From + b.Length * step;
                    for (var i = 0; i < (offsets?.Count ?? 1); ++i)
                    {
                        var start = origin + (offsets?[i] ?? 0) * new Vector2Int(-step.Y, step.X);
                        var end = start + (a.Line.Length + b.Line.Length) * step;
                        var line = new OrthogonalLineGrid2D(start, end, b.Line.GetDirection());
                        yield return new ConfigurationSpaceSourceGrid2D(line, b, a);
                    }
                }
            }
        }

        internal ConfigurationSpaceGrid2D GetConfigurationSpace(PolygonGrid2D polygon, List<DoorLineGrid2D> doorLines,
            PolygonGrid2D fixedCenter, List<DoorLineGrid2D> doorLinesFixed, List<int> offsets = null,
            ConfigurationSpaceDirection? direction = null)
        {
            var sources = Sources(doorLines, doorLinesFixed, direction, offsets).ToList();
            var lines = new List<OrthogonalLineGrid2D>();
            foreach (var source in sources)
                AddNonOverlapping(polygon, fixedCenter, source.ConfigurationSpaceLine, lines);
            return new ConfigurationSpaceGrid2D(lineIntersection.RemoveIntersections(lines), sources);
        }

        private void AddNonOverlapping(PolygonGrid2D moving, PolygonGrid2D fixedRoom, OrthogonalLineGrid2D line,
            List<OrthogonalLineGrid2D> result)
        {
            var start = line.From;
            var blocked = false;
            foreach (var (position, overlap) in polygonOverlap.OverlapAlongLine(moving, fixedRoom, line))
            {
                if (!blocked && overlap && start != position)
                    result.Add(new OrthogonalLineGrid2D(start, position - line.GetDirectionVector(), line.GetDirection()));

                blocked = overlap;
                start = position;
            }

            if (!blocked)
                result.Add(new OrthogonalLineGrid2D(start, line.To, line.GetDirection()));
        }

        public ConfigurationSpaceGrid2D GetConfigurationSpace(PolygonGrid2D polygon, IDoorModeGrid2D doorsMode,
            PolygonGrid2D fixedCenter,
            IDoorModeGrid2D fixedDoorsMode, List<int> offsets = null)
        {
            var doorLinesFixed = fixedDoorsMode.GetDoors(fixedCenter);
            var doorLines = doorsMode.GetDoors(polygon);

            return GetConfigurationSpace(polygon, doorLines, fixedCenter, doorLinesFixed, offsets);
        }

        public ConfigurationSpaceGrid2D GetConfigurationSpace(RoomTemplateInstanceGrid2D roomTemplateInstance,
            RoomTemplateInstanceGrid2D fixedRoomTemplateInstance, List<int> offsets = null)
        {
            return GetConfigurationSpace(roomTemplateInstance.RoomShape, roomTemplateInstance.DoorLines,
                fixedRoomTemplateInstance.RoomShape, fixedRoomTemplateInstance.DoorLines, offsets);
        }

        public List<RoomTemplateInstanceGrid2D> GetRoomTemplateInstances(RoomTemplateGrid2D roomTemplate)
        {
            var result = new List<RoomTemplateInstanceGrid2D>();
            var doorLines = roomTemplate.Doors.GetDoors(roomTemplate.Outline);
            var shape = roomTemplate.Outline;

            foreach (var transformation in roomTemplate.AllowedTransformations)
            {
                var transformedShape = shape.Transform(transformation);
                var smallestPoint = transformedShape.BoundingRectangle.A;

                // Both the shape and doors are moved so the polygon is in the first quadrant and touches axes
                transformedShape = transformedShape + (-1 * smallestPoint);
                transformedShape = polygonUtils.NormalizePolygon(transformedShape);
                var transformedDoorLines = doorLines
                    .Select(x => DoorUtils.TransformDoorLine(x, transformation))
                    .Select(x => new DoorLineGrid2D(x.Line + (-1 * smallestPoint), x.Length, x.DoorSocket, x.Type))
                    .ToList();

                // Check if we already have the same room shape (together with door lines)
                var sameRoomShapeFound = false;
                foreach (var roomInfo in result)
                {
                    if (roomInfo.RoomShape.Equals(transformedShape) &&
                        roomInfo.DoorLines.SequenceEqualWithoutOrder(transformedDoorLines))
                    {
                        roomInfo.Transformations.Add(transformation);

                        sameRoomShapeFound = true;
                        break;
                    }
                }

                if (sameRoomShapeFound)
                    continue;

                result.Add(new RoomTemplateInstanceGrid2D(roomTemplate, transformedShape, transformedDoorLines,
                    new List<TransformationGrid2D>() {transformation}));
            }

            return result;
        }
    }
}

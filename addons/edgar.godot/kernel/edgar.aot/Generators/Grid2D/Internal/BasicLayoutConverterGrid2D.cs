using System;
using System.Collections.Generic;
using System.Linq;
using Edgar.Geometry;
using Edgar.Generators.Common;
using Edgar.Generators.Common.Configurations;
using Edgar.Generators.Common.LayoutConverters;
using Edgar.Generators.Common.Layouts;
using Edgar.Common;
using Edgar.Common.Interfaces;

namespace Edgar.Generators.Grid2D.Internal
{
    /// <summary>
    /// Converts layout from its internal representation to a representation more suitable for users.
    /// </summary>
    /// <typeparam name="TNode"></typeparam>
    /// <typeparam name="TConfiguration"></typeparam>
    public class BasicLayoutConverterGrid2D<TNode, TConfiguration> :
        ILayoutConverter<ILayout<RoomNode<TNode>, TConfiguration>, LayoutGrid2D<TNode>>, IRandomInjectable
        where TConfiguration : IConfiguration<RoomTemplateInstanceGrid2D, Vector2Int, RoomNode<TNode>>
    {
        protected readonly LevelDescriptionGrid2D<TNode> MapDescription;
        protected Random Random;
        protected readonly ConfigurationSpacesGrid2D<TConfiguration, RoomNode<TNode>> ConfigurationSpaces;

        public BasicLayoutConverterGrid2D(LevelDescriptionGrid2D<TNode> mapDescription,
            ConfigurationSpacesGrid2D<TConfiguration, RoomNode<TNode>> configurationSpaces)
        {
            MapDescription = mapDescription;
            ConfigurationSpaces = configurationSpaces;
        }

        public LayoutGrid2D<TNode> Convert(ILayout<RoomNode<TNode>, TConfiguration> layout, bool addDoors) =>
            Convert(layout, addDoors, Random);

        // Progress listeners must never advance the generator's random stream.
        internal LayoutGrid2D<TNode> Snapshot(ILayout<RoomNode<TNode>, TConfiguration> layout, bool addDoors) =>
            Convert(layout, addDoors, new Random(0));

        private LayoutGrid2D<TNode> Convert(ILayout<RoomNode<TNode>, TConfiguration> layout, bool addDoors, Random rng)
        {
            var rooms = new List<LayoutRoomGrid2D<TNode>>();
            var byId = new Dictionary<TNode, LayoutRoomGrid2D<TNode>>();
            var fixedRooms = MapDescription.Constraints?.ToDictionary(x => x.Room);
            foreach (var node in layout.Graph.Vertices)
            {
                if (!layout.GetConfiguration(node, out var configuration))
                    continue;
                var id = node.Room;
                var instance = configuration.RoomShape;
                var transformation = fixedRooms != null && fixedRooms.TryGetValue(id, out var constraint)
                    ? constraint.Transformation : instance.Transformations.GetRandom(rng);
                var shape = instance.RoomTemplate.Outline.Transform(transformation);
                var offset = shape.BoundingRectangle.A - instance.RoomShape.BoundingRectangle.A;
                var description = MapDescription.GetRoomDescription(id);
                var room = new LayoutRoomGrid2D<TNode>(id, shape, configuration.Position - offset,
                    description.IsCorridor, instance.RoomTemplate, description, transformation);
                rooms.Add(room);
                if (addDoors)
                {
                    room.Doors = [];
                    byId.Add(id, room);
                }
            }

            if (addDoors)
                AddDoors(layout, byId, rng);
            return new LayoutGrid2D<TNode>(rooms);
        }

        private void AddDoors(ILayout<RoomNode<TNode>, TConfiguration> layout,
            Dictionary<TNode, LayoutRoomGrid2D<TNode>> rooms, Random rng)
        {
            var used = new Dictionary<TNode, DoorChoice>();
            foreach (var edge in layout.Graph.Edges)
            {
                if (!rooms.ContainsKey(edge.From.Room) || !rooms.ContainsKey(edge.To.Room))
                    continue;
                var reverse = rooms[edge.To.Room].IsCorridor;
                var a = reverse ? edge.To : edge.From;
                var b = reverse ? edge.From : edge.To;
                layout.GetConfiguration(a, out var first);
                layout.GetConfiguration(b, out var second);
                var left = rooms[a.Room];
                var right = rooms[b.Room];

                var entries = ConfigurationSpaces.AvailableDoors(first, second, reverse);
                IEnumerable<DoorChoice> choices = entries;
                if (left.IsCorridor)
                {
                    if (used.TryGetValue(a.Room, out var exit))
                        choices = DoorChoice.WithExit(entries, [exit]);
                    else
                    {
                        var other = layout.Graph.GetNeighbors(a).Single(node => !node.Equals(b));
                        if (layout.GetConfiguration(other, out var end))
                            choices = DoorChoice.WithExit(entries, ConfigurationSpaces.AvailableDoors(first, end));
                    }
                }

                var choice = DoorChoice.Choose(choices, rng, reverse);
                if (left.IsCorridor)
                    used[a.Room] = choice;
                var entry = choice.Entry;
                var start = entry.Line.GetNthPoint(choice.Low) + first.Position;
                var span = new OrthogonalLineGrid2D(start, start + entry.Length * entry.Line.GetDirectionVector(),
                    entry.Line.GetDirection());
                left.Doors.Add(new(a.Room, b.Room, span + -1 * left.Position, entry.DoorSocket, entry.Type));
                right.Doors.Add(new(b.Room, a.Room, span.SwitchOrientation() + -1 * right.Position,
                    choice.Exit.DoorSocket, choice.Exit.Type));
            }
        }

        public void InjectRandomGenerator(Random random) => Random = random;
    }
}

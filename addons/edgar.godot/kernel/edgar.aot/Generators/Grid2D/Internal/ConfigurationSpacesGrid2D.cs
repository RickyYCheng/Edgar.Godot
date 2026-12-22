using System;
using System.Collections.Generic;
using System.Linq;
using Edgar.Geometry;
using Edgar.Generators.Common;
using Edgar.Generators.Common.Configurations;
using Edgar.Generators.Common.ConfigurationSpaces;
using Edgar.Graphs;
using Edgar.Generators.Common.Doors;
using Edgar.Algorithms.Algorithms.Common;
using Edgar.Algorithms.Algorithms.Polygons;
using Edgar.Common;
using Edgar.Common.Interfaces;
using Variants = System.Collections.Generic.List<Edgar.Generators.Grid2D.Internal.RoomTemplateInstanceGrid2D>;

namespace Edgar.Generators.Grid2D.Internal
{
    public class ConfigurationSpacesGrid2D<TConfiguration, TNode> : IConfigurationSpaces<TConfiguration, Vector2Int>,
        IRandomInjectable
        where TConfiguration : IConfiguration<RoomTemplateInstanceGrid2D, Vector2Int, TNode>
    {
        private readonly ILineIntersection<OrthogonalLineGrid2D> lineIntersection;
        private readonly ConfigurationSpacesGenerator configurationSpacesGenerator;
        private readonly DirectedConfigurationSpacesGenerator directedConfigurationSpacesGenerator;
        private Random random;

        private readonly record struct CacheKey(RoomTemplateInstanceGrid2D Moving, RoomTemplateInstanceGrid2D Fixed,
            Variants Corridors, ConfigurationSpaceDirection Direction);

        private readonly Dictionary<CacheKey, ConfigurationSpaceGrid2D> cache = [];
        private readonly Dictionary<(TNode, TNode), Variants> corridors = [];
        private readonly IGraph<TNode> directedGraph;
        private readonly IGraph<TNode> directedGraphWithoutCorridors;

        public ConfigurationSpacesGrid2D(ILevelDescription<TNode> levelDescription,
            ILineIntersection<OrthogonalLineGrid2D> lineIntersection = null, bool isGraphDirected = false,
            IReadOnlyDictionary<TNode, Variants> shapes = null)
        {
            this.lineIntersection = lineIntersection ?? new OrthogonalLineIntersection();
            var polygonOverlap = new PolygonOverlap();
            configurationSpacesGenerator = new ConfigurationSpacesGenerator(polygonOverlap, DoorHandler.DefaultHandler,
                this.lineIntersection, new GridPolygonUtils());
            if (isGraphDirected)
            {
                directedConfigurationSpacesGenerator =
                    new DirectedConfigurationSpacesGenerator(polygonOverlap, this.lineIntersection);
                directedGraph = levelDescription.GetGraph(false, true);
                directedGraphWithoutCorridors = levelDescription.GetGraph(true, true);
            }
            IndexCorridors(levelDescription, shapes);
        }

        private void IndexCorridors(ILevelDescription<TNode> level, IReadOnlyDictionary<TNode, Variants> shapes)
        {
            // Canonicalize ordered lists once per generator. A lookup in the hot
            // loop then compares references, including the fixed orientation.
            var lists = new HashSet<Variants>(EqualityComparer<Variants>.Create(
                (a, b) => a.SequenceEqual(b), list =>
                {
                    var hash = new HashCode();
                    foreach (var item in list)
                        hash.Add(item);
                    return hash.ToHashCode();
                }));
            var templates = new Dictionary<RoomTemplateGrid2D, Variants>();
            Variants Instances(RoomTemplateGrid2D template)
            {
                if (!templates.TryGetValue(template, out var instances))
                    templates[template] = instances = configurationSpacesGenerator.GetRoomTemplateInstances(template);
                return instances;
            }

            var graph = level.GetGraph();
            foreach (var room in graph.Vertices)
            {
                if (level.GetRoomDescription(room) is not RoomDescriptionGrid2D { IsCorridor: true } description)
                    continue;
                var ends = graph.GetNeighbors(room).ToArray();
                var variants = shapes != null ? shapes[room] : description.RoomTemplates.SelectMany(Instances).ToList();
                if (!lists.TryGetValue(variants, out var group))
                    lists.Add(group = variants);
                corridors.Add((ends[0], ends[1]), group);
                corridors.Add((ends[1], ends[0]), group);
            }
        }

        public bool HaveValidPosition(TConfiguration configuration1, TConfiguration configuration2)
        {
            var space = GetConfigurationSpace(configuration1, configuration2);
            var line = new OrthogonalLineGrid2D(configuration1.Position - configuration2.Position,
                configuration1.Position - configuration2.Position);

            return lineIntersection.DoIntersect(space.Lines, line);
        }

        IConfigurationSpace<Vector2Int> IConfigurationSpaces<TConfiguration, Vector2Int>.GetConfigurationSpace(
            TConfiguration configuration1, TConfiguration configuration2)
        {
            return GetConfigurationSpace(configuration1, configuration2);
        }

        public ConfigurationSpaceGrid2D GetConfigurationSpace(TConfiguration moving, TConfiguration fixedRoom)
        {
            corridors.TryGetValue((moving.Room, fixedRoom.Room), out var variants);
            var graph = variants == null ? directedGraph : directedGraphWithoutCorridors;
            var direction = graph != null && graph.HasEdge(moving.Room, fixedRoom.Room)
                ? ConfigurationSpaceDirection.FromMovingToFixed
                : ConfigurationSpaceDirection.FromFixedToMoving;
            var a = moving.RoomShape;
            var b = fixedRoom.RoomShape;
            var key = new CacheKey(a, b, variants, direction);
            if (cache.TryGetValue(key, out var space))
                return space;

            if (variants == null)
            {
                space = graph == null ? configurationSpacesGenerator.GetConfigurationSpace(a, b)
                    : directedConfigurationSpacesGenerator.GetConfigurationSpace(a, b, direction);
            }
            else
            {
                var sweep = graph == null
                    ? configurationSpacesGenerator.GetConfigurationSpaceOverCorridors(a, b, variants)
                    : directedConfigurationSpacesGenerator.GetConfigurationSpaceOverCorridors(a, b, variants, direction);
                space = new ConfigurationSpaceGrid2D(sweep.Lines, null);
            }
            cache.Add(key, space);
            return space;
        }

        public IConfigurationSpace<Vector2Int> GetMaximumIntersection(TConfiguration mainConfiguration,
            IEnumerable<TConfiguration> configurations)
        {
            return GetMaximumIntersection(mainConfiguration, configurations, out var _);
        }

        internal List<DoorChoice> AvailableDoors(TConfiguration first, TConfiguration second, bool reverse = false)
        {
            var space = reverse ? GetConfigurationSpace(first, second) : GetConfigurationSpace(second, first);
            var delta = reverse ? first.Position - second.Position : second.Position - first.Position;
            return DoorChoice.Available(space, delta, reverse);
        }

        public bool CanConnectCorridor(TConfiguration corridor, TConfiguration first, TConfiguration second) =>
            DoorChoice.WithExit(AvailableDoors(corridor, first), AvailableDoors(corridor, second)).Any();

        public IConfigurationSpace<Vector2Int> GetMaximumIntersection(TConfiguration mainConfiguration,
            IEnumerable<TConfiguration> configurations, out int configurationsSatisfied)
        {
            var spaces = new List<List<OrthogonalLineGrid2D>>();
            foreach (var other in configurations)
            {
                var space = GetConfigurationSpace(mainConfiguration, other);
                if (space.Lines.Length > 0)
                    spaces.Add(space.Lines.Select(line => line + other.Position).ToList());
            }

            spaces.Shuffle(random);
            var bestCount = 0;
            List<OrthogonalLineGrid2D> best = null;
            Visit(0, null, 0);
            configurationsSatisfied = bestCount;
            return best == null ? null : new ConfigurationSpaceGrid2D(best);

            // The first maximum in shuffled order wins. A partial intersection
            // can only shrink, so never visit a branch that cannot improve it.
            void Visit(int start, List<OrthogonalLineGrid2D> current, int count)
            {
                for (var i = start; i < spaces.Count && count + spaces.Count - i > bestCount; i++)
                {
                    var intersection = current == null ? spaces[i] : lineIntersection.GetIntersections(current, spaces[i]);
                    if (intersection.Count == 0)
                        continue;
                    if (count + 1 > bestCount)
                    {
                        best = intersection;
                        bestCount = count + 1;
                    }
                    Visit(i + 1, intersection, count + 1);
                }
            }
        }

        public void InjectRandomGenerator(Random random)
        {
            this.random = random;
        }
    }
}

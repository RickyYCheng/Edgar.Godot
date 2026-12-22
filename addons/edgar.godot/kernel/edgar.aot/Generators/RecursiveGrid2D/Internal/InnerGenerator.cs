using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using Edgar.Geometry;
using Edgar.Generators.Common;
using Edgar.Generators.Common.Configurations;
using Edgar.Generators.Common.Constraints.FixedConfigurationConstraint;
using Edgar.Generators.Common.Doors;
using Edgar.Generators.Common.GeneratorPlanners;
using Edgar.Generators.Common.LayoutControllers;
using Edgar.Generators.Common.LayoutEvolvers.SimulatedAnnealing;
using Edgar.Generators.Common.LayoutGenerators;
using Edgar.Generators.Grid2D;
using Edgar.Generators.Grid2D.Internal;
using Edgar.Graphs;
using Edgar.Algorithms.Algorithms.Common;
using Edgar.Algorithms.Algorithms.Polygons;
using Edgar.Algorithms.DataStructures.Common;
using Edgar.Common.Interfaces;

using ConfigurationSpacesGenerator = Edgar.Generators.Grid2D.Internal.ConfigurationSpacesGenerator;

namespace Edgar.Generators.RecursiveGrid2D.Internal
{
    /// <summary>
    /// Implements a graph-based layout generator that works on the 2D (integer) grid.
    /// </summary>
    public class InnerGenerator<TRoom>
        : GraphBasedGeneratorGrid2DBase<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>>
    {
        private readonly ILevelDescription<RoomNode<TRoom>> levelDescription;
        private readonly LevelDescriptionGrid2D<RoomNode<TRoom>> levelDescriptionConfig;
        private readonly List<RoomNode<TRoom>> relevantRooms;
        private readonly Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>> initialLayout;
        private readonly LevelGeometryData<RoomNode<TRoom>> geometryData;
        private readonly Cluster<RoomNode<TRoom>> cluster;
        private readonly RoomTemplateInstanceGrid2D dummyRoomTemplateInstance;
        private readonly GraphBasedGeneratorConfiguration<RoomNode<TRoom>> configuration;

        private ChainBasedGenerator<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>,
            Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, RoomNode<TRoom>> generator;
        private GeneratorPlanner<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, RoomNode<TRoom>>
            generatorPlanner;
        private SimulatedAnnealingEvolver<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, RoomNode<TRoom>,
            ConfigurationGrid2D<TRoom, EnergyData>> layoutEvolver;
        private ConfigurationSpacesGrid2D<ConfigurationGrid2D<TRoom, EnergyData>, RoomNode<TRoom>>
            configurationSpaces;

        public InnerGenerator(ILevelDescription<RoomNode<TRoom>> levelDescription,
            LevelDescriptionGrid2D<RoomNode<TRoom>> levelDescriptionConfig, List<RoomNode<TRoom>> relevantRooms,
            Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>> initialLayout,
            LevelGeometryData<RoomNode<TRoom>> geometryData, Cluster<RoomNode<TRoom>> cluster,
            RoomTemplateInstanceGrid2D dummyRoomTemplateInstance,
            GraphBasedGeneratorConfiguration<RoomNode<TRoom>> configuration = null)
        {
            this.levelDescription = levelDescription;
            this.levelDescriptionConfig = levelDescriptionConfig;
            this.relevantRooms = relevantRooms;
            this.initialLayout = initialLayout;
            this.geometryData = geometryData;
            this.cluster = cluster;
            this.dummyRoomTemplateInstance = dummyRoomTemplateInstance;
            this.configuration = configuration ?? new GraphBasedGeneratorConfiguration<RoomNode<TRoom>>();
            SetupGenerator();
        }

        protected override void DoInjectRandomGenerator(Random random)
        {
            generator.InjectRandomGenerator(random);
        }

        protected override void DoSetCancellationToken(CancellationToken? cancellationToken)
        {
            generator.SetCancellationToken(cancellationToken);
        }

        private protected override IEnumerable<SearchStep<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>>> Search() => generator.Search();

        private void SetupGenerator()
        {
            var levelDescriptionMapped = levelDescription;

            var configurationSpacesGenerator = new ConfigurationSpacesGenerator(
                new PolygonOverlap(),
                DoorHandler.DefaultHandler,
                new OrthogonalLineIntersection(),
                new GridPolygonUtils());

            var fixedConfigurationConstraint =
                GetFixedConfigurationConstraint(levelDescriptionConfig.Constraints, geometryData.RoomTemplateInstances);

            var chainDecomposition = GraphBasedGeneratorGrid2DUtils.GetChainDecomposition(levelDescription,
                fixedConfigurationConstraint, configuration.ChainDecompositionConfiguration);

            var roomToAliasMapping = new TwoWayDictionary<RoomNode<TRoom>, RoomNode<TRoom>>();
            foreach (var vertex in levelDescription.GetGraph().Vertices)
            {
                roomToAliasMapping[vertex] = vertex;
            }

            var alreadyLaidOutRooms = this.initialLayout.Graph.Vertices
                .Where(x => this.initialLayout.GetConfiguration(x, out var _)).ToList();

            var relevantRooms = this.relevantRooms.Concat(alreadyLaidOutRooms)
                .Concat(cluster.Edges.Select(x => x.ToNode)).Distinct().ToList();
            var graph = GraphAlgorithms.GetInducedSubgraph(this.initialLayout.Graph, relevantRooms.ToHashSet(),
                new UndirectedAdjacencyListGraph<RoomNode<TRoom>>());
            var chains = GraphBasedGeneratorUtils.GetChains(
                chainDecomposition,
                graph,
                roomToAliasMapping,
                configuration.Chains
            );

            generatorPlanner =
                new GeneratorPlanner<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, RoomNode<TRoom>>(
                    configuration.SimulatedAnnealingMaxBranching);

            var isGraphDirected = geometryData.RoomTemplateInstances
                .Values
                .SelectMany(x => x)
                .SelectMany(x => x.DoorLines)
                .Any(x => x.Type != DoorType.Undirected);

            var shapesForNodes =
                GraphBasedGeneratorGrid2DUtils.GetShapesForNodes(levelDescriptionMapped, geometryData);

            var averageRoomSize =
                GraphBasedGeneratorGrid2DUtils.GetAverageSize(shapesForNodes);

            configurationSpaces =
                new ConfigurationSpacesGrid2D<ConfigurationGrid2D<TRoom, EnergyData>, RoomNode<TRoom>>(
                    levelDescriptionMapped, null, isGraphDirected, shapesForNodes);

            var roomShapeGeometry =
                new FastGridPolygonGeometry<ConfigurationGrid2D<TRoom, EnergyData>, RoomNode<TRoom>>();

            var constraintsEvaluator = GraphBasedGeneratorGrid2DUtils.GetConstraintsEvaluator(levelDescriptionMapped,
                roomShapeGeometry, configurationSpaces, averageRoomSize,
                Math.Max(levelDescriptionConfig.MinimumRoomDistance, configuration.RoomsCanTouch ? 0 : 1),
                configuration.OptimizeCorridorConstraints);

            var roomShapesHandler =
                new RoomShapesHandlerGrid2D<TRoom>(
                    levelDescriptionMapped,
                    shapesForNodes,
                    configuration.RepeatModeOverride ?? levelDescriptionConfig.RoomTemplateRepeatModeOverride,
                    levelDescriptionConfig.RoomTemplateRepeatModeDefault
                );

            var layoutOperations =
                new LayoutController<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, RoomNode<TRoom>,
                    ConfigurationGrid2D<TRoom, EnergyData>, RoomTemplateInstanceGrid2D>(averageRoomSize,
                    levelDescriptionMapped, constraintsEvaluator, roomShapesHandler,
                    configuration.ThrowIfRepeatModeNotSatisfied, configurationSpaces, roomShapeGeometry,
                    fixedConfigurationConstraint);

            var layoutConverter =
                new IdentityLayoutConverter<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>>();

            layoutEvolver =
                new Common.SimulatedAnnealingEvolver<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>,
                    RoomNode<TRoom>,
                    ConfigurationGrid2D<TRoom, EnergyData>>(layoutOperations,
                    configuration.SimulatedAnnealingConfiguration, true);

            generator =
                new ChainBasedGenerator<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>,
                    Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, RoomNode<TRoom>>(initialLayout,
                    generatorPlanner, chains, layoutEvolver, layoutConverter);

            generator.OnRandomInjected += random =>
            {
                layoutOperations.InjectRandomGenerator(random);
                layoutEvolver.InjectRandomGenerator(random);
                configurationSpaces.InjectRandomGenerator(random);
            };
            generator.OnCancellationTokenInjected += PropagateCancellation;

            layoutEvolver.OnEvent += RaiseOnSimulatedAnnealingEvent;
            layoutEvolver.OnPerturbed += (sender, layout) => NotifyPerturbed();
            layoutEvolver.OnPerturbed += (sender, layout) => RaiseOnPerturbed(layout);
            layoutEvolver.OnValid += (sender, layout) => RaiseOnPartialValid(layout);
            generatorPlanner.OnLayoutGenerated += layout => RaiseOnValid(layout);
        }

        private void PropagateCancellation(CancellationToken token)
        {
            ((ICancellable) generatorPlanner).SetCancellationToken(token);
            ((ICancellable) layoutEvolver).SetCancellationToken(token);
        }

        private FixedConfigurationConstraint<RoomTemplateInstanceGrid2D, Vector2Int, RoomNode<TRoom>>
            GetFixedConfigurationConstraint(List<FixedConfigurationConstraint<RoomNode<TRoom>>> constraints,
                Dictionary<RoomTemplateGrid2D, List<RoomTemplateInstanceGrid2D>> roomTemplateInstancesMapping)
        {
            var fixedPositions = new Dictionary<RoomNode<TRoom>, Vector2Int>();
            var fixedShapes = new Dictionary<RoomNode<TRoom>, RoomTemplateInstanceGrid2D>();

            foreach (var configuration in initialLayout.GetAllConfigurations())
            {
                if (cluster.Nodes.Contains(configuration.Room))
                {
                    initialLayout.RemoveConfiguration(configuration.Room);
                }
                else
                {
                    fixedPositions[configuration.Room] = configuration.Position;
                    fixedShapes[configuration.Room] = configuration.RoomShape;
                }
            }

            if (constraints != null)
            {
                throw new InvalidOperationException();
            }

            foreach (var edge in cluster.Edges)
            {
                if (fixedPositions.ContainsKey(edge.ToNode) == false)
                {
                    fixedShapes[edge.ToNode] = dummyRoomTemplateInstance;
                }
            }

            var constraint = new FixedConfigurationConstraint<RoomTemplateInstanceGrid2D, Vector2Int, RoomNode<TRoom>>(
                levelDescription.GetGraph().VerticesCount, fixedShapes, fixedPositions);

            var graph = levelDescription.GetGraph();
            foreach (var room in graph.Vertices)
            {
                if (levelDescription.GetRoomDescription(room).IsCorridor &&
                    (constraint.IsFixedPosition(room) || constraint.IsFixedShape(room)))
                {
                    var neighbors = graph.GetNeighbors(room);

                    if (neighbors.Any(x => !constraint.IsFixedPosition(x) || !constraint.IsFixedShape(x)))
                    {
                        throw new InvalidOperationException(
                            "When a corridor room has a fixed configuration, all the neighboring rooms must have both fixed positions and shapes.");
                    }
                }
            }

            return constraint;
        }

        protected override bool IsEarlyStoppingEnabled() =>
            configuration.EarlyStopIfIterationsExceeded.HasValue ||
            configuration.EarlyStopIfTimeExceeded.HasValue;

        protected override bool IsIterationsExceeded(int iterations) =>
            configuration.EarlyStopIfIterationsExceeded.HasValue &&
            iterations > configuration.EarlyStopIfIterationsExceeded;

        protected override bool IsTimeExceeded(int iterations, TimeSpan elapsed) =>
            configuration.EarlyStopIfTimeExceeded.HasValue &&
            elapsed >= configuration.EarlyStopIfTimeExceeded;
    }
}

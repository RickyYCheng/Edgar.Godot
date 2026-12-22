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
using Edgar.Generators.Grid2D.Internal;
using Edgar.Algorithms.Algorithms.Common;
using Edgar.Algorithms.Algorithms.Polygons;
using Edgar.Common.Interfaces;

using ConfigurationSpacesGenerator = Edgar.Generators.Grid2D.Internal.ConfigurationSpacesGenerator;

namespace Edgar.Generators.Grid2D
{
    /// <summary>
    /// Implements a graph-based layout generator that works on the 2D (integer) grid.
    /// </summary>
    public class GraphBasedGeneratorGrid2D<TRoom> : GraphBasedGeneratorGrid2DBase<LayoutGrid2D<TRoom>>
    {
        private Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>> initialLayout;
        private Dictionary<RoomNode<TRoom>, List<RoomTemplateInstanceGrid2D>> shapesForNodes;
        private bool prepared;
        private readonly LevelDescriptionMapping<TRoom> levelDescriptionMapped;
        private readonly LevelDescriptionGrid2D<TRoom> levelDescription;
        private readonly GraphBasedGeneratorConfiguration<TRoom> configuration;

        private ChainBasedGenerator<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, LayoutGrid2D<TRoom>,
            RoomNode<TRoom>> generator;
        private GeneratorPlanner<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, RoomNode<TRoom>>
            generatorPlanner;
        private SimulatedAnnealingEvolver<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, RoomNode<TRoom>,
            ConfigurationGrid2D<TRoom, EnergyData>> layoutEvolver;
        private BasicLayoutConverterGrid2D<TRoom, ConfigurationGrid2D<TRoom, EnergyData>> layoutConverter;
        private LayoutController<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, RoomNode<TRoom>,
            ConfigurationGrid2D<TRoom, EnergyData>, RoomTemplateInstanceGrid2D> layoutOperations;
        private ConfigurationSpacesGrid2D<ConfigurationGrid2D<TRoom, EnergyData>, RoomNode<TRoom>>
            configurationSpaces;
        private RoomShapesHandlerGrid2D<TRoom> roomShapesHandler;

        public GraphBasedGeneratorGrid2D(LevelDescriptionGrid2D<TRoom> levelDescription,
            GraphBasedGeneratorConfiguration<TRoom> configuration = null)
        {
            GraphBasedGeneratorGrid2DUtils.ValidateLevel(levelDescription);
            this.levelDescription = levelDescription;
            this.levelDescriptionMapped = new LevelDescriptionMapping<TRoom>(levelDescription);
            this.configuration = configuration ?? new GraphBasedGeneratorConfiguration<TRoom>();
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

        private protected override IEnumerable<SearchStep<LayoutGrid2D<TRoom>>> Search()
        {
            if (!prepared)
            {
                var graph = levelDescriptionMapped.GetGraph();
                var collapsed = levelDescriptionMapped.GetGraphWithoutCorridors();
                var corridors = collapsed.Edges.Where(x => !graph.HasEdge(x.From, x.To));
                foreach (var edge in graph.Edges.Concat(corridors))
                {
                    var compatible = false;
                    foreach (var first in shapesForNodes[edge.From])
                    {
                        foreach (var second in shapesForNodes[edge.To])
                        {
                            var space = configurationSpaces.GetConfigurationSpace(
                                new() { Room = edge.From, RoomShape = first },
                                new() { Room = edge.To, RoomShape = second });
                            compatible = space.Lines.Length != 0;
                            yield return default;
                            if (compatible)
                                break;
                        }
                        if (compatible)
                            break;
                    }
                    if (!compatible)
                        yield break;
                }

                layoutOperations.UpdateLayout(initialLayout);
                if (!layoutOperations.IsLayoutValid(initialLayout))
                    yield break;
                foreach (var node in graph.Vertices)
                {
                    if (!levelDescriptionMapped.GetRoomDescription(node).IsCorridor ||
                        !initialLayout.GetConfiguration(node, out var corridor))
                        continue;
                    var ends = graph.GetNeighbors(node).ToArray();
                    if (ends.Length != 2 ||
                        !initialLayout.GetConfiguration(ends[0], out var first) ||
                        !initialLayout.GetConfiguration(ends[1], out var second) ||
                        !configurationSpaces.CanConnectCorridor(corridor, first, second))
                        yield break;
                }
                prepared = true;
            }

            foreach (var step in generator.Search())
            {
                if (step.HasLayout && HasValid)
                    RaiseOnValid(step.Layout.Snapshot());
                yield return step;
            }
        }

        private void SetupGenerator()
        {
            var roomToAliasMapping = levelDescriptionMapped.GetMapping();

            var configurationSpacesGenerator = new ConfigurationSpacesGenerator(
                new PolygonOverlap(),
                DoorHandler.DefaultHandler,
                new OrthogonalLineIntersection(),
                new GridPolygonUtils());

            var geometryData = LevelGeometryData<RoomNode<TRoom>>.Create(
                levelDescriptionMapped,
                configurationSpacesGenerator.GetRoomTemplateInstances
            );

            var fixedConfigurationConstraint =
                GetFixedConfigurationConstraint(levelDescription.Constraints, geometryData.RoomTemplateInstances);

            var chainDecomposition = GraphBasedGeneratorGrid2DUtils.GetChainDecomposition(levelDescriptionMapped,
                fixedConfigurationConstraint, configuration.ChainDecompositionConfiguration);

            if (levelDescription.GetGraph().VerticesCount == 0)
            {
                throw new InvalidOperationException(
                    "There must be at least a single room in a given level description.");
            }

            var chains = GraphBasedGeneratorUtils.GetChains(
                chainDecomposition,
                levelDescriptionMapped.GetGraph(),
                roomToAliasMapping,
                configuration.Chains
            );

            var graph = levelDescriptionMapped.GetGraph();
            var scheduled = new HashSet<RoomNode<TRoom>>();
            foreach (var chain in chains)
            {
                if (chain.Nodes.Count == 0 || chain.Nodes.Any(room => !scheduled.Add(room)))
                    throw new InvalidOperationException("Chains cannot be empty or contain repeated rooms.");
                foreach (var room in chain.Nodes)
                {
                    if (levelDescriptionMapped.GetRoomDescription(room).IsCorridor &&
                        graph.GetNeighbors(room).Any(end => !scheduled.Contains(end) && !fixedConfigurationConstraint.IsFixedPosition(end)))
                        throw new InvalidOperationException("A corridor cannot precede either of its neighbors.");
                }
            }

            initialLayout = new(graph);
            foreach (var room in graph.Vertices)
            {
                if (!fixedConfigurationConstraint.TryGetFixedPosition(room, out var position))
                {
                    if (!scheduled.Contains(room))
                        throw new InvalidOperationException("The chain list omits an unfixed room.");
                    continue;
                }
                initialLayout.SetConfiguration(room, new ConfigurationGrid2D<TRoom, EnergyData>()
                {
                    Position = position,
                    RoomShape = fixedConfigurationConstraint.GetFixedShape(room),
                    Room = room,
                    EnergyData = new EnergyData(),
                });
            }

            generatorPlanner =
                new GeneratorPlanner<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, RoomNode<TRoom>>(
                    configuration.SimulatedAnnealingMaxBranching);

            var isGraphDirected = geometryData.RoomTemplateInstances
                .Values
                .SelectMany(x => x)
                .SelectMany(x => x.DoorLines)
                .Any(x => x.Type != DoorType.Undirected);

            shapesForNodes =
                GraphBasedGeneratorGrid2DUtils.GetShapesForNodes(levelDescriptionMapped, geometryData);

            var averageRoomSize =
                GraphBasedGeneratorGrid2DUtils.GetAverageSize(shapesForNodes);

            foreach (var room in graph.Vertices)
                if (fixedConfigurationConstraint.TryGetFixedShape(room, out var shape))
                    shapesForNodes[room] = [shape];

            configurationSpaces =
                new ConfigurationSpacesGrid2D<ConfigurationGrid2D<TRoom, EnergyData>, RoomNode<TRoom>>(
                    levelDescriptionMapped, null, isGraphDirected, shapesForNodes);

            var roomShapeGeometry =
                new FastGridPolygonGeometry<ConfigurationGrid2D<TRoom, EnergyData>, RoomNode<TRoom>>();

            var constraintsEvaluator = GraphBasedGeneratorGrid2DUtils.GetConstraintsEvaluator(levelDescriptionMapped,
                roomShapeGeometry, configurationSpaces, averageRoomSize,
                Math.Max(levelDescription.MinimumRoomDistance, configuration.RoomsCanTouch ? 0 : 1),
                configuration.OptimizeCorridorConstraints);

            roomShapesHandler =
                new RoomShapesHandlerGrid2D<TRoom>(
                    levelDescriptionMapped,
                    shapesForNodes,
                    configuration.RepeatModeOverride ?? levelDescription.RoomTemplateRepeatModeOverride,
                    levelDescription.RoomTemplateRepeatModeDefault
                );

            layoutOperations =
                new LayoutController<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, RoomNode<TRoom>,
                    ConfigurationGrid2D<TRoom, EnergyData>, RoomTemplateInstanceGrid2D>(averageRoomSize,
                    levelDescriptionMapped, constraintsEvaluator, roomShapesHandler,
                    configuration.ThrowIfRepeatModeNotSatisfied, configurationSpaces, roomShapeGeometry,
                    fixedConfigurationConstraint);

            layoutConverter =
                new BasicLayoutConverterGrid2D<TRoom,
                    ConfigurationGrid2D<TRoom, EnergyData>>(levelDescription, configurationSpaces);

            layoutEvolver =
                new Common.SimulatedAnnealingEvolver<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>,
                    RoomNode<TRoom>,
                    ConfigurationGrid2D<TRoom, EnergyData>>(layoutOperations,
                    configuration.SimulatedAnnealingConfiguration, true);

            generator =
                new ChainBasedGenerator<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, LayoutGrid2D<TRoom>,
                    RoomNode<TRoom>>(initialLayout, generatorPlanner, chains, layoutEvolver, layoutConverter);

            generator.OnRandomInjected += InjectIntoComponents;
            generator.OnCancellationTokenInjected += PropagateCancellation;

            layoutEvolver.OnEvent += RaiseOnSimulatedAnnealingEvent;
            layoutEvolver.OnPerturbed += (_, layout) =>
            {
                NotifyPerturbed();
                if (HasPerturbed)
                    RaiseOnPerturbed(layoutConverter.Snapshot(layout, false));
            };
            layoutEvolver.OnValid += (_, layout) =>
            {
                if (HasPartialValid)
                    RaiseOnPartialValid(layoutConverter.Snapshot(layout, true));
            };
        }

        private void InjectIntoComponents(Random random)
        {
            ((IRandomInjectable) layoutOperations).InjectRandomGenerator(random);
            ((IRandomInjectable) layoutEvolver).InjectRandomGenerator(random);
            ((IRandomInjectable) layoutConverter).InjectRandomGenerator(random);
            ((IRandomInjectable) configurationSpaces).InjectRandomGenerator(random);
        }

        private void PropagateCancellation(CancellationToken token)
        {
            ((ICancellable) generatorPlanner).SetCancellationToken(token);
            ((ICancellable) layoutEvolver).SetCancellationToken(token);
        }

        private FixedConfigurationConstraint<RoomTemplateInstanceGrid2D, Vector2Int, RoomNode<TRoom>>
            GetFixedConfigurationConstraint(List<FixedConfigurationConstraint<TRoom>> constraints,
                Dictionary<RoomTemplateGrid2D, List<RoomTemplateInstanceGrid2D>> roomTemplateInstancesMapping)
        {
            var fixedPositions = new Dictionary<RoomNode<TRoom>, Vector2Int>();
            var fixedShapes = new Dictionary<RoomNode<TRoom>, RoomTemplateInstanceGrid2D>();
            var mapping = levelDescriptionMapped.GetMapping();

            if (constraints != null)
            {
                foreach (var constraintData in constraints)
                {
                    ArgumentNullException.ThrowIfNull(constraintData);
                    if (!mapping.TryGetValue(constraintData.Room, out var roomNode))
                    {
                        throw new InvalidOperationException(
                            $"FixedConfigurationConstraint contained a room that is not present in the level description. The room was: {constraintData.Room}");
                    }

                    if (fixedShapes.ContainsKey(roomNode))
                        throw new InvalidOperationException("A room cannot have multiple fixed configurations.");
                    var description = (RoomDescriptionGrid2D)levelDescriptionMapped.GetRoomDescription(roomNode);
                    if (constraintData.RoomTemplate != null && description.RoomTemplates.Contains(constraintData.RoomTemplate))
                    {
                        var roomTemplateInstance =
                            roomTemplateInstancesMapping[constraintData.RoomTemplate].Single(x =>
                                x.Transformations.Contains(constraintData.Transformation));

                        fixedShapes[roomNode] = roomTemplateInstance;

                        if (constraintData.Position.HasValue)
                        {
                            var transformedShape =
                                roomTemplateInstance.RoomTemplate.Outline.Transform(constraintData.Transformation);
                            var offset = roomTemplateInstance.RoomShape.BoundingRectangle.A -
                                         transformedShape.BoundingRectangle.A;
                            fixedPositions[roomNode] = constraintData.Position.Value - offset;
                        }
                    }
                    else
                    {
                        throw new InvalidOperationException("A fixed template must belong to the room.");
                    }
                }
            }

            var constraint = new FixedConfigurationConstraint<RoomTemplateInstanceGrid2D, Vector2Int, RoomNode<TRoom>>(
                mapping.Count, fixedShapes, fixedPositions);

            var graph = levelDescriptionMapped.GetGraph();
            foreach (var room in graph.Vertices)
            {
                if (levelDescriptionMapped.GetRoomDescription(room).IsCorridor &&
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

using System;
using System.Collections.Generic;
using System.Linq;
using Edgar.Geometry;
using Edgar.Generators.Common.Configurations;
using Edgar.Generators.Common.ConfigurationSpaces;
using Edgar.Generators.Common.Constraints;
using Edgar.Generators.Common.Constraints.FixedConfigurationConstraint;
using Edgar.Generators.Common.RoomShapeGeometry;
using Edgar.Graphs;

using Edgar.Generators.Common.LayoutOperations;
using Edgar.Generators.Common.Layouts;
using Edgar.Common;
using Edgar.Common.Interfaces;

namespace Edgar.Generators.Common.LayoutControllers
{
    /// <summary>
    /// Layout operations that compute energy based on given constraints.
    /// </summary>
    public class
        LayoutController<TLayout, TNode, TConfiguration, TShapeContainer> :
            IChainBasedLayoutOperations<TLayout, TNode>, IRandomInjectable
        where TLayout : ILayout<TNode, TConfiguration>, ISmartCloneable<TLayout>
        where TNode : IRoomNode
        where TConfiguration : IConfiguration<TShapeContainer, Vector2Int, TNode>,
            ISmartCloneable<TConfiguration>, IEnergyConfiguration<EnergyData>, new()
    {
        private Random random;
        private const double DifferenceFromAverageScale = 0.4;
        private readonly int averageSize;
        private readonly ILevelDescription<TNode> levelDescription;
        private readonly IGraph<TNode> stageOneGraph;
        private readonly IRoomShapesHandler<TLayout, TNode, TShapeContainer> roomShapesHandler;
        private readonly IRoomShapeGeometry<TConfiguration> roomShapeGeometry;
        private readonly FixedConfigurationConstraint<TShapeContainer, Vector2Int, TNode> fixedConfigurationConstraint;

        private readonly ConstraintsEvaluator<TNode, TConfiguration> constraintsEvaluator;
        private readonly bool throwIfRepeatModeNotSatisfied;
        private readonly IConfigurationSpaces<TConfiguration, Vector2Int> simpleConfigurationSpaces;

        public LayoutController(
            int averageSize,
            ILevelDescription<TNode> levelDescription,
            ConstraintsEvaluator<TNode, TConfiguration> constraintsEvaluator,
            IRoomShapesHandler<TLayout, TNode, TShapeContainer> roomShapesHandler,
            bool throwIfRepeatModeNotSatisfied,
            IConfigurationSpaces<TConfiguration, Vector2Int> simpleConfigurationSpaces,
            IRoomShapeGeometry<TConfiguration> roomShapeGeometry,
            FixedConfigurationConstraint<TShapeContainer, Vector2Int, TNode> fixedConfigurationConstraint
        )
        {
            this.constraintsEvaluator = constraintsEvaluator;
            this.throwIfRepeatModeNotSatisfied = throwIfRepeatModeNotSatisfied;
            this.simpleConfigurationSpaces = simpleConfigurationSpaces;
            this.averageSize = averageSize;
            this.levelDescription = levelDescription;
            this.roomShapeGeometry = roomShapeGeometry;
            this.fixedConfigurationConstraint = fixedConfigurationConstraint;
            this.roomShapesHandler = roomShapesHandler;
            stageOneGraph = levelDescription.GetGraphWithoutCorridors();
        }

        public void InjectRandomGenerator(Random random)
        {
            this.random = random;
        }

        /// <summary>
        /// Checks if a given layout is valid by first checking whether the layout itself is valid
        /// and then checking whether all configurations of nodes are valid.
        /// </summary>
        /// <param name="layout"></param>
        /// <returns></returns>
        public bool IsLayoutValid(TLayout layout)
        {
            if (layout.GetAllConfigurations().Any(x => !x.EnergyData.IsValid))
                return false;

            return true;
        }

        /// <summary>
        /// TODO: should it check if all nodes are laid out?
        /// Checks if a given layout is valid by first checking whether the layout itself is valid
        /// and then checking whether all configurations of nodes are valid.
        /// </summary>
        /// <param name="layout"></param>
        /// <param name="chain"></param>
        /// <returns></returns>
        public bool IsLayoutValid(TLayout layout, IList<TNode> chain)
        {
            return IsLayoutValid(layout);
        }

        /// <summary>
        /// Gets an energy of a given layout by summing energies of individual nodes.
        /// </summary>
        /// <param name="layout"></param>
        /// <returns></returns>
        public double GetEnergy(TLayout layout)
        {
            return layout.GetAllConfigurations().Sum(x => x.EnergyData.Energy);
        }

        /// <summary>
        /// Updates a given layout by computing energies of all nodes.
        /// </summary>
        /// <remarks>
        /// Energies are computed from constraints.
        /// </remarks>
        /// <param name="layout"></param>
        public void UpdateLayout(TLayout layout)
        {
            foreach (var node in layout.Graph.Vertices)
            {
                if (!layout.GetConfiguration(node, out var configuration))
                    continue;

                var newEnergyData = constraintsEvaluator.ComputeNodeEnergy(layout, node, configuration);
                configuration.EnergyData = newEnergyData;
                layout.SetConfiguration(node, configuration);
            }
        }

        /// <summary>
        /// Tries all shapes and positions from the maximum intersection to find a configuration
        /// with the lowest energy.
        /// </summary>
        /// <param name="layout"></param>
        /// <param name="node"></param>
        public void AddNodeGreedily(TLayout layout, TNode node, out int iterationsCount) =>
            iterationsCount = PlaceRoom(layout, node).Sum();

        private List<TConfiguration> Neighbors(TLayout layout, IGraph<TNode> graph, TNode node)
        {
            var placed = new List<TConfiguration>();
            foreach (var neighbor in graph.GetNeighbors(node))
                if (layout.GetConfiguration(neighbor, out var configuration))
                    placed.Add(configuration);
            return placed;
        }

        private IEnumerable<int> PlaceRoom(TLayout layout, TNode node)
        {
            if (layout.GetConfiguration(node, out _))
                yield break;

            var neighbors = Neighbors(layout, stageOneGraph, node);
            var fixedTemplate = fixedConfigurationConstraint.TryGetFixedShape(node, out var fixedShape);
            var shapes = fixedTemplate
                ? new List<TShapeContainer> { fixedShape }
                : roomShapesHandler.GetPossibleShapesForNode(layout, node, !throwIfRepeatModeNotSatisfied);
            if (shapes.Count == 0)
                throw new InvalidOperationException($"Cannot satisfy the template repeat mode for room {node}.");
            shapes.Shuffle(random);

            if (neighbors.Count == 0)
            {
                var initial = fixedTemplate ? fixedShape : roomShapesHandler.ChooseInitialShape(node, shapes, random);
                fixedConfigurationConstraint.TryGetFixedPosition(node, out var initialPosition);
                layout.SetConfiguration(node, CreateConfiguration(initial, initialPosition, node));
                yield return 1;
                yield break;
            }

            var bestEnergy = double.PositiveInfinity;
            var best = CreateConfiguration(shapes[0], default, node);
            foreach (var shape in shapes)
            {
                IEnumerable<Vector2Int> positions;
                if (fixedConfigurationConstraint.TryGetFixedPosition(node, out var position))
                {
                    positions = [position];
                }
                else
                {
                    var intersection = simpleConfigurationSpaces.GetMaximumIntersection(
                        CreateConfiguration(shape, default, node), neighbors, out var satisfied);
                    yield return 0;
                    if (satisfied == 0)
                        continue;
                    positions = intersection.ShuffleAndSamplePositions(20, random);
                }
                var trials = 0;
                foreach (var point in positions)
                {
                    var candidate = CreateConfiguration(shape, point, node);
                    var energy = constraintsEvaluator.ComputeNodeEnergy(layout, node, candidate).Energy;
                    ++trials;
                    if (energy < bestEnergy)
                    {
                        bestEnergy = energy;
                        best = candidate;
                    }
                    if (bestEnergy == 0)
                        break;
                    if (trials == 8)
                    {
                        yield return trials;
                        trials = 0;
                    }
                }
                yield return trials;
                if (bestEnergy == 0)
                    break;
            }
            layout.SetConfiguration(node, best);
        }

        protected void UpdateLayout(TLayout layout, TNode perturbedNode, TConfiguration configuration)
        {
            layout.GetConfiguration(perturbedNode, out var oldConfiguration);
            foreach (var vertex in layout.Graph.Vertices)
            {
                if (vertex.Equals(perturbedNode))
                    continue;

                if (!layout.GetConfiguration(vertex, out var nodeConfiguration))
                    continue;

                var vertexEnergyData = constraintsEvaluator.UpdateNodeEnergy(layout, perturbedNode, oldConfiguration,
                    configuration, vertex, nodeConfiguration);

                nodeConfiguration.EnergyData = vertexEnergyData;
                layout.SetConfiguration(vertex, nodeConfiguration);
            }

            // Recompute the moved room directly. Deltas from its neighbors are not
            // necessarily symmetric for directed doors and custom constraints.
            configuration.EnergyData = constraintsEvaluator.ComputeNodeEnergy(layout, perturbedNode, configuration);
            layout.SetConfiguration(perturbedNode, configuration);
        }

        /// <summary>
        /// Creates a configuration with a given shape container and position.
        /// </summary>
        /// <param name="shapeContainer"></param>
        /// <param name="position"></param>
        /// <returns></returns>
        protected TConfiguration CreateConfiguration(TShapeContainer shapeContainer, Vector2Int position, TNode node)
        {
            var configuration = new TConfiguration()
            {
                RoomShape = shapeContainer,
                Position = position,
                Room = node,
            };

            return configuration;
        }

        /// <summary>
        /// Tries to add corridors.
        /// </summary>
        /// <param name="layout"></param>
        /// <param name="chain"></param>
        /// <returns></returns>
        public bool TryCompleteChain(TLayout layout, IList<TNode> chain) =>
            PlaceCorridors(layout, chain).All(placed => placed);

        IEnumerable<bool> IChainBasedLayoutOperations<TLayout, TNode>.PlaceCorridors(TLayout layout,
            IList<TNode> chain) => PlaceCorridors(layout, chain);

        private IEnumerable<bool> PlaceCorridors(TLayout layout, IList<TNode> chain)
        {
            var corridors = chain.Where(x => levelDescription.GetRoomDescription(x).IsCorridor).ToList();
            if (corridors.Count == 0)
                yield break;

            // Keep the candidate untouched if a later corridor fails or the run is cancelled.
            var clone = layout.SmartClone();
            foreach (var corridor in corridors)
            {
                foreach (var placed in PlaceCorridor(clone, corridor))
                {
                    yield return placed;
                    if (!placed)
                        yield break;
                }
            }

            foreach (var corridor in corridors)
            {
                clone.GetConfiguration(corridor, out var configuration);
                layout.SetConfiguration(corridor, configuration);
            }
            UpdateLayout(layout);
        }

        public void AddChain(TLayout layout, IList<TNode> chain, bool updateLayout, out int iterationsCount) =>
            iterationsCount = PlaceRooms(layout, chain, updateLayout).Sum();

        IEnumerable<int> IChainBasedLayoutOperations<TLayout, TNode>.PlaceRooms(TLayout layout,
            IList<TNode> chain, bool updateLayout) => PlaceRooms(layout, chain, updateLayout);

        private IEnumerable<int> PlaceRooms(TLayout layout, IList<TNode> chain, bool updateLayout)
        {
            foreach (var room in chain)
            {
                if (levelDescription.GetRoomDescription(room).IsCorridor)
                    continue;
                foreach (var trials in PlaceRoom(layout, room))
                    yield return trials;
            }
            if (updateLayout)
                UpdateLayout(layout);
        }

        public bool AddCorridorGreedily(TLayout layout, TNode node) =>
            PlaceCorridor(layout, node).All(placed => placed);

        private IEnumerable<bool> PlaceCorridor(TLayout layout, TNode node)
        {
            var ends = Neighbors(layout, layout.Graph, node);
            if (ends.Count != 2)
            {
                yield return false;
                yield break;
            }

            if (layout.GetConfiguration(node, out var existing))
            {
                yield return simpleConfigurationSpaces.CanConnectCorridor(existing, ends[0], ends[1]);
                yield break;
            }
            var shapes = fixedConfigurationConstraint.TryGetFixedShape(node, out var fixedShape)
                ? new List<TShapeContainer> { fixedShape }
                : roomShapesHandler.GetPossibleShapesForNode(layout, node, false);
            shapes.Shuffle(random);
            foreach (var shape in shapes)
            {
                var intersection = simpleConfigurationSpaces.GetMaximumIntersection(
                    CreateConfiguration(shape, default, node), ends, out var satisfied);
                yield return true;
                if (satisfied != 2)
                    continue;
                foreach (var position in intersection.ShuffleAndSamplePositions(20, random))
                {
                    var candidate = CreateConfiguration(shape, position, node);
                    if (simpleConfigurationSpaces.CanConnectCorridor(candidate, ends[0], ends[1]) &&
                        constraintsEvaluator.ComputeNodeEnergy(layout, node, candidate).IsValid)
                    {
                        layout.SetConfiguration(node, candidate);
                        yield break;
                    }
                    yield return true;
                }
            }
            yield return false;
        }

        /// <summary>
        /// Perturbs non corridor rooms until a valid layout is found.
        /// Then tries to use a greedy algorithm to lay out corridor rooms.
        /// </summary>
        /// <param name="layout"></param>
        /// <param name="chain"></param>
        /// <param name="updateLayout"></param>
        public void PerturbLayout(TLayout layout, IList<TNode> chain, bool updateLayout)
        {
            var nonCorridors = chain.Where(x => !levelDescription.GetRoomDescription(x).IsCorridor).ToList();

            if (random.NextDouble() < 0.4)
            {
                PerturbShape(layout, nonCorridors, updateLayout);
            }
            else
            {
                PerturbPosition(layout, nonCorridors, updateLayout);
            }
        }

        public void PerturbPosition(TLayout layout, TNode node, bool updateLayout)
        {
            var configurations = new List<TConfiguration>();

            foreach (var neighbor in stageOneGraph.GetNeighbors(node))
            {
                if (layout.GetConfiguration(neighbor, out var configuration))
                {
                    configurations.Add(configuration);
                }
            }

            if (!layout.GetConfiguration(node, out var mainConfiguration))
                throw new InvalidOperationException();

            var configurationSpace = simpleConfigurationSpaces.GetMaximumIntersection(mainConfiguration, configurations,
                out var configurationsSatisfied);

            // If zero configurations were satisfied, that means that the current shape was not compatible
            // with any of its neighbours so we perturb shape instead.
            if (configurationsSatisfied == 0)
            {
                PerturbShape(layout, node, updateLayout);
                return;
            }

            var newPosition = configurationSpace.GetRandomPosition(random);

            var newConfiguration = mainConfiguration.SmartClone();
            newConfiguration.Position = newPosition;

            if (updateLayout)
            {
                UpdateLayout(layout, node, newConfiguration);
                return;
            }

            layout.SetConfiguration(node, newConfiguration);
        }

        public void PerturbShape(TLayout layout, IList<TNode> chain, bool updateLayout)
        {

            var canBePerturbed = GetRoomsForPerturbShape(layout, chain);

            if (canBePerturbed.Count == 0)
                return;

            PerturbShape(layout, canBePerturbed.GetRandom(random), updateLayout);
        }

        private List<TNode> GetRoomsForPerturbShape(TLayout layout, IList<TNode> chain)
        {
            var canBePerturbed = chain
                .Where(x => !levelDescription.GetRoomDescription(x).IsCorridor)
                .Where(x => roomShapesHandler.CanPerturbShape(x))
                .Where(x => fixedConfigurationConstraint.IsFixedShape(x) == false)
                .ToList();

            return canBePerturbed;
        }

        public void PerturbShape(TLayout layout, TNode node, bool updateLayout)
        {
            layout.GetConfiguration(node, out var configuration);

            // Return the current layout if a given node cannot be shape-perturbed
            if (fixedConfigurationConstraint.IsFixedShape(node) || !roomShapesHandler.CanPerturbShape(node))
            {
                return;
            }

            var possibleShapes = roomShapesHandler.GetPossibleShapesForNode(layout, node, false);

            if (possibleShapes.Count == 0)
            {
                return;
            }

            var shape = possibleShapes.GetRandom(random);
            var newConfiguration = configuration.SmartClone();
            newConfiguration.RoomShape = shape;

            if (updateLayout)
            {
                UpdateLayout(layout, node, newConfiguration);
                return;
            }

            layout.SetConfiguration(node, newConfiguration);
        }

        public virtual void PerturbPosition(TLayout layout, IList<TNode> chain, bool updateLayout)
        {
            var canBePerturbed = GetRoomsForPerturbPosition(layout, chain);

            if (canBePerturbed.Count == 0)
                return;

            PerturbPosition(layout, canBePerturbed.GetRandom(random), updateLayout);
        }

        private List<TNode> GetRoomsForPerturbPosition(TLayout layout, IList<TNode> chain)
        {
            var canBePerturbed = chain
                .Where(x => !levelDescription.GetRoomDescription(x).IsCorridor)
                .Where(x => fixedConfigurationConstraint.IsFixedPosition(x) == false)
                .ToList();

            return canBePerturbed;
        }

        public virtual bool AreDifferentEnough(TLayout layout1, TLayout layout2)
        {
            return AreDifferentEnough(layout1, layout2, layout1.Graph.Vertices.ToList());
        }

        /// <inheritdoc />
        /// <summary>
        /// Checks if two layouts are different enough by comparing positions of corresponding nodes.
        /// </summary>
        public virtual bool AreDifferentEnough(TLayout layout1, TLayout layout2, IList<TNode> chain)
        {
            var diff = 0d;

            foreach (var node in chain)
            {
                if (layout1.GetConfiguration(node, out var c1) && layout2.GetConfiguration(node, out var c2))
                {
                    var distance = roomShapeGeometry.GetCenterDistance(c1, c2);
                    diff += Math.Pow(5.0 * distance / averageSize, 2) *
                        (ReferenceEquals(c1.RoomShape, c2.RoomShape) ? 1 : 4);
                }
            }

            return DifferenceFromAverageScale * diff >= chain.Count;
        }
    }
}

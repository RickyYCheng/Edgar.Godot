using System;
using System.Linq;
using Edgar.Generators.Common.Configurations;
using Edgar.Generators.Common.ConfigurationSpaces;
using Edgar.Generators.Common.RoomShapeGeometry;
using Edgar.Graphs;
using Edgar.Generators.Common.Constraints;
using Edgar.Generators.Common.Layouts;

namespace Edgar.Generators.Common.Constraints.CorridorConstraint
{
    public class CorridorConstraint<TNode, TConfiguration> : INodeConstraint<ILayout<TNode, TConfiguration>
        , TNode, TConfiguration, EnergyData>
        where TConfiguration : IEnergyConfiguration<EnergyData>
    {
        private readonly ILevelDescription<TNode> mapDescription;
        private readonly IConfigurationSpaces<TConfiguration> configurationSpaces;
        private readonly UndirectedImmutableGraph<TNode> graphWithoutCorridors;
        private readonly UndirectedImmutableGraph<TNode> graph;
        private readonly IRoomShapeGeometry<TConfiguration> roomShapeGeometry;

        public CorridorConstraint(ILevelDescription<TNode> mapDescription,
            IConfigurationSpaces<TConfiguration> configurationSpaces,
            IRoomShapeGeometry<TConfiguration> roomShapeGeometry)
        {
            this.mapDescription = mapDescription;
            this.configurationSpaces = configurationSpaces;
            this.roomShapeGeometry = roomShapeGeometry;
            graphWithoutCorridors = mapDescription.GetGraphWithoutCorridors() as UndirectedImmutableGraph<TNode>;
            graph = mapDescription.GetGraph() as UndirectedImmutableGraph<TNode>;
        }

        /// <inheritdoc />
        public bool ComputeEnergyData(ILayout<TNode, TConfiguration> layout, TNode node, TConfiguration configuration,
            ref EnergyData energyData)
        {
            if (mapDescription.GetRoomDescription(node).IsCorridor)
                return true;

            long distance = 0;
            var neighbors = graphWithoutCorridors.GetNeighbors(node);

            foreach (var vertex in neighbors)
            {
                if (vertex.Equals(node))
                    continue;

                if (!layout.GetConfiguration(vertex, out var c))
                    continue;

                if (!AreNeighboursWithoutCorridors(vertex, node))
                    continue;

                if (!configurationSpaces.HaveValidPosition(configuration, c))
                {
                    distance += ComputeDistance(configuration, c);
                }
            }

            var constraintData = new CorridorConstraintData {CorridorDistance = distance};
            energyData.CorridorConstraintData = constraintData;

            return distance == 0;
        }

        /// <inheritdoc />
        public bool UpdateEnergyData(ILayout<TNode, TConfiguration> layout, TNode perturbedNode,
            TConfiguration oldConfiguration,
            TConfiguration newConfiguration, TNode node, TConfiguration configuration, ref EnergyData energyData)
        {
            if (mapDescription.GetRoomDescription(node).IsCorridor)
                return true;

            var distanceTotal = configuration.EnergyData.CorridorConstraintData.CorridorDistance;
            if (AreNeighboursWithoutCorridors(perturbedNode, node))
            {

                var distanceOld = !configurationSpaces.HaveValidPosition(configuration, oldConfiguration)
                    ? ComputeDistance(configuration, oldConfiguration)
                    : 0;
                var distanceNew = !configurationSpaces.HaveValidPosition(configuration, newConfiguration)
                    ? ComputeDistance(configuration, newConfiguration)
                    : 0;

                distanceTotal = configuration.EnergyData.CorridorConstraintData.CorridorDistance +
                                (distanceNew - distanceOld);
            }

            var constraintData = new CorridorConstraintData {CorridorDistance = distanceTotal};
            energyData.CorridorConstraintData = constraintData;

            return distanceTotal == 0;
        }

        private long ComputeDistance(TConfiguration configuration1, TConfiguration configuration2) =>
            System.Math.Max(1L, roomShapeGeometry.GetCenterDistance(configuration1, configuration2));

        private bool AreNeighboursWithoutCorridors(TNode node1, TNode node2)
        {
            return graphWithoutCorridors.HasEdge(node1, node2) && !graph.HasEdge(node1, node2);
        }
    }
}

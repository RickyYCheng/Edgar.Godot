using System;
using System.Linq;
using Edgar.Generators.Common.Configurations;
using Edgar.Generators.Common.ConfigurationSpaces;
using Edgar.Generators.Common.RoomShapeGeometry;
using Edgar.Graphs;
using Edgar.Generators.Common.Constraints;
using Edgar.Generators.Common.Layouts;

namespace Edgar.Generators.Common.Constraints.BasicConstraint
{
    public class BasicConstraint<TNode, TConfiguration> : INodeConstraint<ILayout<TNode, TConfiguration>,
        TNode, TConfiguration, EnergyData>
        where TConfiguration : IEnergyConfiguration<EnergyData>
    {
        private readonly IRoomShapeGeometry<TConfiguration> roomShapeGeometry;
        private readonly IConfigurationSpaces<TConfiguration> configurationSpaces;
        private readonly ILevelDescription<TNode> mapDescription;
        private readonly bool optimizeCorridors;

        public BasicConstraint(IRoomShapeGeometry<TConfiguration> roomShapeGeometry,
            IConfigurationSpaces<TConfiguration> configurationSpaces, ILevelDescription<TNode> mapDescription,
            bool optimizeCorridors)
        {
            this.configurationSpaces = configurationSpaces;
            this.mapDescription = mapDescription;
            this.optimizeCorridors = optimizeCorridors;
            this.roomShapeGeometry = roomShapeGeometry;
        }

        public bool ComputeEnergyData(ILayout<TNode, TConfiguration> layout, TNode node, TConfiguration configuration,
            ref EnergyData energyData)
        {
            var isCorridor = optimizeCorridors && mapDescription.GetRoomDescription(node).IsCorridor;

            var graph = layout.Graph as UndirectedImmutableGraph<TNode>;

            if (graph == null)
            {
                throw new InvalidOperationException($"Layout.Graph must implement {nameof(UndirectedImmutableGraph<TNode>)}!");
            }

            long overlap = 0;
            long distance = 0;
            var neighbors = graph.GetNeighbors(node);

            foreach (var vertex in graph.Vertices)
            {
                if (vertex.Equals(node))
                    continue;

                if (!layout.GetConfiguration(vertex, out var c))
                    continue;

                var area = ComputeOverlap(configuration, c);

                if (area != 0)
                {
                    overlap += area;
                }
                else if (!isCorridor && neighbors.Contains(vertex))
                {
                    if (!configurationSpaces.HaveValidPosition(configuration, c))
                    {

                        distance += ComputeDistance(configuration, c);
                    }
                }
            }

            var constraintData = new BasicConstraintData {Overlap = overlap, MoveDistance = distance};
            energyData.BasicConstraintData = constraintData;

            return overlap == 0 && distance == 0;
        }

        public bool UpdateEnergyData(ILayout<TNode, TConfiguration> layout, TNode perturbedNode,
            TConfiguration oldConfiguration,
            TConfiguration newConfiguration, TNode node, TConfiguration configuration, ref EnergyData energyData)
        {
            var isCorridor = optimizeCorridors && (mapDescription.GetRoomDescription(node).IsCorridor ||
                                                   mapDescription.GetRoomDescription(perturbedNode).IsCorridor);

            var overlapOld = ComputeOverlap(configuration, oldConfiguration);
            var overlapNew = ComputeOverlap(configuration, newConfiguration);
            var overlapTotal = configuration.EnergyData.BasicConstraintData.Overlap + (overlapNew - overlapOld);

            var distanceTotal = configuration.EnergyData.BasicConstraintData.MoveDistance;
            if (!isCorridor && AreNeighbours(layout, perturbedNode, node))
            {

                var distanceOld =
                    overlapOld == 0 && !configurationSpaces.HaveValidPosition(configuration, oldConfiguration)
                        ? ComputeDistance(configuration, oldConfiguration)
                        : 0;
                var distanceNew =
                    overlapNew == 0 && !configurationSpaces.HaveValidPosition(configuration, newConfiguration)
                        ? ComputeDistance(configuration, newConfiguration)
                        : 0;

                distanceTotal = configuration.EnergyData.BasicConstraintData.MoveDistance + (distanceNew - distanceOld);
            }

            var constraintData = energyData.BasicConstraintData;
            constraintData.MoveDistance = distanceTotal;
            constraintData.Overlap = overlapTotal;
            energyData.BasicConstraintData = constraintData;

            return overlapTotal == 0 && distanceTotal == 0;
        }

        private long ComputeOverlap(TConfiguration configuration1, TConfiguration configuration2)
        {
            return roomShapeGeometry.GetOverlapArea(configuration1, configuration2);
        }

        private long ComputeDistance(TConfiguration configuration1, TConfiguration configuration2) =>
            System.Math.Max(1L, roomShapeGeometry.GetCenterDistance(configuration1, configuration2));

        private bool AreNeighbours(ILayout<TNode, TConfiguration> layout, TNode node1, TNode node2)
        {
            return layout.Graph.HasEdge(node1, node2);
        }
    }
}

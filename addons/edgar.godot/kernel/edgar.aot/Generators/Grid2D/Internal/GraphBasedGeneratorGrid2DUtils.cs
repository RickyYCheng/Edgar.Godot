using System;
using System.Collections.Generic;
using System.Linq;
using Edgar.Geometry;
using Edgar.Generators.Common;
using Edgar.Generators.Common.ChainDecomposition;
using Edgar.Generators.Common.Configurations;
using Edgar.Generators.Common.ConfigurationSpaces;
using Edgar.Generators.Common.Constraints;
using Edgar.Generators.Common.Constraints.BasicConstraint;
using Edgar.Generators.Common.Constraints.CorridorConstraint;
using Edgar.Generators.Common.Constraints.FixedConfigurationConstraint;
using Edgar.Generators.Common.Constraints.MinimumDistanceConstraint;
using Edgar.Generators.Common.RoomShapeGeometry;
using Edgar.Generators.Common.Layouts;

namespace Edgar.Generators.Grid2D.Internal
{
    public static class GraphBasedGeneratorGrid2DUtils
    {
        internal static void ValidateLevel<TRoom>(LevelDescriptionGrid2D<TRoom> level)
        {
            ArgumentNullException.ThrowIfNull(level);
            if (level.MinimumRoomDistance < 0)
                throw new ArgumentOutOfRangeException(nameof(level.MinimumRoomDistance));
            if (level.RoomTemplateRepeatModeDefault is { } mode && !Enum.IsDefined(mode) ||
                level.RoomTemplateRepeatModeOverride is { } policy && !Enum.IsDefined(policy))
                throw new ArgumentException("Invalid room template repeat mode.", nameof(level));
        }

        public static IChainDecomposition<RoomNode<TRoom>> GetChainDecomposition<TRoom>(
            ILevelDescription<RoomNode<TRoom>> levelDescription,
            FixedConfigurationConstraint<RoomTemplateInstanceGrid2D, Vector2Int, RoomNode<TRoom>> fixedConfigurationConstraint,
            ChainDecompositionConfiguration chainDecompositionConfiguration)
        {
            var fixedPositionRooms = levelDescription
                .GetGraph()
                .Vertices
                .Where(fixedConfigurationConstraint.IsFixedPosition)
                .ToList();
            var fixedRooms = fixedPositionRooms
                .Where(fixedConfigurationConstraint.IsFixedShape)
                .ToList();

            // Prepare chain decomposition algorithm
            chainDecompositionConfiguration = chainDecompositionConfiguration ?? new ChainDecompositionConfiguration();
            var chainDecomposition =
                new BreadthFirstChainDecomposition<RoomNode<TRoom>>(chainDecompositionConfiguration,
                    fixedRooms: fixedPositionRooms);
            var twoStageChainDecomposition = new Common.ChainDecomposition.TwoStageChainDecomposition<RoomNode<TRoom>>(
                levelDescription,
                chainDecomposition
            );
            var fixedRoomsChainDecomposition =
                new FixedRoomsChainDecompositionPreprocessing<RoomNode<TRoom>>(fixedRooms, twoStageChainDecomposition);

            return fixedRoomsChainDecomposition;
        }

        public static Dictionary<TRoom, List<RoomTemplateInstanceGrid2D>> GetShapesForNodes<TRoom>(
            ILevelDescription<TRoom> level, LevelGeometryData<TRoom> geometry)
        {
            return level.GetGraph().Vertices.ToDictionary(
                node => node,
                node => geometry.RoomDescriptions[node].RoomTemplates
                    .SelectMany(template => geometry.RoomTemplateInstances[template]).ToList());
        }

        public static int GetAverageSize<TRoom>(Dictionary<TRoom, List<RoomTemplateInstanceGrid2D>> shapes)
        {
            return (int)shapes.Values.SelectMany(variants => variants).Distinct()
                .Select(x => x.RoomShape.BoundingRectangle)
                .Average(x => (x.Width + x.Height) / 2);
        }

        public static ConstraintsEvaluator<RoomNode<TRoom>, ConfigurationGrid2D<TRoom, EnergyData>>
            GetConstraintsEvaluator<TRoom>(
                ILevelDescription<RoomNode<TRoom>> levelDescription,
                IRoomShapeGeometry<ConfigurationGrid2D<TRoom, EnergyData>> roomShapeGeometry,
                IConfigurationSpaces<ConfigurationGrid2D<TRoom, EnergyData>> configurationSpaces,
                int averageRoomSize,
                int minimumRoomDistance,
                bool optimizeCorridorConstraints
            )
        {
            var energyUpdater =
                new BasicEnergyUpdater<RoomNode<TRoom>, ConfigurationGrid2D<TRoom, EnergyData>>(10 * averageRoomSize);

            // Create generator constraints
            var stageOneConstraints =
                new List<INodeConstraint<ILayout<RoomNode<TRoom>, ConfigurationGrid2D<TRoom, EnergyData>>,
                    RoomNode<TRoom>, ConfigurationGrid2D<TRoom, EnergyData>,
                    EnergyData>>
                {
                    new BasicConstraint<RoomNode<TRoom>, ConfigurationGrid2D<TRoom, EnergyData>>(
                        roomShapeGeometry,
                        configurationSpaces,
                        levelDescription,
                        optimizeCorridorConstraints
                    ),
                    new CorridorConstraint<RoomNode<TRoom>, ConfigurationGrid2D<TRoom, EnergyData>>(
                        levelDescription,
                        configurationSpaces,
                        roomShapeGeometry
                    ),
                };

            if (minimumRoomDistance > 0)
            {
                stageOneConstraints.Add(
                    new MinimumDistanceConstraint<RoomNode<TRoom>, ConfigurationGrid2D<TRoom, EnergyData>>(
                        levelDescription,
                        roomShapeGeometry,
                        minimumRoomDistance
                    ));
            }

            var constraintsEvaluator =
                new ConstraintsEvaluator<RoomNode<TRoom>, ConfigurationGrid2D<TRoom, EnergyData>>(
                    stageOneConstraints, energyUpdater.AsDelegate());

            return constraintsEvaluator;
        }
    }
}

using System.Linq;
using Edgar.Generators.Common.ChainDecomposition;
using Edgar.Generators.Common.LayoutGenerators;

using Edgar.Common.Interfaces;

namespace Edgar.Generators.Common
{
    public class GraphBasedGeneratorConfiguration<TNode> : DungeonGeneratorConfiguration<TNode>,
        ISmartCloneable<GraphBasedGeneratorConfiguration<TNode>>
    {
        public bool OptimizeCorridorConstraints { get; set; }

        public new GraphBasedGeneratorConfiguration<TNode> SmartClone()
        {
            return new GraphBasedGeneratorConfiguration<TNode>()
            {
                RoomsCanTouch = RoomsCanTouch,
                EarlyStopIfIterationsExceeded = EarlyStopIfIterationsExceeded,
                EarlyStopIfTimeExceeded = EarlyStopIfTimeExceeded,
                RepeatModeOverride = RepeatModeOverride,
                ThrowIfRepeatModeNotSatisfied = ThrowIfRepeatModeNotSatisfied,
                ChainDecompositionConfiguration = ChainDecompositionConfiguration.SmartClone(),
                Chains = Chains?.Select(x => new Chain<TNode>(x.Nodes.ToList(), x.Number, x.IsFromFace)).ToList(),
                SimulatedAnnealingConfiguration = SimulatedAnnealingConfiguration.SmartClone(),
                SimulatedAnnealingMaxBranching = SimulatedAnnealingMaxBranching,

                OptimizeCorridorConstraints = OptimizeCorridorConstraints,
            };
        }
    }
}
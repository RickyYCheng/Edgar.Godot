using System.Collections.Generic;
using Edgar.Generators.Common.Configurations;
using Edgar.Generators.Common.Constraints;
using Edgar.Generators.Common.Layouts;
using Edgar.Common.Interfaces;

namespace Edgar.Generators.Common.Constraints
{
    /// <summary>
    /// Computes energy of a layout based on given constraints.
    /// </summary>
    public class ConstraintsEvaluator<TNode, TConfiguration>
        where TConfiguration : IEnergyConfiguration<EnergyData>, ISmartCloneable<TConfiguration>, new()
    {
        private readonly List<INodeConstraint<ILayout<TNode, TConfiguration>, TNode, TConfiguration, EnergyData>>
            constraints;

        private readonly EnergyUpdater<TNode, TConfiguration, EnergyData> energyUpdater;

        public ConstraintsEvaluator(
            List<INodeConstraint<ILayout<TNode, TConfiguration>, TNode, TConfiguration, EnergyData>> constraints,
            EnergyUpdater<TNode, TConfiguration, EnergyData> energyUpdater)
        {
            this.constraints = constraints;
            this.energyUpdater = energyUpdater;
        }

        /// <summary>
        /// Run all constraints to compute energy data for a given node and its configuration.
        /// </summary>
        /// <param name="layout"></param>
        /// <param name="configuration"></param>
        /// <returns></returns>
        public EnergyData ComputeNodeEnergy(ILayout<TNode, TConfiguration> layout, TNode node,
            TConfiguration configuration)
        {
            var energyData = new EnergyData();
            var valid = true;

            foreach (var constraint in constraints)
            {
                if (!constraint.ComputeEnergyData(layout, node, configuration, ref energyData))
                {
                    valid = false;
                }
            }

            energyData.IsValid = valid;

            energyUpdater(layout, configuration, ref energyData);

            return energyData;
        }

        /// <summary>
        /// Computes updated energy data of a given node by computing all constraints.
        /// </summary>
        /// <param name="layout"></param>
        /// <param name="perturbedNode"></param>
        /// <param name="oldConfiguration"></param>
        /// <param name="newConfiguration"></param>
        /// <param name="node"></param>
        /// <param name="configuration"></param>
        /// <returns></returns>
        public EnergyData UpdateNodeEnergy(ILayout<TNode, TConfiguration> layout, TNode perturbedNode,
            TConfiguration oldConfiguration, TConfiguration newConfiguration, TNode node, TConfiguration configuration)
        {
            var energyData = new EnergyData();
            var valid = true;

            foreach (var constraint in constraints)
            {
                if (!constraint.UpdateEnergyData(layout, perturbedNode, oldConfiguration, newConfiguration, node,
                        configuration, ref energyData))
                {
                    valid = false;
                }
            }

            energyData.IsValid = valid;

            energyUpdater(layout, configuration, ref energyData);

            return energyData;
        }
    }
}

using System;
using Edgar.Generators.Common.Configurations;
using Edgar.Generators.Common.Layouts;

namespace Edgar.Generators.Common.Constraints
{
    public sealed class BasicEnergyUpdater<TNode, TConfiguration>
    {
        private readonly double energySigma;

        public BasicEnergyUpdater(double energySigma)
        {
            this.energySigma = energySigma;
        }

        public void Update(ILayout<TNode, TConfiguration> layout, TConfiguration configuration,
            ref EnergyData energyData)
        {
            energyData.Energy = 0;
            energyData.Energy += ComputeEnergy(energyData.BasicConstraintData.Overlap,
                energyData.BasicConstraintData.MoveDistance);
            energyData.Energy += ComputeEnergy(0, energyData.CorridorConstraintData.CorridorDistance);
            energyData.Energy += energyData.MinimumDistanceConstraintData.WrongDistanceCount;
        }

        public EnergyUpdater<TNode, TConfiguration, EnergyData> AsDelegate() => Update;

        private double ComputeEnergy(long overlap, long distance) =>
            Math.Exp(overlap / (energySigma * 625) + distance / (energySigma * 50)) - 1;
    }
}

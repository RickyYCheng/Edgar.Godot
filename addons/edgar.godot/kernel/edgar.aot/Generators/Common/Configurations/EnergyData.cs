using Edgar.Generators.Common.Constraints.BasicConstraint;
using Edgar.Generators.Common.Constraints.CorridorConstraint;
using Edgar.Generators.Common.Constraints.MinimumDistanceConstraint;

using Edgar.Common.Interfaces;

namespace Edgar.Generators.Common.Configurations
{
    public struct EnergyData : IEnergyData, ISmartCloneable<EnergyData>
    {
        /// <inheritdoc />
        public double Energy { get; set; }

        /// <inheritdoc />
        public bool IsValid { get; set; }

        public BasicConstraintData BasicConstraintData { get; set; }

        public CorridorConstraintData CorridorConstraintData { get; set; }

        public MinimumDistanceConstraintData MinimumDistanceConstraintData { get; set; }

        public EnergyData(double energy, bool isValid, BasicConstraintData basicConstraintData,
            CorridorConstraintData corridorConstraintData, MinimumDistanceConstraintData minimumDistanceConstraintData)
        {
            Energy = energy;
            IsValid = isValid;
            BasicConstraintData = basicConstraintData;
            CorridorConstraintData = corridorConstraintData;
            MinimumDistanceConstraintData = minimumDistanceConstraintData;
        }

        public EnergyData SmartClone()
        {
            return new EnergyData(
                Energy,
                IsValid,
                BasicConstraintData,
                CorridorConstraintData,
                MinimumDistanceConstraintData
            );
        }
    }
}

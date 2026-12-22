using Edgar.Generators.Common.Layouts;

namespace Edgar.Generators.Common.Constraints
{
    public delegate void EnergyUpdater<TNode, TConfiguration, TEnergyData>(
        ILayout<TNode, TConfiguration> layout, TConfiguration configuration, ref TEnergyData energyData);
}

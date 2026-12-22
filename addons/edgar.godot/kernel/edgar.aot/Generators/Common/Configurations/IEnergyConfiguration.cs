namespace Edgar.Generators.Common.Configurations
{
    public interface IEnergyConfiguration<TEnergyData>
    {
        TEnergyData EnergyData { get; set; }
    }
}
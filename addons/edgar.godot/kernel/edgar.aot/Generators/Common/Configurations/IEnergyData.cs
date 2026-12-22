namespace Edgar.Generators.Common.Configurations
{
    /// <summary>
    /// Represents an energy data.
    /// </summary>
    public interface IEnergyData
    {
        /// <summary>
        /// Energy of the node.
        /// </summary>
        double Energy { get; set; }

        /// <summary>
        /// Whether the energy data is valid.
        /// </summary>
        bool IsValid { get; set; }
    }
}

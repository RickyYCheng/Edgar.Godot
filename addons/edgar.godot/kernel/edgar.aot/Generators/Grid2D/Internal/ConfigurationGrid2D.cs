using Edgar.Geometry;
using Edgar.Generators.Common;
using Edgar.Generators.Common.Configurations;
using Edgar.Common.Interfaces;

namespace Edgar.Generators.Grid2D.Internal
{
    public class ConfigurationGrid2D<TNode, TEnergyData> :
        IConfiguration<RoomTemplateInstanceGrid2D, Vector2Int, RoomNode<TNode>>, IEnergyConfiguration<TEnergyData>,
        ISmartCloneable<ConfigurationGrid2D<TNode, TEnergyData>>
        where TEnergyData : IEnergyData, ISmartCloneable<TEnergyData>
    {
        public Vector2Int Position { get; set; }

        public TEnergyData EnergyData { get; set; }

        public RoomNode<TNode> Room { get; set; }

        public RoomTemplateInstanceGrid2D RoomShape { get; set; }

        public ConfigurationGrid2D()
        {
            /* empty */
        }

        public ConfigurationGrid2D(RoomTemplateInstanceGrid2D shape, Vector2Int position, TEnergyData energyData,
            RoomNode<TNode> node)
        {
            RoomShape = shape;
            Position = position;
            EnergyData = energyData;
            Room = node;
        }

        public ConfigurationGrid2D<TNode, TEnergyData> SmartClone()
        {
            return new ConfigurationGrid2D<TNode, TEnergyData>(
                RoomShape,
                Position,
                EnergyData.SmartClone(),
                Room
            );
        }
    }
}
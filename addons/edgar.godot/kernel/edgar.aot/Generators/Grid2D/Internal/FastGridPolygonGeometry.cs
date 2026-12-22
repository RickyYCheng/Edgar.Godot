using Edgar.Geometry;
using Edgar.Generators.Common.Configurations;
using Edgar.Generators.Common.RoomShapeGeometry;
using Edgar.Algorithms.Algorithms.Polygons;

namespace Edgar.Generators.Grid2D.Internal
{
    public class FastGridPolygonGeometry<TConfiguration, TNode> : IRoomShapeGeometry<TConfiguration>
        where TConfiguration : IShapeConfiguration<RoomTemplateInstanceGrid2D>, IPositionConfiguration<Vector2Int>
    {
        private readonly FastPolygonOverlap polygonOverlap = new FastPolygonOverlap();

        public long GetOverlapArea(TConfiguration configuration1, TConfiguration configuration2)
        {
            return polygonOverlap.OverlapArea(
                configuration1.RoomShape.RoomShapeAlias, configuration1.Position,
                configuration2.RoomShape.RoomShapeAlias, configuration2.Position
            );
        }

        public bool DoHaveMinimumDistance(TConfiguration configuration1, TConfiguration configuration2,
            int minimumDistance)
        {
            return polygonOverlap.DoHaveMinimumDistance(
                configuration1.RoomShape.RoomShapeAlias, configuration1.Position,
                configuration2.RoomShape.RoomShapeAlias, configuration2.Position,
                minimumDistance
            );
        }

        public long GetCenterDistance(TConfiguration configuration1, TConfiguration configuration2)
        {
            var a = configuration1.RoomShape.RoomShape.BoundingRectangle.Center + configuration1.Position;
            var b = configuration2.RoomShape.RoomShape.BoundingRectangle.Center + configuration2.Position;
            return System.Math.Abs((long)a.X - b.X) + System.Math.Abs((long)a.Y - b.Y);
        }
    }
}

using Edgar.Geometry;

namespace Edgar.Generators.Grid2D
{
    public class FixedConfigurationConstraint<TRoom>
    {
        // TODO: how to make it nullable?
        public TRoom Room { get; set; }

        public Vector2Int? Position { get; set; }

        public RoomTemplateGrid2D RoomTemplate { get; set; }

        public TransformationGrid2D Transformation { get; set; }
    }
}
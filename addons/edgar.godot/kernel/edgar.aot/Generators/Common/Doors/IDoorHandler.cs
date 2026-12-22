using System.Collections.Generic;
using Edgar.Geometry;

namespace Edgar.Generators.Common.Doors
{
    public interface IDoorHandler<TDoor>
    {
        /// <summary>
        /// Gets door positions for a given polygon based on a given door mode.
        /// </summary>
        List<TDoor> GetDoorPositions(PolygonGrid2D polygon, IDoorMode<TDoor, PolygonGrid2D> doorMode);
    }
}

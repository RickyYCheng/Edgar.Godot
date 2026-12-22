using System.Collections.Generic;
using Edgar.Geometry;
using Edgar.Generators.Common.Doors;

namespace Edgar.Generators.Common.Doors.SimpleMode
{
    public class SimpleModeHandler : IDoorHandler<DoorLine>
    {
        public List<DoorLine> GetDoorPositions(PolygonGrid2D polygon, IDoorMode<DoorLine, PolygonGrid2D> doorMode)
        {
            if (!(doorMode is SimpleDoorMode simpleDoorMode))
                throw new System.InvalidOperationException("Invalid door mode supplied");

            return simpleDoorMode.GetDoors(polygon);
        }
    }
}

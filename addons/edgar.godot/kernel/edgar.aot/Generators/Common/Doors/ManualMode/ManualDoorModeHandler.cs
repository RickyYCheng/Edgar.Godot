using System;
using System.Collections.Generic;
using System.Linq;
using Edgar.Geometry;
using Edgar.Generators.Common.Doors;
using Edgar.Algorithms.DataStructures.Common;

namespace Edgar.Generators.Common.Doors.ManualMode
{
    public class ManualDoorModeHandler : IDoorHandler<DoorLine>
    {
        public List<DoorLine> GetDoorPositions(PolygonGrid2D polygon, IDoorMode<DoorLine, PolygonGrid2D> doorMode)
        {
            if (!(doorMode is ManualDoorMode manualDoorMode))
                throw new InvalidOperationException("Invalid door mode supplied");

            return manualDoorMode.GetDoors(polygon);
        }
    }
}

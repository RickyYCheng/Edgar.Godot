using System;
using System.Collections.Generic;
using System.Linq;
using Edgar.Geometry;
using Edgar.Generators.Common.Doors;
using Edgar.Algorithms.DataStructures.Common;

namespace Edgar.Generators.Common.Doors.ManualMode
{
    public class ManualDoorMode : IDoorMode<DoorLine, PolygonGrid2D>
    {
        public List<OrthogonalLineGrid2D> DoorPositions { get; }

        public ManualDoorMode(List<OrthogonalLineGrid2D> doorPositions)
        {
            if (doorPositions.Distinct().Count() != doorPositions.Count)
                throw new ArgumentException("All door positions must be unique");

            DoorPositions = doorPositions;
        }

        public List<DoorLine> GetDoors(PolygonGrid2D roomShape)
        {
            var lines = new List<DoorLine>();
            foreach (var position in DoorPositions)
            {
                lines.AddRange(GetDoorLine(roomShape, position));
            }
            return lines;
        }

        private IEnumerable<DoorLine> GetDoorLine(PolygonGrid2D polygon, OrthogonalLineGrid2D doorPosition)
        {
            var found = false;

            foreach (var side in polygon.GetLines())
            {
                if (side.Contains(doorPosition.From) == -1 || side.Contains(doorPosition.To) == -1)
                    continue;

                var isGoodDirection = doorPosition.From + doorPosition.Length * side.GetDirectionVector() ==
                                      doorPosition.To;
                var from = isGoodDirection ? doorPosition.From : doorPosition.To;

                found = true;
                yield return new DoorLine(new OrthogonalLineGrid2D(from, from, side.GetDirection()),
                    doorPosition.Length);
            }

            if (found == false)
            {
                throw new ArgumentException(
                    $"The door line {doorPosition.ToStringShort()} is not on the outline of the polygon {polygon}. Make sure that all the door lines of a manual door mode are on the outline of the polygon.");
            }
        }

        private ManualDoorMode()
        {
        }
    }
}

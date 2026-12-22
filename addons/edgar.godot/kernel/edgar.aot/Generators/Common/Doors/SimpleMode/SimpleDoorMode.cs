using System;
using System.Collections.Generic;
using Edgar.Geometry;
using Edgar.Generators.Common.Doors;

namespace Edgar.Generators.Common.Doors.SimpleMode
{
    public class SimpleDoorMode : IDoorMode<DoorLine, PolygonGrid2D>
    {
        public int DoorLength { get; }
        public int CornerDistance { get; }

        public SimpleDoorMode(int doorLength, int cornerDistance)
        {
            if (cornerDistance < 0)
                throw new ArgumentException("Minimum overlap must not be less than 0.", nameof(cornerDistance));

            DoorLength = doorLength;
            CornerDistance = cornerDistance;
        }

        public List<DoorLine> GetDoors(PolygonGrid2D roomShape)
        {
            var lines = new List<DoorLine>();
            foreach (var line in roomShape.GetLines())
            {
                if (line.Length < 2 * CornerDistance + DoorLength)
                    continue;

                lines.Add(new DoorLine(
                    line.Shrink(CornerDistance, CornerDistance + DoorLength),
                    DoorLength));
            }
            return lines;
        }

        private SimpleDoorMode()
        {
        }
    }
}

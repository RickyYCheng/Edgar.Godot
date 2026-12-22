using System.Collections.Generic;
using System.Linq;

namespace Edgar.Generators.Grid2D
{
    /// <summary>
    /// Represents a final layout produced by the generator.
    /// </summary>
    public class LayoutGrid2D<TRoom>
    {
        internal LayoutGrid2D<TRoom> Snapshot() => new(Rooms.ConvertAll(room =>
            new LayoutRoomGrid2D<TRoom>(room.Room, room.Outline, room.Position, room.IsCorridor,
                room.RoomTemplate, room.RoomDescription, room.Transformation)
            {
                Doors = room.Doors?.ToList(),
            }));

        /// <summary>
        /// List of rooms in the level.
        /// </summary>
        public List<LayoutRoomGrid2D<TRoom>> Rooms { get; }

        /// <param name="rooms">See the <see cref="Rooms"/> property.</param>
        public LayoutGrid2D(List<LayoutRoomGrid2D<TRoom>> rooms)
        {
            Rooms = rooms;
        }
    }
}

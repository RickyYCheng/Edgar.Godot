using System.Collections.Generic;

namespace Edgar.Generators.Common.Doors
{
    public interface IDoorMode<TDoor, in TRoomShape>
    {
        List<TDoor> GetDoors(TRoomShape roomShape);
    }
}

using System;
using System.Collections.Generic;
using Edgar.Geometry;
using Edgar.Generators.Common.Doors.ManualMode;
using Edgar.Generators.Common.Doors.SimpleMode;

namespace Edgar.Generators.Common.Doors
{
    /// <summary>
    /// Door handler to be used in a context where multiple door modes are used.
    /// </summary>
    public class DoorHandler : IDoorHandler<DoorLine>
    {
        private readonly Dictionary<Type, IDoorHandler<DoorLine>> handlers = new Dictionary<Type, IDoorHandler<DoorLine>>();

        private static DoorHandler _defaultHandler;

        private static readonly object LockObject = new object();

        public static DoorHandler DefaultHandler
        {
            get
            {
                lock (LockObject)
                {
                    if (_defaultHandler != null)
                        return _defaultHandler;

                    _defaultHandler = new DoorHandler();
                    _defaultHandler.RegisterHandler(typeof(SimpleDoorMode), new SimpleModeHandler());
                    _defaultHandler.RegisterHandler(typeof(ManualDoorMode), new ManualDoorModeHandler());

                    return _defaultHandler;
                }
            }
        }

        public List<DoorLine> GetDoorPositions(PolygonGrid2D polygon, IDoorMode<DoorLine, PolygonGrid2D> doorMode)
        {
            if (handlers.TryGetValue(doorMode.GetType(), out var handler))
            {
                return handler.GetDoorPositions(polygon, doorMode);
            }

            throw new InvalidOperationException("Handler not found");
        }

        public void RegisterHandler(Type doorModeType, IDoorHandler<DoorLine> handler)
        {
            handlers.Add(doorModeType, handler);
        }
    }
}

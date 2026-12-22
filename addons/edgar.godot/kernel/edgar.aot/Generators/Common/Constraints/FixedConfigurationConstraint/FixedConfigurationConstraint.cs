using System;
using System.Collections.Generic;

namespace Edgar.Generators.Common.Constraints.FixedConfigurationConstraint
{
    public sealed class
        FixedConfigurationConstraint<TRoomShape, TPosition, TRoom>
        where TRoom : IRoomNode
    {
        private readonly bool hasFixedShapes = false;
        private readonly bool hasFixedPositions = false;

        private readonly ValueWrapper<TRoomShape>?[] fixedShapes;
        private readonly ValueWrapper<TPosition>?[] fixedPositions;

        public FixedConfigurationConstraint(int totalRooms, Dictionary<TRoom, TRoomShape> fixedShapes,
            Dictionary<TRoom, TPosition> fixedPositions)
        {
            if (fixedShapes != null && fixedShapes.Count != 0)
            {
                hasFixedShapes = true;
                this.fixedShapes = new ValueWrapper<TRoomShape>?[totalRooms];

                foreach (var pair in fixedShapes)
                {
                    this.fixedShapes[pair.Key.Id] = new ValueWrapper<TRoomShape>()
                    {
                        Value = pair.Value,
                    };
                }
            }

            if (fixedPositions != null && fixedPositions.Count != 0)
            {
                hasFixedPositions = true;
                this.fixedPositions = new ValueWrapper<TPosition>?[totalRooms];

                foreach (var pair in fixedPositions)
                {
                    this.fixedPositions[pair.Key.Id] = new ValueWrapper<TPosition>()
                    {
                        Value = pair.Value,
                    };
                }
            }
        }

        public bool IsFixedShape(TRoom room)
        {
            return TryGetFixedShape(room, out _);
        }

        public TRoomShape GetFixedShape(TRoom room)
        {
            if (!TryGetFixedShape(room, out var shape))
            {
                throw new InvalidOperationException("The shape of the room is not fixed!");
            }

            return shape;
        }

        public bool TryGetFixedShape(TRoom room, out TRoomShape shape)
        {
            shape = default(TRoomShape);

            if (!hasFixedShapes)
            {
                return false;
            }

            var fixedShape = fixedShapes[room.Id];

            if (fixedShape.HasValue)
            {
                shape = fixedShape.Value.Value;
                return true;
            }

            return false;
        }

        public bool IsFixedPosition(TRoom room)
        {
            return TryGetFixedPosition(room, out _);
        }

        public TPosition GetFixedPosition(TRoom room)
        {
            if (!TryGetFixedPosition(room, out var position))
            {
                throw new InvalidOperationException("The position of the room is not fixed!");
            }

            return position;
        }

        public bool TryGetFixedPosition(TRoom room, out TPosition position)
        {
            position = default(TPosition);

            if (!hasFixedPositions)
            {
                return false;
            }

            var fixedPosition = fixedPositions[room.Id];

            if (fixedPosition.HasValue)
            {
                position = fixedPosition.Value.Value;
                return true;
            }

            return false;
        }

        private struct ValueWrapper<TValue>
        {
            public TValue Value;
        }
    }
}

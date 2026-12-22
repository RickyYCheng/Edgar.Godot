using System;
using System.Collections.Generic;
using System.Linq;
using Edgar.Geometry;
using Edgar.Generators.Grid2D;
using Edgar.Algorithms.DataStructures.Common;

namespace Edgar.Generators.Common.Doors
{
    public static class DoorUtils
    {
        /// <summary>
        /// Merges all door lines that are directly next to each other and have the same length.
        /// </summary>
        /// <param name="doorLines"></param>
        /// <returns></returns>
        public static List<DoorLine> MergeDoorLines(IEnumerable<DoorLine> doorLines) =>
            MergeDoorLines(doorLines.Select(d => new DoorLineGrid2D(d.Line, d.Length, null, DoorType.Undirected)))
                .ConvertAll(d => new DoorLine(d.Line, d.Length));

        public static List<DoorLineGrid2D> MergeDoorLines(IEnumerable<DoorLineGrid2D> doorLines)
        {
            var result = new List<DoorLineGrid2D>();
            foreach (var original in doorLines)
            {
                var door = original;
                var direction = door.Line.GetDirection();
                if (direction == OrthogonalLineGrid2D.Direction.Undefined)
                    throw new ArgumentException("Door lines must have a direction.");
                var step = door.Line.GetDirectionVector();
                // Grouping by direction would reorder disjoint ranges and change seeded sampling.
                for (var i = result.Count - 1; i >= 0; --i)
                {
                    var other = result[i];
                    if (other.Length != door.Length || other.Type != door.Type ||
                        !Equals(other.DoorSocket, door.DoorSocket) || other.Line.GetDirection() != direction)
                        continue;
                    OrthogonalLineGrid2D joined;
                    if (other.Line.To + step == door.Line.From)
                        joined = new(other.Line.From, door.Line.To);
                    else if (door.Line.To + step == other.Line.From)
                        joined = new(door.Line.From, other.Line.To);
                    else
                        continue;
                    result.RemoveAt(i);
                    door = new(joined, door.Length, door.DoorSocket, door.Type);
                }
                result.Add(door);
            }
            return result;
        }

        /// <summary>
        /// Transform door line according to a given transformation.
        /// </summary>
        /// <param name="doorLine"></param>
        /// <param name="transformation"></param>
        /// <returns></returns>
        public static DoorLine TransformDoorLine(DoorLine doorLine, TransformationGrid2D transformation)
        {
            var doorPosition = doorLine.Line;

            if (doorPosition.GetDirection() == OrthogonalLineGrid2D.Direction.Undefined)
                throw new InvalidOperationException("Cannot fix door direction when original direction is undefined");

            switch (transformation)
            {
                case TransformationGrid2D.Identity:
                    return doorLine;

                case TransformationGrid2D.Rotate90:
                    return new DoorLine(doorPosition.Rotate(90), doorLine.Length);

                case TransformationGrid2D.Rotate180:
                    return new DoorLine(doorPosition.Rotate(180), doorLine.Length);

                case TransformationGrid2D.Rotate270:
                    return new DoorLine(doorPosition.Rotate(270), doorLine.Length);
            }

            // Other transformations need to switch door directions
            var firstStartPoint = doorPosition.From.Transform(transformation);
            var lastStartPoint = doorPosition.To.Transform(transformation);
            var length = doorLine.Length;
            var transformedDirection = TransformDirection(doorPosition.GetDirection(), transformation);
            var transformedLine = new OrthogonalLineGrid2D(firstStartPoint, lastStartPoint, transformedDirection);

            var lastEndPoint = lastStartPoint + length * transformedLine.GetDirectionVector();

            var newDirection = OrthogonalLineGrid2D.GetOppositeDirection(transformedDirection);
            var newDoorPosition = new OrthogonalLineGrid2D(lastEndPoint,
                lastEndPoint + transformedLine.Length * transformedLine.SwitchOrientation().GetDirectionVector(),
                newDirection);

            if (newDoorPosition.Length != doorPosition.Length)
            {
                throw new InvalidOperationException();
            }

            return new DoorLine(newDoorPosition, doorLine.Length);
        }

        public static DoorLineGrid2D TransformDoorLine(DoorLineGrid2D doorLine, TransformationGrid2D transformation)
        {
            var doorPosition = doorLine.Line;

            if (doorPosition.GetDirection() == OrthogonalLineGrid2D.Direction.Undefined)
                throw new InvalidOperationException("Cannot fix door direction when original direction is undefined");

            switch (transformation)
            {
                case TransformationGrid2D.Identity:
                    return doorLine;

                case TransformationGrid2D.Rotate90:
                    return new DoorLineGrid2D(doorPosition.Rotate(90), doorLine.Length, doorLine.DoorSocket,
                        doorLine.Type);

                case TransformationGrid2D.Rotate180:
                    return new DoorLineGrid2D(doorPosition.Rotate(180), doorLine.Length, doorLine.DoorSocket,
                        doorLine.Type);

                case TransformationGrid2D.Rotate270:
                    return new DoorLineGrid2D(doorPosition.Rotate(270), doorLine.Length, doorLine.DoorSocket,
                        doorLine.Type);
            }

            // Other transformations need to switch door directions
            var firstStartPoint = doorPosition.From.Transform(transformation);
            var lastStartPoint = doorPosition.To.Transform(transformation);
            var length = doorLine.Length;
            var transformedDirection = TransformDirection(doorPosition.GetDirection(), transformation);
            var transformedLine = new OrthogonalLineGrid2D(firstStartPoint, lastStartPoint, transformedDirection);

            var lastEndPoint = lastStartPoint + length * transformedLine.GetDirectionVector();

            var newDirection = OrthogonalLineGrid2D.GetOppositeDirection(transformedDirection);
            var newDoorPosition = new OrthogonalLineGrid2D(lastEndPoint,
                lastEndPoint + transformedLine.Length * transformedLine.SwitchOrientation().GetDirectionVector(),
                newDirection);

            if (newDoorPosition.Length != doorPosition.Length)
            {
                throw new InvalidOperationException();
            }

            return new DoorLineGrid2D(newDoorPosition, doorLine.Length, doorLine.DoorSocket, doorLine.Type);
        }

        private static OrthogonalLineGrid2D.Direction TransformDirection(
            OrthogonalLineGrid2D.Direction originalDirection, TransformationGrid2D transformation)
        {
            if (originalDirection == OrthogonalLineGrid2D.Direction.Undefined)
                throw new InvalidOperationException("Cannot transform direction when original direction is undefined");

            switch (transformation)
            {
                case TransformationGrid2D.MirrorX:
                    if (IsHorizontal(originalDirection))
                    {
                        return originalDirection;
                    }

                    return OrthogonalLineGrid2D.GetOppositeDirection(originalDirection);

                case TransformationGrid2D.MirrorY:
                    if (IsHorizontal(originalDirection))
                    {
                        return OrthogonalLineGrid2D.GetOppositeDirection(originalDirection);
                    }

                    return originalDirection;

                case TransformationGrid2D.Diagonal13:
                    switch (originalDirection)
                    {
                        case OrthogonalLineGrid2D.Direction.Top:
                            return OrthogonalLineGrid2D.Direction.Right;

                        case OrthogonalLineGrid2D.Direction.Right:
                            return OrthogonalLineGrid2D.Direction.Top;

                        case OrthogonalLineGrid2D.Direction.Bottom:
                            return OrthogonalLineGrid2D.Direction.Left;

                        case OrthogonalLineGrid2D.Direction.Left:
                            return OrthogonalLineGrid2D.Direction.Bottom;

                        default:
                            throw new ArgumentException();
                    }

                case TransformationGrid2D.Diagonal24:
                    switch (originalDirection)
                    {
                        case OrthogonalLineGrid2D.Direction.Top:
                            return OrthogonalLineGrid2D.Direction.Left;

                        case OrthogonalLineGrid2D.Direction.Right:
                            return OrthogonalLineGrid2D.Direction.Bottom;

                        case OrthogonalLineGrid2D.Direction.Bottom:
                            return OrthogonalLineGrid2D.Direction.Right;

                        case OrthogonalLineGrid2D.Direction.Left:
                            return OrthogonalLineGrid2D.Direction.Top;

                        default:
                            throw new ArgumentException();
                    }
            }

            throw new ArgumentException();
        }

        private static bool IsHorizontal(OrthogonalLineGrid2D.Direction direction)
        {
            if (direction == OrthogonalLineGrid2D.Direction.Left || direction == OrthogonalLineGrid2D.Direction.Right)
            {
                return true;
            }

            return false;
        }
    }
}

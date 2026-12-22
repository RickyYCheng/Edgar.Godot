using System;
using System.Collections.Generic;
using System.Linq;
using Edgar.Geometry;
using Edgar.Algorithms.DataStructures.Common;

namespace Edgar.Algorithms.Algorithms.Polygons
{
    /// <summary>
    /// Base class for implementing the <see cref="IPolygonOverlap{TShape}"/> interface.
    /// </summary>
    /// <typeparam name="TShape"></typeparam>
    public abstract class PolygonOverlapBase<TShape> : IPolygonOverlap<TShape>
    {
        /// <inheritdoc />
        public bool DoOverlap(TShape polygon1, Vector2Int position1, TShape polygon2, Vector2Int position2)
        {
            // Polygons cannot overlap if their bounding rectangles do not overlap
            if (!DoOverlap(GetBoundingRectangle(polygon1) + position1, GetBoundingRectangle(polygon2) + position2))
                return false;

            var decomposition1 = GetDecomposition(polygon1).Select(x => x + position1).ToList();
            var decomposition2 = GetDecomposition(polygon2).Select(x => x + position2).ToList();

            foreach (var r1 in decomposition1)
            {
                foreach (var r2 in decomposition2)
                {
                    if (DoOverlap(r1, r2))
                    {
                        return true;
                    }
                }
            }

            return false;
        }

        /// <summary>
        /// Checks if two rectangles overlap.
        /// </summary>
        /// <param name="rectangle1"></param>
        /// <param name="rectangle2"></param>
        /// <returns></returns>
        public bool DoOverlap(RectangleGrid2D rectangle1, RectangleGrid2D rectangle2)
        {
            return rectangle1.A.X < rectangle2.B.X && rectangle1.B.X > rectangle2.A.X &&
                   rectangle1.A.Y < rectangle2.B.Y && rectangle1.B.Y > rectangle2.A.Y;
        }

        public bool DoOverlap(RectangleGrid2D rectangle1, Vector2Int position1, RectangleGrid2D rectangle2,
            Vector2Int position2)
        {
            return (rectangle1.A.X + position1.X) < (rectangle2.B.X + position2.X) &&
                   (rectangle1.B.X + position1.X) > (rectangle2.A.X + position2.X) &&
                   (rectangle1.A.Y + position1.Y) < (rectangle2.B.Y + position2.Y) &&
                   (rectangle1.B.Y + position1.Y) > (rectangle2.A.Y + position2.Y);
        }

        /// <inheritdoc />
        public long OverlapArea(TShape polygon1, Vector2Int position1, TShape polygon2, Vector2Int position2)
        {
            // Polygons cannot overlap if their bounding rectangles do not overlap
            if (!DoOverlap(GetBoundingRectangle(polygon1) + position1, GetBoundingRectangle(polygon2) + position2))
                return 0;

            // Profiling: there should be no lambda/linq expression here as this function is called very often
            var decomposition1 = GetDecomposition(polygon1);
            var decomposition2 = GetDecomposition(polygon2);
            long area = 0;

            foreach (var r1 in decomposition1)
            {
                var rectangle1 = r1 + position1;

                foreach (var r2 in decomposition2)
                {
                    var rectangle2 = r2 + position2;

                    var overlapX = System.Math.Max(0,
                        System.Math.Min(rectangle1.B.X, rectangle2.B.X) -
                        System.Math.Max(rectangle1.A.X, rectangle2.A.X));
                    var overlapY = System.Math.Max(0,
                        System.Math.Min(rectangle1.B.Y, rectangle2.B.Y) -
                        System.Math.Max(rectangle1.A.Y, rectangle2.A.Y));
                    area += (long)overlapX * overlapY;
                }
            }

            return area;
        }

        /// <inheritdoc />
        public bool DoTouch(TShape polygon1, Vector2Int position1, TShape polygon2, Vector2Int position2,
            int minimumLength = 0)
        {
            if (minimumLength < 0)
                throw new ArgumentException("The minimum length must by at least 0.", nameof(minimumLength));

            var bounding1 = GetBoundingRectangle(polygon1) + position1;
            var bounding2 = GetBoundingRectangle(polygon2) + position2;

            if (!DoOverlap(bounding1, bounding2) && !DoTouch(bounding1, bounding2, minimumLength))
            {
                return false;
            }

            var decomposition1 = GetDecomposition(polygon1).Select(x => x + position1);
            var decomposition2 = GetDecomposition(polygon2).Select(x => x + position2);

            foreach (var r1 in decomposition1)
            {
                foreach (var r2 in decomposition2)
                {
                    if (DoTouch(r1, r2, minimumLength))
                    {
                        return true;
                    }
                }
            }

            return false;
        }

        protected bool DoTouch(RectangleGrid2D rectangle1, RectangleGrid2D rectangle2, int minimumLength)
        {
            var overlapX = System.Math.Max(-1,
                System.Math.Min(rectangle1.B.X, rectangle2.B.X) - System.Math.Max(rectangle1.A.X, rectangle2.A.X));
            var overlapY = System.Math.Max(-1,
                System.Math.Min(rectangle1.B.Y, rectangle2.B.Y) - System.Math.Max(rectangle1.A.Y, rectangle2.A.Y));

            if ((overlapX == 0 && overlapY >= minimumLength) || (overlapY == 0 && overlapX >= minimumLength))
            {
                return true;
            }

            return false;
        }

        public bool DoHaveMinimumDistance(TShape polygon1, Vector2Int position1, TShape polygon2, Vector2Int position2,
            int minimumDistance)
        {
            if (minimumDistance < 0)
                throw new ArgumentException("The minimum distance must by at least 0.", nameof(minimumDistance));

            var bounding1 = GetBoundingRectangle(polygon1) + position1;
            var bounding2 = GetBoundingRectangle(polygon2) + position2;

            if (DoHaveMinimumDistance(bounding1, bounding2, minimumDistance))
            {
                return true;
            }

            var decomposition1 = GetDecomposition(polygon1).Select(x => x + position1);
            var decomposition2 = GetDecomposition(polygon2).Select(x => x + position2);

            foreach (var r1 in decomposition1)
            {
                foreach (var r2 in decomposition2)
                {
                    if (!DoHaveMinimumDistance(r1, r2, minimumDistance))
                    {
                        return false;
                    }
                }
            }

            return true;
        }

        protected bool DoHaveMinimumDistance(RectangleGrid2D rectangle1, RectangleGrid2D rectangle2,
            int minimumDistance)
        {
            var distanceX = System.Math.Max(rectangle2.A.X - rectangle1.B.X, rectangle1.A.X - rectangle2.B.X);
            var distanceY = System.Math.Max(rectangle2.A.Y - rectangle1.B.Y, rectangle1.A.Y - rectangle2.B.Y);

            return distanceX >= minimumDistance || distanceY >= minimumDistance;
        }

        /// <inheritdoc />
        public int GetDistance(TShape polygon1, Vector2Int position1, TShape polygon2, Vector2Int position2)
        {
            throw new NotImplementedException();
        }

        /// <inheritdoc />
        public IList<Tuple<Vector2Int, bool>> OverlapAlongLine(TShape movingPolygon, TShape fixedPolygon,
            OrthogonalLineGrid2D line)
        {
            // Clip the integer translations that overlap each rectangle pair. Endpoints
            // that merely touch are free, including the last point of a reversed sweep.
            var spans = new List<(int Start, int End)>();
            var horizontal = line.From.Y == line.To.Y;
            var reverse = horizontal ? line.From.X > line.To.X : line.From.Y > line.To.Y;
            var origin = horizontal ? line.From.X : line.From.Y;
            var fixedParts = GetDecomposition(fixedPolygon);
            foreach (var a in GetDecomposition(movingPolygon))
            foreach (var b in fixedParts)
            {
                long left = (long)b.A.X - a.B.X + 1, right = (long)b.B.X - a.A.X - 1;
                long bottom = (long)b.A.Y - a.B.Y + 1, top = (long)b.B.Y - a.A.Y - 1;
                if (horizontal ? line.From.Y < bottom || line.From.Y > top : line.From.X < left || line.From.X > right)
                    continue;

                long first = (horizontal ? left : bottom) - origin;
                long last = (horizontal ? right : top) - origin;
                if (reverse)
                    (first, last) = (-last, -first);
                if (last >= 0 && first <= line.Length)
                    spans.Add(((int)System.Math.Max(0, first), (int)System.Math.Min(line.Length, last)));
            }

            var events = new List<Tuple<Vector2Int, bool>>();
            spans.Sort();
            for (var i = 0; i < spans.Count; ++i)
            {
                var (start, end) = spans[i];
                while (i + 1 < spans.Count && spans[i + 1].Start <= (long)end + 1)
                    end = System.Math.Max(end, spans[++i].End);

                events.Add(Tuple.Create(line.GetNthPoint(start), true));
                if (end < line.Length)
                    events.Add(Tuple.Create(line.GetNthPoint(end + 1), false));
            }

            return events;
        }

        /// <summary>
        /// Gets a decomposition of a given polygon.
        /// </summary>
        /// <param name="polygon"></param>
        /// <returns></returns>
        protected abstract List<RectangleGrid2D> GetDecomposition(TShape polygon);

        /// <summary>
        /// Gets the bounding rectangle for a given polygon.
        /// </summary>
        /// <param name="polygon"></param>
        /// <returns></returns>
        protected abstract RectangleGrid2D GetBoundingRectangle(TShape polygon);
    }
}

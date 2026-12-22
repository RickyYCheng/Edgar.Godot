using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Linq;
using Edgar.Algorithms.Algorithms.Common;
using Edgar.Algorithms.Algorithms.Polygons;
using Edgar.Algorithms.DataStructures.Common;

namespace Edgar.Geometry
{
    /// <summary>
    /// A class representing an immutable polygon where each of its vertices has integer coordinates.
    /// </summary>
    /// <remarks>
    /// Edges alternate between axes. The clockwise outline can meet one
    /// counterclockwise inner boundary at a single corner.
    /// </remarks>
    public class PolygonGrid2D
    {
        public static readonly int[] PossibleRotations = {0, 90, 180, 270};

        private readonly List<Vector2Int> points;

        private readonly int hash;

        public RectangleGrid2D BoundingRectangle { get; }

        /// <summary>
        /// Create a polygon with given points.
        /// </summary>
        /// <param name="points"></param>
        /// <exception cref="ArgumentException">Thrown when invariants do not hold</exception>
        public PolygonGrid2D(IEnumerable<Vector2Int> points)
        {
            this.points = new List<Vector2Int>(points);

            BoundingRectangle = CheckIntegrity();
            hash = ComputeHash();
        }

        private RectangleGrid2D CheckIntegrity()
        {
            if (points.Count < 4)
                throw new ArgumentException("Each polygon must have at least four vertices.");

            var low = points[0];
            var high = low;
            for (var i = 0; i < points.Count; i++)
            {
                var a = points[i];
                var b = points[(i + 1) % points.Count];
                var c = points[(i + 2) % points.Count];
                if (a == b || (a.X != b.X && a.Y != b.Y))
                    throw new ArgumentException("Edges must be nonempty and axis-aligned.");
                if ((a.X == b.X) == (b.X == c.X))
                    throw new ArgumentException("Adjacent edges must be perpendicular.");
                low = new Vector2Int(Math.Min(low.X, a.X), Math.Min(low.Y, a.Y));
                high = new Vector2Int(Math.Max(high.X, a.X), Math.Max(high.Y, a.Y));
            }

            if (!Clockwise(points))
                throw new ArgumentException("Points must be in clockwise order.");
            if (points.Count > 4)
                CheckIntersections();
            return new RectangleGrid2D(low, high);
        }

        // The edge leaving the lowest leftmost corner determines the winding
        // without coordinate products that can overflow on translated outlines.
        private static bool Clockwise(List<Vector2Int> ring)
        {
            var first = 0;
            for (var i = 1; i < ring.Count; i++)
                if (ring[i] < ring[first])
                    first = i;
            return ring[(first + 1) % ring.Count].Y > ring[first].Y;
        }

        private void CheckIntersections()
        {
            var lines = GetLines();
            var intersections = new OrthogonalLineIntersection();
            Vector2Int? join = null;
            for (var i = 0; i < lines.Count; i++)
            for (var j = i + 2; j < lines.Count; j++)
            {
                if (i == 0 && j == lines.Count - 1)
                    continue;
                var a = lines[i];
                var b = lines[j];
                if (!intersections.TryGetIntersection(a, b, out var hit))
                    continue;
                var corner = hit.From;
                if (corner != hit.To || (join.HasValue && corner != join.Value) ||
                    (corner != a.From && corner != a.To) || (corner != b.From && corner != b.To))
                    throw new ArgumentException("Polygon edges must not intersect.");
                join = corner;
            }

            if (join.HasValue && !HasNestedHole(join.Value))
                throw new ArgumentException("A shared corner must connect one nested inner boundary.");
        }

        private bool HasNestedHole(Vector2Int corner)
        {
            var first = points.IndexOf(corner);
            var last = points.LastIndexOf(corner);
            if (last - first < 4 || points.Count - (last - first) < 4 || points.IndexOf(corner, first + 1) != last)
                return false;

            var outer = points.GetRange(first, last - first);
            var inner = points.GetRange(last, points.Count - last);
            inner.AddRange(points.GetRange(0, first));
            if (!Clockwise(outer))
                (outer, inner) = (inner, outer);
            if (!Clockwise(outer) || Clockwise(inner))
                return false;

            // Other intersections have already been ruled out. A ray from
            // any non-shared inner corner must cross the outer ring an odd number of times.
            var point = inner[1];
            var inside = false;
            var a = outer[outer.Count - 1];
            foreach (var b in outer)
            {
                if (a.X == b.X && a.X > point.X && (a.Y > point.Y) != (b.Y > point.Y))
                    inside = !inside;
                a = b;
            }
            return inside;
        }

        private int ComputeHash()
        {
            unchecked
            {
                var hash = 17;
                points.ForEach(x => hash = hash * 23 + x.X + x.Y);
                return hash;
            }
        }

        /// <summary>
        /// Gets point of the polygon.
        /// </summary>
        /// <returns></returns>
        public ReadOnlyCollection<Vector2Int> GetPoints()
        {
            return points.AsReadOnly();
        }

        /// <summary>
        /// Gets all lines of the polygon ordered as they appear on the polygon.
        /// </summary>
        /// <returns></returns>
        public List<OrthogonalLineGrid2D> GetLines()
        {
            var lines = new List<OrthogonalLineGrid2D>();
            var x1 = points[points.Count - 1];

            foreach (var point in points)
            {
                var x2 = x1;
                x1 = point;

                lines.Add(new OrthogonalLineGrid2D(x2, x1));
            }

            return lines;
        }

        /// <inheritdoc />
        public override bool Equals(object obj)
        {
            return obj is PolygonGrid2D other && points.SequenceEqual(other.GetPoints());
        }

        /// <inheritdoc />
        public override int GetHashCode()
        {
            return hash;
        }

        public override string ToString()
        {
            return $"Polygon: ({string.Join(",", points.Select(x => x.ToStringShort()))})";
        }

        /// <summary>
        /// Computes a polygon that has all points moved by a given position.
        /// </summary>
        /// <param name="polygon"></param>
        /// <param name="position"></param>
        /// <returns></returns>
        public static PolygonGrid2D operator +(PolygonGrid2D polygon, Vector2Int position)
        {
            return new PolygonGrid2D(polygon.points.Select(x => x + position));
        }

        #region Transformations

        /// <summary>
        /// Scales the polygon.
        /// </summary>
        /// <param name="factor"></param>
        /// <returns></returns>
        public PolygonGrid2D Scale(Vector2Int factor)
        {
            if (factor.X <= 0 || factor.Y <= 0)
                throw new ArgumentOutOfRangeException(nameof(factor), "Both components of factor must be positive");

            return new PolygonGrid2D(points.Select(x => x.ElementWiseProduct(factor)));
        }

        /// <summary>
        /// Rotates the polygon.
        /// </summary>
        /// <param name="degrees">Degrees divisble by 90.</param>
        /// <returns></returns>
        public PolygonGrid2D Rotate(int degrees)
        {
            if (degrees % 90 != 0)
            {
                throw new ArgumentException("Degrees must be divisible by 90", nameof(degrees));
            }

            var rotatedPoints = GetPoints().Select(x => x.RotateAroundCenter(degrees));
            return new PolygonGrid2D(rotatedPoints);
        }

        /// <summary>
        /// Get all possible rotations of the polygon.
        /// </summary>
        /// <remarks>
        /// Possibly includes duplicates as e.g. all rotations of a square ale equal.
        /// </remarks>
        /// <returns></returns>
        public IEnumerable<PolygonGrid2D> GetAllRotations()
        {
            return PossibleRotations.Select(Rotate);
        }

        /// <summary>
        /// Transforms a given polygon.
        /// </summary>
        /// <remarks>
        /// Returns a new polygon rather than modifying the original one.
        /// 
        /// Some transformations would result in a counter-clockwise order of points, which is currently not allowed.
        /// In that case, the order of points is reversed with the first point staying the same.
        /// </remarks>
        /// <param name="transformation"></param>
        /// <returns></returns>
        public PolygonGrid2D Transform(TransformationGrid2D transformation)
        {
            var newPoints = points.Select(x => x.Transform(transformation));

            // Change order of points if needed
            if (transformation == TransformationGrid2D.MirrorX
                || transformation == TransformationGrid2D.MirrorY
                || transformation == TransformationGrid2D.Diagonal13
                || transformation == TransformationGrid2D.Diagonal24)
            {
                var newPointsList = newPoints.ToList();
                newPoints = new[] {newPointsList[0]}.Concat(newPointsList.Skip(1).Reverse());
            }

            return new PolygonGrid2D(newPoints);
        }

        /// <summary>
        /// Get all possible transformations of the polygon.
        /// </summary>
        /// <remarks>
        /// Possibly includes duplicates as e.g. all rotations of a square ale equal.
        /// </remarks>
        /// <returns></returns>
        public IEnumerable<PolygonGrid2D> GetAllTransformations()
        {
            foreach (var transformation in Enum.GetValues<TransformationGrid2D>())
            {
                yield return Transform(transformation);
            }
        }

        #endregion

        #region Factories

        /// <summary>
        /// Helper method for creating a polygon with side a.
        /// </summary>
        /// <param name="a">Length of the side.</param>
        /// <returns></returns>
        public static PolygonGrid2D GetSquare(int a)
        {
            return GetRectangle(a, a);
        }

        /// <summary>
        /// Helper method to create a rectangle with given sides.
        /// </summary>
        /// <param name="width"></param>
        /// <param name="height"></param>
        /// <returns></returns>
        public static PolygonGrid2D GetRectangle(int width, int height)
        {
            if (width <= 0)
                throw new ArgumentOutOfRangeException(nameof(width), "Both a and b must be greater than 0");

            if (height <= 0)
                throw new ArgumentOutOfRangeException(nameof(height), "Both a and b must be greater than 0");

            var polygon = new PolygonGrid2DBuilder()
                .AddPoint(0, 0)
                .AddPoint(0, height)
                .AddPoint(width, height)
                .AddPoint(width, 0);

            return polygon.Build();
        }

        #endregion
    }
}

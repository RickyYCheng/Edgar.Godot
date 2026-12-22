using System;
using System.Collections.Generic;
using Edgar.Collections;
using System.Linq;
using Edgar.Geometry;
using Edgar.Generators.Common.ConfigurationSpaces;
using Edgar.Common;

namespace Edgar.Generators.Grid2D.Internal
{
    public class ConfigurationSpaceGrid2D : IConfigurationSpace<Vector2Int>
    {
        private readonly List<OrthogonalLineGrid2D> lines;

        public ImmutableArray<OrthogonalLineGrid2D> Lines { get; }

        public IReadOnlyList<ConfigurationSpaceSourceGrid2D> ReverseDoors { get; }

        public ConfigurationSpaceGrid2D(List<OrthogonalLineGrid2D> lines,
            List<ConfigurationSpaceSourceGrid2D> reverseDoors = null)
        {
            this.lines = lines;
            Lines = ImmutableArray.CreateRange(lines);

            if (reverseDoors != null)
            {
                ReverseDoors = reverseDoors.AsReadOnly();
            }
        }

        public Vector2Int GetRandomPosition(Random random)
        {
            var count = lines.Sum(line => (long)line.Length + 1);
            if (count == 0)
                throw new InvalidOperationException("Cannot sample an empty configuration space.");
            var index = count <= int.MaxValue ? random.Next((int)count) : random.NextInt64(count);
            foreach (var line in lines)
            {
                if (index <= line.Length)
                    return line.GetNthPoint((int)index);
                index -= (long)line.Length + 1;
            }
            throw new InvalidOperationException("Invalid sample index.");
        }

        public IEnumerable<Vector2Int> ShuffleAndSamplePositions(int maxPointsPerLine, Random random)
        {
            // Consume all random draws before the caller stops at a zero-energy candidate.
            return Sample(maxPointsPerLine, random).ToArray();
        }

        private IEnumerable<Vector2Int> Sample(int maxPointsPerLine, Random random)
        {
            if (maxPointsPerLine <= 0)
                yield break;
            var intersection = lines.ToList();
            intersection.Shuffle(random);

            foreach (var intersectionLine in intersection)
            {
                if (intersectionLine.Length > maxPointsPerLine)
                {
                    // TODO: this is quite bad when mod == 1
                    var mod = intersectionLine.Length / maxPointsPerLine;

                    for (var i = 0; i < maxPointsPerLine; i++)
                    {
                        var position =
                            intersectionLine.GetNthPoint(i != maxPointsPerLine - 1 ? i * mod : intersectionLine.Length);
                        yield return position;
                    }
                }
                else
                {
                    var points = intersectionLine.GetPoints();
                    points.Shuffle(random);

                    foreach (var position in points)
                    {
                        yield return position;
                    }
                }
            }
        }
    }
}

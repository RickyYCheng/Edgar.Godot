// SPDX-FileCopyrightText: 2026 RickyYCheng
// SPDX-License-Identifier: MIT

using System;
using System.Collections.Generic;
using System.Linq;
using Edgar.Graphs;

namespace Edgar.Algorithms.Algorithms.Graphs;

// Face order and orientation determine the order of random draws during placement.
// Preserve input order for equal choices, including the two sides of a single cycle.
internal static class PlanarEmbedding<T>
{
    public static List<List<T>> Faces(IGraph<T> graph)
    {
        var blocks = GraphAlgorithms.GetBlocks(graph);
        var walks = new List<List<T>>();
        for (var i = blocks.Count - 1; i >= 0; --i)
        {
            var block = blocks[i];
            var joint = block[^1].From;
            List<List<T>> faces = block.Count == 1 ? [[joint, block[0].To]] : Embed(block);
            var parent = Incident(walks, joint);
            if (parent != null)
            {
                var child = Incident(faces, joint);
                faces.Remove(child);
                var pivot = child.IndexOf(joint) + 1;
                parent.InsertRange(parent.IndexOf(joint) + 1, child.Skip(pivot).Concat(child.Take(pivot)));
            }
            walks.AddRange(faces);
        }

        var result = walks.ConvertAll(walk => walk.Distinct().ToList());
        if (result.Count != 0)
        {
            var outer = result.MaxBy(face => face.Count);
            result.Remove(outer);
            result.Add(outer);
        }
        return result;
    }

    private static List<T> Incident(List<List<T>> faces, T joint) =>
        faces.Where(face => face.Contains(joint)).MaxBy(face => face.Count);

    // Demoucron's algorithm. Insert the segment with the fewest admissible
    // faces and split the first such face along a path between two contacts.
    private static List<List<T>> Embed(List<IEdge<T>> block)
    {
        var remaining = new UndirectedAdjacencyListGraph<T>();
        foreach (var vertex in block.SelectMany(edge => new[] { edge.From, edge.To }).Distinct())
            remaining.AddVertex(vertex);
        foreach (var edge in block.Skip(1))
            remaining.AddEdge(edge.From, edge.To);
        var cycle = GraphAlgorithms.GetShortestPath(remaining, block[0].From, block[0].To);
        var faces = new List<List<T>> { cycle, cycle.AsEnumerable().Reverse().ToList() };
        var placed = new HashSet<T>();
        var used = new HashSet<(T, T)>();
        void Draw(List<T> path)
        {
            placed.UnionWith(path);
            for (var i = 1; i < path.Count; ++i)
            {
                used.Add((path[i - 1], path[i]));
                used.Add((path[i], path[i - 1]));
            }
        }

        Draw(cycle);
        while (used.Count < 2 * (block.Count - 1))
        {
            var fewest = int.MaxValue;
            var index = -1;
            Segment selected = default;
            foreach (var segment in Segments(remaining, placed, used))
            {
                var target = -1;
                var count = 0;
                for (var i = 0; i < faces.Count; ++i)
                {
                    if (!segment.Contacts.All(faces[i].Contains))
                        continue;
                    if (count++ == 0)
                        target = i;
                }
                if (count == 0)
                    throw new InvalidOperationException("Graph is not planar.");
                if (count < fewest)
                {
                    index = target;
                    selected = segment;
                    fewest = count;
                }
            }

            if (index < 0 || selected.Contacts.Count < 2)
                throw new InvalidOperationException("Invalid planar block.");
            var path = selected.Path(remaining);
            Draw(path);
            var face = faces[index];
            var left = face.IndexOf(path[0]);
            var right = face.IndexOf(path[^1]);
            if (left > right)
            {
                path.Reverse();
                (left, right) = (right, left);
            }
            faces[index] = [..path, ..face.Skip(right + 1), ..face.Take(left)];
            path.Reverse();
            faces.Add([..path, ..face.GetRange(left + 1, right - left - 1)]);
        }
        return faces;
    }

    private readonly record struct Segment(List<T> Contacts, HashSet<T> Interior)
    {
        public List<T> Path(IGraph<T> graph)
        {
            var a = Contacts[0];
            var b = Contacts[1];
            if (Interior == null)
                return [a, b];

            var component = GraphAlgorithms.GetInducedSubgraph(graph, Interior, new UndirectedAdjacencyListGraph<T>());
            var starts = graph.GetNeighbors(a).Where(Interior.Contains).ToList();
            var last = graph.GetNeighbors(b).First(Interior.Contains);
            return [a, ..GraphAlgorithms.GetShortestPath(component, starts, last), b];
        }
    }

    private static IEnumerable<Segment> Segments(IGraph<T> graph, HashSet<T> placed, HashSet<(T, T)> used)
    {
        var seen = new HashSet<T>(placed);
        foreach (var vertex in graph.Vertices)
        {
            if (!seen.Add(vertex))
                continue;
            var queue = new List<T> { vertex };
            var contacts = new List<T>();
            for (var i = 0; i < queue.Count; ++i)
            {
                foreach (var neighbor in graph.GetNeighbors(queue[i]))
                {
                    if (placed.Contains(neighbor))
                    {
                        if (!contacts.Contains(neighbor))
                            contacts.Add(neighbor);
                    }
                    else if (seen.Add(neighbor))
                        queue.Add(neighbor);
                }
            }
            yield return new Segment(contacts, queue.ToHashSet());
        }
        foreach (var edge in graph.Edges)
            if (placed.Contains(edge.From) && placed.Contains(edge.To) && !used.Contains((edge.From, edge.To)))
                yield return new Segment([edge.From, edge.To], null);
    }
}

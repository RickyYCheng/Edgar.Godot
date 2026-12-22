using System;
using System.Collections.Generic;

namespace Edgar.Graphs
{
    /// <summary>
    /// A graph where edges are represented as an adjacency lists.
    /// </summary>
    /// <typeparam name="T"></typeparam>
    public class UndirectedAdjacencyListGraph<T> : IGraph<T>
    {
        /// <inheritdoc />
        public bool IsDirected { get; } = false;

        /// <inheritdoc />
        public IEnumerable<T> Vertices => adjacencyLists.Keys;

        /// <inheritdoc />
        public IEnumerable<IEdge<T>> Edges => edges;

        // Preserve the order and orientation supplied by AddConnection.
        private readonly List<IEdge<T>> edges = [];

        /// <inheritdoc />
        public int VerticesCount => adjacencyLists.Count;

        private readonly Dictionary<T, List<T>> adjacencyLists = new Dictionary<T, List<T>>();

        /// <inheritdoc />
        public void AddVertex(T vertex)
        {
            if (adjacencyLists.ContainsKey(vertex))
                throw new ArgumentException("Vertex already exists");

            adjacencyLists[vertex] = new List<T>();
        }

        /// <inheritdoc />
        public void AddEdge(T from, T to)
        {
            if (!adjacencyLists.TryGetValue(from, out var fromList) || !adjacencyLists.TryGetValue(to, out var toList))
                throw new ArgumentException("One of the vertices does not exist");

            if (EqualityComparer<T>.Default.Equals(from, to))
                throw new ArgumentException("A vertex cannot be connected to itself.");

            if (fromList.Contains(to))
                throw new ArgumentException("The edge was already added");

            edges.Add(new Edge<T>(from, to));
            fromList.Add(to);
            toList.Add(from);
        }

        /// <inheritdoc />
        public IEnumerable<T> GetNeighbors(T vertex)
        {
            if (!adjacencyLists.TryGetValue(vertex, out var neighbours))
                throw new ArgumentException("The vertex does not exist");

            return neighbours;
        }

        public IEnumerable<T> GetNeighbours(T vertex)
        {
            return GetNeighbors(vertex);
        }

        /// <inheritdoc />
        public bool HasEdge(T from, T to)
        {
            foreach (var neighbour in GetNeighbors(from))
            {
                if (neighbour.Equals(to))
                    return true;
            }

            return false;
        }
    }
}

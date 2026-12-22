using System;
using System.Collections.Generic;
using System.Linq;
using Edgar.Graphs;
using Edgar.Generators.Common.Logging;

namespace Edgar.Generators.Common.ChainDecomposition
{
    /// <summary>
    /// Breadth-first search guided chain decomposition
    /// </summary>
    /// <typeparam name="TNode"></typeparam>
    public class BreadthFirstChainDecomposition<TNode> : ChainDecompositionBase<TNode>
    {
        private readonly List<TNode> fixedRooms;
        private readonly int maxTreeSize;
        private readonly bool mergeSmallChains;
        private readonly bool startTreeWithMultipleVertices;
        private readonly bool preferSmallCycles;
        private readonly TreeComponentStrategy treeComponentStrategy;
        private readonly Logger logger;

        public BreadthFirstChainDecomposition(int maxTreeSize, bool mergeSmallChains,
            bool startTreeWithMultipleVertices, TreeComponentStrategy treeComponentStrategy, Logger logger = null)
        {
            this.maxTreeSize = maxTreeSize;
            this.preferSmallCycles = true;
            this.mergeSmallChains = mergeSmallChains;
            this.startTreeWithMultipleVertices = startTreeWithMultipleVertices;
            this.treeComponentStrategy = treeComponentStrategy;
            this.logger = logger;
        }

        public BreadthFirstChainDecomposition(ChainDecompositionConfiguration configuration, Logger logger = null,
            List<TNode> fixedRooms = null)
        {
            this.fixedRooms = fixedRooms;
            this.maxTreeSize = configuration.MaxTreeSize;
            this.mergeSmallChains = configuration.MergeSmallChains;
            this.startTreeWithMultipleVertices = configuration.StartTreeWithMultipleVertices;
            this.treeComponentStrategy = configuration.TreeComponentStrategy;
            this.preferSmallCycles = configuration.PreferSmallCycles;
            this.logger = logger;
        }

        public override List<Chain<TNode>> GetChains(IGraph<TNode> graph)
        {
            if (maxTreeSize <= 0)
                throw new ArgumentOutOfRangeException(nameof(maxTreeSize));
            if (graph.VerticesCount == 0)
                throw new ArgumentException("A graph must have at least one room.", nameof(graph));
            Initialize(graph);
            if (Faces.Count > 0)
                Faces.RemoveAt(Faces.Count - 1);

            var onFace = Faces.SelectMany(face => face).ToHashSet();
            var chains = new List<Chain<TNode>>();
            var covered = new HashSet<TNode>();
            void Add(List<TNode> nodes, bool isFace)
            {
                if (nodes.Count == 0 || nodes.Any(node => !covered.Add(node)))
                    throw new InvalidOperationException("The decomposition did not reach a new room.");
                chains.Add(new Chain<TNode>(nodes, chains.Count, isFace));
                logger?.WriteLine($"[{string.Join(",", nodes)}]");
            }

            if (fixedRooms is { Count: > 0 })
            {
                var anchors = graph.Vertices.Where(fixedRooms.Contains).ToList();
                if (anchors.Count != 0)
                {
                    var path = anchors.Count <= 3 ? GraphAlgorithms.GetShortestMultiPath(graph, anchors) : anchors;
                    Add(GraphAlgorithms.OrderNodesByDFSDistance(graph, path), true);
                }
            }

            while (covered.Count < graph.VerticesCount)
            {
                var cycle = ChooseCycle(covered);
                if (cycle.Count != 0)
                    Add(cycle, true);
                else
                    Add(ChooseTree(chains, covered, onFace), false);
            }
            return chains;
        }

        // Keep the first face on ties. Walking neighbors of previously placed
        // rooms instead would give different priorities to equal-sized cycles.
        private List<TNode> ChooseCycle(HashSet<TNode> covered)
        {
            var best = new List<TNode>();
            foreach (var face in Faces)
            {
                var available = face.Where(node => !covered.Contains(node)).ToList();
                if (available.Count == 0 || covered.Count != 0 &&
                    !available.Any(node => Graph.GetNeighbors(node).Any(covered.Contains)))
                    continue;
                if (best.Count == 0 || (preferSmallCycles ? available.Count < best.Count : available.Count > best.Count))
                    best = available;
            }
            if (covered.Count == 0 || best.Count < 2)
                return best;

            var result = new List<TNode>(best.Count);
            var order = new Dictionary<TNode, int>();
            while (best.Count > 0)
            {
                var selected = 0;
                var rank = int.MaxValue;
                for (var i = 0; i < best.Count; ++i)
                {
                    foreach (var neighbor in Graph.GetNeighbors(best[i]))
                    {
                        var value = covered.Contains(neighbor) ? -1 : order.GetValueOrDefault(neighbor, int.MaxValue);
                        if (value >= rank)
                            continue;
                        rank = value;
                        selected = i;
                    }
                }
                var next = best[selected];
                order.Add(next, result.Count);
                result.Add(next);
                best.RemoveAt(selected);
            }
            return result;
        }

        private List<TNode> ChooseTree(List<Chain<TNode>> chains, HashSet<TNode> covered, HashSet<TNode> onFace)
        {
            var reserved = new HashSet<TNode>(covered);
            var candidates = new List<(int Parent, List<TNode> Nodes)>();
            void Expand(IEnumerable<TNode> starts, int parent)
            {
                var tree = new List<TNode>();
                var queue = new LinkedList<TNode>();
                void Append(TNode node)
                {
                    if (tree.Count < maxTreeSize && reserved.Add(node))
                    {
                        tree.Add(node);
                        queue.AddLast(node);
                    }
                }
                foreach (var start in starts)
                    Append(start);
                while (queue.Count > 0 && tree.Count < maxTreeSize)
                {
                    var current = treeComponentStrategy == TreeComponentStrategy.BreadthFirst ? queue.First : queue.Last;
                    queue.Remove(current);
                    if (!onFace.Contains(current.Value))
                        foreach (var neighbor in Graph.GetNeighbors(current.Value))
                            Append(neighbor);
                }
                if (tree.Count > 0)
                    candidates.Add((parent, tree));
            }

            if (chains.Count == 0)
                Expand([Graph.Vertices.First(node => Graph.GetNeighbors(node).Count() <= 1)], -1);
            else
                foreach (var chain in chains)
                foreach (var node in chain.Nodes)
                {
                    var adjacent = Graph.GetNeighbors(node);
                    if (startTreeWithMultipleVertices)
                        Expand(adjacent, chain.Number);
                    else
                        foreach (var neighbor in adjacent)
                            Expand([neighbor], chain.Number);
                }

            var result = new List<TNode>();
            foreach (var (_, nodes) in candidates.OrderBy(x => x.Parent).ThenByDescending(x => x.Nodes.Count))
            {
                if (result.Count + nodes.Count <= maxTreeSize)
                    result.AddRange(nodes);
                if (!mergeSmallChains)
                    break;
            }
            return result;
        }
    }
}

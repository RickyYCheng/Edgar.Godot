using System;
using System.Collections.Generic;
using System.Threading;
using Edgar.Generators.Common.ChainDecomposition;
using Edgar.Generators.Common.LayoutEvolvers;
using Edgar.Common.Interfaces;

namespace Edgar.Generators.Common.GeneratorPlanners
{
    /// <summary>Depth-first planner. Only the active path owns search iterators.</summary>
    public class GeneratorPlanner<TLayout, TNode> : IGeneratorPlanner<TLayout, TNode>, ICancellable
        where TLayout : ISmartCloneable<TLayout>
    {
        private readonly int maximumBranching;
        protected CancellationToken? CancellationToken;

        public event Action<TLayout> OnLayoutGenerated;

        public GeneratorPlanner(int maximumBranching = 5)
        {
            if (maximumBranching < 1)
                throw new ArgumentOutOfRangeException(nameof(maximumBranching));
            this.maximumBranching = maximumBranching;
        }

        public TLayout Generate(TLayout initialLayout, List<Chain<TNode>> chains,
            ILayoutEvolver<TLayout, TNode> layoutEvolver)
        {
            foreach (var step in Search(initialLayout, chains, layoutEvolver))
                if (step.HasLayout)
                    return step.Layout;
            return default;
        }

        IEnumerable<SearchStep<TLayout>> IGeneratorPlanner<TLayout, TNode>.Search(TLayout initialLayout,
            List<Chain<TNode>> chains, ILayoutEvolver<TLayout, TNode> evolver) => Search(initialLayout, chains, evolver);

        private IEnumerable<SearchStep<TLayout>> Search(TLayout initialLayout, List<Chain<TNode>> chains,
            ILayoutEvolver<TLayout, TNode> evolver)
        {
            if (chains.Count == 0)
            {
                if (CancellationToken?.IsCancellationRequested != true)
                {
                    OnLayoutGenerated?.Invoke(initialLayout);
                    yield return SearchStep<TLayout>.Candidate(initialLayout);
                }
                yield break;
            }

            var path = new Stack<IEnumerator<SearchStep<TLayout>>>(chains.Count);
            void Push(TLayout layout) =>
                path.Push(evolver.Search(layout.SmartClone(), chains[path.Count], maximumBranching).GetEnumerator());

            try
            {
                while (CancellationToken?.IsCancellationRequested != true)
                {
                    if (path.Count == 0)
                        Push(initialLayout);

                    var current = path.Peek();
                    if (!current.MoveNext())
                    {
                        path.Pop().Dispose();
                        yield return default;
                        continue;
                    }

                    var step = current.Current;
                    if (!step.HasLayout)
                    {
                        yield return step;
                        continue;
                    }

                    if (path.Count == chains.Count)
                    {
                        OnLayoutGenerated?.Invoke(step.Layout);
                        yield return step;
                        yield break;
                    }
                    Push(step.Layout);
                }
            }
            finally
            {
                while (path.TryPop(out var frame))
                    frame.Dispose();
            }
        }

        public virtual void SetCancellationToken(CancellationToken? cancellationToken)
        {
            CancellationToken = cancellationToken;
        }
    }
}

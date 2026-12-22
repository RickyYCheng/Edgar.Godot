using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Threading;
using Edgar.Generators.Common.ChainDecomposition;
using Edgar.Generators.Common.GeneratorPlanners;
using Edgar.Generators.Common.LayoutConverters;
using Edgar.Generators.Common.LayoutEvolvers;
using Edgar.Common.Interfaces;

namespace Edgar.Generators.Common.LayoutGenerators
{
    /// <summary>
    /// Simple chain based procedural level generator. Serves as a base for the dungeon generator.
    /// </summary>
    /// <typeparam name="TMapDescription"></typeparam>
    /// <typeparam name="TLayout"></typeparam>
    /// <typeparam name="TOutputLayout"></typeparam>
    /// <typeparam name="TNode"></typeparam>
    public class ChainBasedGenerator<TLayout, TOutputLayout, TNode> : IRandomInjectable, ICancellable
    {
        private readonly TLayout initialLayout;
        private readonly IGeneratorPlanner<TLayout, TNode> generatorPlanner;
        private readonly List<Chain<TNode>> chains;
        private readonly ILayoutEvolver<TLayout, TNode> layoutEvolver;
        private readonly ILayoutConverter<TLayout, TOutputLayout> layoutConverter;

        protected Random Random = new Random();
        protected CancellationToken? CancellationToken;

        public event Action<Random> OnRandomInjected;
        public event Action<CancellationToken> OnCancellationTokenInjected;

        public ChainBasedGenerator(TLayout initialLayout, IGeneratorPlanner<TLayout, TNode> generatorPlanner,
            List<Chain<TNode>> chains, ILayoutEvolver<TLayout, TNode> layoutEvolver,
            ILayoutConverter<TLayout, TOutputLayout> layoutConverter)
        {
            this.initialLayout = initialLayout;
            this.generatorPlanner = generatorPlanner;
            this.chains = chains;
            this.layoutEvolver = layoutEvolver;
            this.layoutConverter = layoutConverter;
        }

        /// <summary>
        /// Generates a layout.
        /// </summary>
        /// <returns></returns>
        public TOutputLayout GenerateLayout()
        {
            var clock = Stopwatch.StartNew();
            IterationsCount = 0;
            LayoutsCount = 0;
            layoutEvolver.OnPerturbed += Count;
            try
            {
                foreach (var step in Search())
                {
                    if (step.HasLayout)
                    {
                        LayoutsCount = 1;
                        return step.Layout;
                    }
                }
                return default;
            }
            finally
            {
                layoutEvolver.OnPerturbed -= Count;
                TimeTotal = clock.ElapsedMilliseconds;
            }

            void Count(object sender, TLayout layout) => ++IterationsCount;
        }

        internal IEnumerable<SearchStep<TOutputLayout>> Search()
        {
            try
            {
                OnRandomInjected?.Invoke(Random);
                OnCancellationTokenInjected?.Invoke(CancellationToken.GetValueOrDefault());
                foreach (var step in generatorPlanner.Search(initialLayout, chains, layoutEvolver))
                {
                    if (CancellationToken?.IsCancellationRequested == true)
                        yield break;

                    if (step.HasLayout)
                    {
                        var result = layoutConverter.Convert(step.Layout, true);
                        yield return SearchStep<TOutputLayout>.Candidate(result);
                        yield break;
                    }
                    yield return step.CountsIteration ? SearchStep<TOutputLayout>.Iteration : default;
                }
            }
            finally
            {
                if (CancellationToken?.IsCancellationRequested == true)
                    CancellationToken = null;
            }
        }

        public long TimeTotal { get; private set; }
        public int IterationsCount { get; private set; }
        public int LayoutsCount { get; private set; }

        public void InjectRandomGenerator(Random random)
        {
            Random = random;
        }

        public void SetCancellationToken(CancellationToken? cancellationToken)
        {
            CancellationToken = cancellationToken;
        }
    }
}

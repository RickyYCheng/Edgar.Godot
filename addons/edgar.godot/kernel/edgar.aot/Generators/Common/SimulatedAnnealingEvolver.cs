using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using Edgar.Generators.Common.ChainDecomposition;
using Edgar.Generators.Common.LayoutEvolvers;
using Edgar.Generators.Common.LayoutEvolvers.SimulatedAnnealing;
using Edgar.Generators.Common.LayoutOperations;
using Edgar.Generators.Common.Layouts;
using Edgar.Common.Interfaces;

namespace Edgar.Generators.Common
{
    /// <summary>
    /// Implementation of a simulated annealing evolver.
    /// </summary>
    /// <typeparam name="TLayout"></typeparam>
    /// <typeparam name="TNode"></typeparam>
    /// <typeparam name="TConfiguration"></typeparam>
    public class SimulatedAnnealingEvolver<TLayout, TNode, TConfiguration> : ILayoutEvolver<TLayout, TNode>,
        IRandomInjectable, ICancellable
        where TLayout : ILayout<TNode, TConfiguration>, ISmartCloneable<TLayout>
    {
        protected Random Random;
        protected CancellationToken? CancellationToken;

        protected IChainBasedLayoutOperations<TLayout, TNode> LayoutOperations;

        public event EventHandler<TLayout> OnPerturbed;
        public event EventHandler<TLayout> OnValid;
        public event EventHandler<SimulatedAnnealingEventArgs> OnEvent;

        protected SimulatedAnnealingConfiguration Configuration;
        protected SimulatedAnnealingConfigurationProvider ConfigurationProvider;

        private readonly bool addNodesGreedilyBeforeEvolve;

        // TODO: should configuration be null by default?
        public SimulatedAnnealingEvolver(IChainBasedLayoutOperations<TLayout, TNode> layoutOperations,
            SimulatedAnnealingConfiguration configuration = null, bool addNodesGreedilyBeforeEvolve = false)
        {
            LayoutOperations = layoutOperations ?? throw new ArgumentNullException(nameof(layoutOperations));
            Configuration = configuration ?? SimulatedAnnealingConfiguration.GetDefaultConfiguration();
            this.addNodesGreedilyBeforeEvolve = addNodesGreedilyBeforeEvolve;
        }

        public SimulatedAnnealingEvolver(IChainBasedLayoutOperations<TLayout, TNode> layoutOperations,
            SimulatedAnnealingConfigurationProvider configurationProvider, bool addNodesGreedilyBeforeEvolve = false)
        {
            LayoutOperations = layoutOperations ?? throw new ArgumentNullException(nameof(layoutOperations));
            ConfigurationProvider =
                configurationProvider ?? throw new ArgumentNullException(nameof(configurationProvider));
            this.addNodesGreedilyBeforeEvolve = addNodesGreedilyBeforeEvolve;
        }

        protected SimulatedAnnealingConfiguration GetConfiguration(int chainNumber)
        {
            if (ConfigurationProvider != null)
            {
                return ConfigurationProvider.GetConfiguration(chainNumber);
            }

            return Configuration;
        }

        /// <inheritdoc />
        public IEnumerable<TLayout> Evolve(TLayout initialLayout, Chain<TNode> chain, int count)
        {
            foreach (var step in Search(initialLayout, chain, count))
                if (step.HasLayout)
                    yield return step.Layout;
        }

        IEnumerable<SearchStep<TLayout>> ILayoutEvolver<TLayout, TNode>.Search(TLayout initialLayout,
            Chain<TNode> chain, int count) => Search(initialLayout, chain, count);

        private IEnumerable<SearchStep<TLayout>> Search(TLayout initialLayout, Chain<TNode> chain, int count)
        {
            var configuration = GetConfiguration(chain.Number);
            if (configuration == null || configuration.Cycles < 1 || configuration.TrialsPerCycle < 1 ||
                configuration.MaxIterationsWithoutSuccess < 0 || configuration.MaxStageTwoFailures < 0)
                throw new InvalidOperationException($"Invalid annealing settings for chain {chain.Number}.");

            if (!chain.IsFromFace && configuration.HandleTreesGreedily)
            {
                var trials = 0;
                var previous = 0;
                for (var attempt = 0; attempt < 2; ++attempt)
                {
                    if (CancellationToken?.IsCancellationRequested == true)
                        yield break;

                    var copy = initialLayout.SmartClone();
                    foreach (var work in LayoutOperations.PlaceRooms(copy, chain.Nodes, true))
                    {
                        trials += work;
                        yield return default;
                    }
                    OnPerturbed?.Invoke(this, copy);
                    yield return SearchStep<TLayout>.Iteration;
                    if (CancellationToken?.IsCancellationRequested == true)
                        yield break;

                    var valid = LayoutOperations.IsLayoutValid(copy);
                    if (valid)
                    {
                        foreach (var placed in LayoutOperations.PlaceCorridors(copy, chain.Nodes))
                        {
                            yield return default;
                            if (!placed)
                            {
                                valid = false;
                                break;
                            }
                        }
                    }
                    if (valid)
                    {
                        OnPerturbed?.Invoke(this, copy);
                        yield return SearchStep<TLayout>.Iteration;
                        if (CancellationToken?.IsCancellationRequested == true)
                            yield break;
                        Report(SimulatedAnnealingEventType.LayoutGenerated);
                        yield return SearchStep<TLayout>.Candidate(copy);
                    }
                    Report(SimulatedAnnealingEventType.OutOfIterations);
                }
                yield break;

                void Report(SimulatedAnnealingEventType type)
                {
                    OnEvent?.Invoke(this, new SimulatedAnnealingEventArgs
                    {
                        Type = type, ChainNumber = chain.Number, LayoutsGenerated = -1,
                        IterationsSinceLastEvent = trials - previous, IterationsTotal = trials,
                    });
                    previous = trials;
                }
            }

            if (addNodesGreedilyBeforeEvolve)
                foreach (var _ in LayoutOperations.PlaceRooms(initialLayout, chain.Nodes, true))
                    yield return default;

            const double p0 = 0.2d;
            const double p1 = 0.01d;
            var t0 = -1d / Math.Log(p0);
            var t1 = -1d / Math.Log(p1);
            var ratio = Math.Pow(t1 / t0, 1d / Math.Max(1, configuration.Cycles - 1));
            var deltaEAvg = 0d;
            var acceptedSolutions = 1;

            var t = t0;

            var layouts = new List<TLayout>();
            var originalLayout = initialLayout;
            var currentLayout = originalLayout;

            var numberOfFailures = 0;
            var stageTwoFailures = 0;

            var iterations = 0;
            var lastEventIterations = 0;

            var shouldStop = false;

            for (var i = 0; i < configuration.Cycles; i++)
            {
                var wasAccepted = false;

                if (enableRandomRestarts)
                {
                    if (ShouldRestart(numberOfFailures))
                    {
                        OnEvent?.Invoke(this, new SimulatedAnnealingEventArgs()
                        {
                            Type = SimulatedAnnealingEventType.RandomRestart,
                            IterationsSinceLastEvent = iterations - lastEventIterations,
                            IterationsTotal = iterations,
                            LayoutsGenerated = layouts.Count,
                            ChainNumber = chain.Number,
                        });
                        yield break;
                    }
                }

                if (iterations - lastEventIterations > configuration.MaxIterationsWithoutSuccess)
                {
                    break;
                }

                if (shouldStop)
                {
                    break;
                }

                for (var j = 0; j < configuration.TrialsPerCycle; j++)
                {
                    if (CancellationToken.HasValue && CancellationToken.Value.IsCancellationRequested)
                        yield break;

                    if (stageTwoFailures > configuration.MaxStageTwoFailures)
                    {
                        shouldStop = true;
                        break;
                    }

                    iterations++;
                    var perturbedLayout = PerturbLayout(currentLayout, chain.Nodes, out var energyDelta);

                    OnPerturbed?.Invoke(this, perturbedLayout);
                    yield return SearchStep<TLayout>.Iteration;
                    if (CancellationToken?.IsCancellationRequested == true)
                        yield break;

                    // TODO: can we check the energy instead?
                    if (LayoutOperations.IsLayoutValid(perturbedLayout, chain.Nodes))
                    {

                        if (enableRandomRestarts && randomRestartsSuccessPlace == RestartSuccessPlace.OnValid)
                        {
                            wasAccepted = true;

                            if (randomRestartsResetCounter)
                            {
                                numberOfFailures = 0;
                            }
                        }

                        // TODO: wouldn't it be too slow to compare againts all?
                        if (IsDifferentEnough(perturbedLayout, layouts))
                        {
                            var newLayout = perturbedLayout.SmartClone();
                            var shouldContinue = true;
                            foreach (var placed in LayoutOperations.PlaceCorridors(newLayout, chain.Nodes))
                            {
                                yield return default;
                                if (!placed)
                                {
                                    shouldContinue = false;
                                    break;
                                }
                            }

                            if (shouldContinue)
                            {
                                layouts.Add(newLayout);
                                OnValid?.Invoke(this, newLayout);

                                if (enableRandomRestarts &&
                                    randomRestartsSuccessPlace == RestartSuccessPlace.OnValidAndDifferent)
                                {
                                    wasAccepted = true;

                                    if (randomRestartsResetCounter)
                                    {
                                        numberOfFailures = 0;
                                    }
                                }

                                OnEvent?.Invoke(this, new SimulatedAnnealingEventArgs()
                                {
                                    Type = SimulatedAnnealingEventType.LayoutGenerated,
                                    IterationsSinceLastEvent = iterations - lastEventIterations,
                                    IterationsTotal = iterations,
                                    LayoutsGenerated = layouts.Count,
                                    ChainNumber = chain.Number,
                                });

                                yield return SearchStep<TLayout>.Candidate(newLayout);

                                lastEventIterations = iterations;
                                stageTwoFailures = 0;

                                if (layouts.Count >= count)
                                {

                                    yield break;
                                }
                            }
                            else
                            {
                                stageTwoFailures++;

                                OnEvent?.Invoke(this, new SimulatedAnnealingEventArgs()
                                {
                                    Type = SimulatedAnnealingEventType.StageTwoFailure,
                                    IterationsSinceLastEvent = iterations - lastEventIterations,
                                    IterationsTotal = iterations,
                                    LayoutsGenerated = layouts.Count,
                                    ChainNumber = chain.Number,
                                    ResetsIterationsSinceLastEvent = false,
                                });
                            }
                        }
                    }

                    var deltaAbs = Math.Abs(energyDelta);
                    var accept = false;

                    if (energyDelta > 0)
                    {
                        if (i == 0 && j == 0)
                        {
                            deltaEAvg = deltaAbs * 15;
                        }

                        var p = Math.Exp(-deltaAbs / (deltaEAvg * t));
                        if (deltaEAvg > 0 && Random.NextDouble() < p)
                            accept = true;
                    }
                    else
                    {
                        accept = true;
                    }

                    if (accept)
                    {
                        acceptedSolutions++;
                        currentLayout = perturbedLayout;
                        deltaEAvg = (deltaEAvg * (acceptedSolutions - 1) + deltaAbs) / acceptedSolutions;

                        if (enableRandomRestarts && randomRestartsSuccessPlace == RestartSuccessPlace.OnAccepted)
                        {
                            wasAccepted = true;

                            if (randomRestartsResetCounter)
                            {
                                numberOfFailures = 0;
                            }
                        }

                    }
                }

                if (!wasAccepted)
                {
                    numberOfFailures++;
                }

                t = t * ratio;
            }

            OnEvent?.Invoke(this, new SimulatedAnnealingEventArgs()
            {
                Type = SimulatedAnnealingEventType.OutOfIterations,
                IterationsSinceLastEvent = iterations - lastEventIterations,
                IterationsTotal = iterations,
                LayoutsGenerated = layouts.Count,
                ChainNumber = chain.Number,
            });
        }

        private TLayout PerturbLayout(TLayout layout, IList<TNode> chain, out double energyDelta)
        {
            // TODO: sometimes perturb a node that is not in the current chain?
            var newLayout = layout.SmartClone();

            var energy = LayoutOperations.GetEnergy(newLayout);

            LayoutOperations.PerturbLayout(newLayout, chain, true);

            var newEnergy = LayoutOperations.GetEnergy(newLayout);
            energyDelta = newEnergy - energy;

            return newLayout;
        }

        private bool IsDifferentEnough(TLayout layout, IList<TLayout> layouts)
        {
            return layouts.All(x => LayoutOperations.AreDifferentEnough(layout, x));
        }

        private bool enableRandomRestarts = true;
        private RestartSuccessPlace randomRestartsSuccessPlace = RestartSuccessPlace.OnValidAndDifferent;
        private bool randomRestartsResetCounter = false;
        private float randomRestartsScale = 1;
        private List<int> randomRestartProbabilities = new List<int>() {2, 3, 5, 7};

        /// <summary>
        /// Set up random restarts strategy.
        /// </summary>
        /// <param name="enable"></param>
        /// <param name="successPlace"></param>
        /// <param name="resetCounter"></param>
        /// <param name="scale"></param>
        public void SetRandomRestarts(bool enable,
            RestartSuccessPlace successPlace = RestartSuccessPlace.OnValidAndDifferent, bool resetCounter = false,
            float scale = 1f)
        {
            enableRandomRestarts = enable;
            randomRestartsSuccessPlace = successPlace;
            randomRestartsResetCounter = resetCounter;

            if (scale <= 0)
                throw new ArgumentException();

            randomRestartsScale = scale;
            randomRestartProbabilities =
                (new List<int>() {2, 3, 5, 7}).Select(x => (int) (x * randomRestartsScale)).ToList();
        }

        private bool ShouldRestart(int numberOfFailures)
        {
            // ReSharper disable once ReplaceWithSingleAssignment.False
            var shouldRestart = false;

            if (numberOfFailures > 8 && Random.Next(0, randomRestartProbabilities[0]) == 0)
            {
                shouldRestart = true;
            }
            else if (numberOfFailures > 6 && Random.Next(0, randomRestartProbabilities[1]) == 0)
            {
                shouldRestart = true;
            }
            else if (numberOfFailures > 4 && Random.Next(0, randomRestartProbabilities[2]) == 0)
            {
                shouldRestart = true;
            }
            else if (numberOfFailures > 2 && Random.Next(0, randomRestartProbabilities[3]) == 0)
            {
                shouldRestart = true;
            }

            return shouldRestart;
        }

        public enum RestartSuccessPlace
        {
            OnValid,
            OnValidAndDifferent,
            OnAccepted
        }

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

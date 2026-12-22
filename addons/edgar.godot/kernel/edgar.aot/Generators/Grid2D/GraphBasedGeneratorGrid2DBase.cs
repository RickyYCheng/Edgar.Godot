using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Threading;
using Edgar.Generators.Common;
using Edgar.Generators.Common.LayoutEvolvers.SimulatedAnnealing;
using Edgar.Generators.Common.LayoutGenerators;
using Edgar.Common.Interfaces;

namespace Edgar.Generators.Grid2D
{
    /// <summary>Cooperative, single-threaded search. Each instance owns one active run.</summary>
    public abstract class GraphBasedGeneratorGrid2DBase<TOutputLayout>
        : IRandomInjectable, ICancellable, IObservableGenerator<TOutputLayout>
    {
        private readonly Stopwatch clock = new();
        private IEnumerator<SearchStep<TOutputLayout>> search;
        private CancellationToken? token;
        private bool advancing;
        private bool cancelRequested;
        private bool cancellationPending;

        public long TimeTotal => clock.ElapsedMilliseconds;
        public int IterationsCount { get; private set; }
        public bool IsGenerating => search != null;

        public TOutputLayout GenerateLayout()
        {
            if (!BeginGeneration())
                throw new InvalidOperationException("A generation is already active.");
            GenerationStep<TOutputLayout> result;
            do
            {
                result = Step(int.MaxValue, 0);
            } while (!result.Done);
            return result.Layout;
        }

        /// <summary>Start a run without advancing it. A second start leaves the active run untouched.</summary>
        public bool BeginGeneration()
        {
            if (IsGenerating || advancing)
                return false;
            if (token.HasValue && IsEarlyStoppingEnabled())
                throw new InvalidOperationException("Cancellation tokens and early stopping are mutually exclusive.");

            cancellationPending = false;
            cancelRequested = false;
            clock.Reset();
            IterationsCount = 0;
            DoSetCancellationToken(token);
            search = Search().GetEnumerator();
            return true;
        }

        /// <summary>
        /// Advance by at most maxIterations perturbations. The optional clock budget is
        /// checked at safe points between operations. Zero disables the slice timer.
        /// </summary>
        public GenerationStep<TOutputLayout> Step(int maxIterations = 64, int maxMilliseconds = 2)
        {
            if (advancing)
                throw new InvalidOperationException("Cannot step recursively from a generator callback.");
            if (cancellationPending)
            {
                cancellationPending = false;
                return Report(GenerationStatus.Cancelled);
            }
            if (!IsGenerating)
                return new(GenerationStatus.Idle, 0, 0, default);
            if (maxIterations <= 0 || maxMilliseconds < 0)
                return Report(GenerationStatus.InvalidBudget);

            advancing = true;
            var start = clock.Elapsed;
            clock.Start();
            try
            {
                var reason = StopReason();
                if (reason.HasValue)
                    return Finish(reason.Value);

                while (true)
                {
                    var advanced = search.MoveNext();
                    reason = StopReason();
                    if (reason.HasValue)
                        return Finish(reason.Value);
                    if (!advanced)
                        return Finish(GenerationStatus.NoSolution);

                    var step = search.Current;
                    if (step.HasLayout)
                        return Finish(GenerationStatus.Success, step.Layout);
                    if (step.CountsIteration)
                        --maxIterations;
                    if (maxIterations == 0 || (maxMilliseconds > 0 && (clock.Elapsed - start).TotalMilliseconds >= maxMilliseconds))
                    {
                        clock.Stop();
                        return Report(GenerationStatus.Running);
                    }
                }
            }
            catch
            {
                Release();
                throw;
            }
            finally
            {
                advancing = false;
            }
        }

        /// <summary>Release a suspended search immediately, or cancel at the end of the current callback.</summary>
        public void CancelGeneration()
        {
            if (!IsGenerating)
                return;
            cancelRequested = true;
            if (advancing)
                return;
            Release();
            cancellationPending = true;
        }

        private GenerationStatus? StopReason()
        {
            if (cancelRequested || token?.IsCancellationRequested == true)
                return GenerationStatus.Cancelled;
            if (IsIterationsExceeded(IterationsCount))
                return GenerationStatus.IterationLimit;
            if (IsTimeExceeded(IterationsCount, clock.Elapsed))
                return GenerationStatus.TimeLimit;
            return null;
        }

        private GenerationStep<TOutputLayout> Report(GenerationStatus status, TOutputLayout layout = default)
            => new(status, IterationsCount, TimeTotal, layout);

        private GenerationStep<TOutputLayout> Finish(GenerationStatus status, TOutputLayout layout = default)
        {
            Release();
            return Report(status, layout);
        }

        private void Release()
        {
            var iterator = search;
            search = null;
            clock.Stop();
            if (token?.IsCancellationRequested == true)
                token = null;
            iterator?.Dispose();
        }

        public void InjectRandomGenerator(Random random)
        {
            ArgumentNullException.ThrowIfNull(random);
            if (IsGenerating)
                throw new InvalidOperationException("Cannot change the random generator during a run.");
            DoInjectRandomGenerator(random);
        }

        public void SetCancellationToken(CancellationToken? cancellationToken)
        {
            if (IsGenerating || (cancellationToken.HasValue && IsEarlyStoppingEnabled()))
                throw new InvalidOperationException("Set a token before starting a run with early stopping disabled.");
            token = cancellationToken;
        }

        public event Action<TOutputLayout> OnPerturbed;
        public event Action<TOutputLayout> OnPartialValid;
        public event Action<TOutputLayout> OnValid;
        public event EventHandler<SimulatedAnnealingEventArgs> OnSimulatedAnnealingEvent;

        protected bool HasPerturbed => OnPerturbed != null;
        protected bool HasPartialValid => OnPartialValid != null;
        protected bool HasValid => OnValid != null;
        protected void NotifyPerturbed() => IterationsCount++;
        protected void RaiseOnPerturbed(TOutputLayout layout) => OnPerturbed?.Invoke(layout);
        protected void RaiseOnPartialValid(TOutputLayout layout) => OnPartialValid?.Invoke(layout);
        protected void RaiseOnValid(TOutputLayout layout) => OnValid?.Invoke(layout);
        protected void RaiseOnSimulatedAnnealingEvent(object sender, SimulatedAnnealingEventArgs args)
            => OnSimulatedAnnealingEvent?.Invoke(sender, args);

        private protected abstract IEnumerable<SearchStep<TOutputLayout>> Search();
        protected abstract void DoInjectRandomGenerator(Random random);
        protected abstract void DoSetCancellationToken(CancellationToken? cancellationToken);
        protected abstract bool IsEarlyStoppingEnabled();
        protected abstract bool IsIterationsExceeded(int iterations);
        protected abstract bool IsTimeExceeded(int iterations, TimeSpan elapsed);
    }
}

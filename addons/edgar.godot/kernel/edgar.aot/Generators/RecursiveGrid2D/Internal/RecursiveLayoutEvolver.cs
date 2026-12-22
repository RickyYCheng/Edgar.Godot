using System;
using System.Collections.Generic;
using System.Threading;
using Edgar.Generators.Common;
using Edgar.Generators.Common.ChainDecomposition;
using Edgar.Generators.Common.Configurations;
using Edgar.Generators.Grid2D;
using Edgar.Generators.Grid2D.Internal;
using Edgar.Generators.Common.LayoutEvolvers;
using Edgar.Generators.Common.Layouts;
using Edgar.Common.Interfaces;

namespace Edgar.Generators.RecursiveGrid2D.Internal
{
    public class RecursiveLayoutEvolver<TRoom> :
        ILayoutEvolver<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, RoomNode<TRoom>>, IRandomInjectable,
        ICancellable
    {
        private readonly LevelDescriptionGrid2D<TRoom> levelDescription;
        private readonly ILevelDescription<RoomNode<TRoom>> levelDescriptionMapped;
        private readonly LevelGeometryData<RoomNode<TRoom>> geometryData;
        private readonly List<Cluster<RoomNode<TRoom>>> clusters;
        private readonly RoomTemplateInstanceGrid2D dummyRoomTemplateInstance;
        public event EventHandler<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>> OnPerturbed;
        public event EventHandler<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>> OnValid;

        private Random random;
        private CancellationToken? cancellationToken;

        public RecursiveLayoutEvolver(LevelDescriptionGrid2D<TRoom> levelDescription,
            ILevelDescription<RoomNode<TRoom>> levelDescriptionMapped, LevelGeometryData<RoomNode<TRoom>> geometryData,
            List<Cluster<RoomNode<TRoom>>> clusters, RoomTemplateInstanceGrid2D dummyRoomTemplateInstance)
        {
            this.levelDescription = levelDescription;
            this.levelDescriptionMapped = levelDescriptionMapped;
            this.geometryData = geometryData;
            this.clusters = clusters;
            this.dummyRoomTemplateInstance = dummyRoomTemplateInstance;
        }

        public IEnumerable<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>> Evolve(
            Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>> initialLayout,
            Chain<RoomNode<TRoom>> chain,
            int count)
        {
            foreach (var step in Search(initialLayout, chain))
                if (step.HasLayout)
                    yield return step.Layout;
        }

        IEnumerable<SearchStep<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>>>
            ILayoutEvolver<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, RoomNode<TRoom>>.Search(
                Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>> initialLayout, Chain<RoomNode<TRoom>> chain, int count)
            => Search(initialLayout, chain);

        private IEnumerable<SearchStep<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>>> Search(
            Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>> initialLayout, Chain<RoomNode<TRoom>> chain)
        {
            var initialLayoutCopy = initialLayout.SmartClone();
            var dummyLevelDescription = new LevelDescriptionGrid2D<RoomNode<TRoom>>();
            dummyLevelDescription.MinimumRoomDistance = levelDescription.MinimumRoomDistance;
            dummyLevelDescription.RoomTemplateRepeatModeDefault = levelDescription.RoomTemplateRepeatModeDefault;
            dummyLevelDescription.RoomTemplateRepeatModeOverride = levelDescription.RoomTemplateRepeatModeOverride;

            var generator = new InnerGenerator<TRoom>(levelDescriptionMapped, dummyLevelDescription, chain.Nodes,
                initialLayoutCopy, geometryData, clusters[chain.Number], dummyRoomTemplateInstance,
                new GraphBasedGeneratorConfiguration<RoomNode<TRoom>>()
                {



                    EarlyStopIfTimeExceeded = TimeSpan.FromSeconds(3.5d),
                });
            generator.InjectRandomGenerator(random);

            OnPerturbed?.Invoke(this, initialLayoutCopy);
            yield return SearchStep<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>>.Iteration;
            if (cancellationToken?.IsCancellationRequested == true)
                yield break;

            generator.BeginGeneration();
            try
            {
                while (cancellationToken?.IsCancellationRequested != true)
                {
                    // Preserve the outer cluster count but charge inner work to the slice.
                    var before = generator.IterationsCount;
                    var step = generator.Step(1, 1);
                    if (step.Done)
                    {
                        if (step.Status == GenerationStatus.Success)
                        {
                            if (chain.Number + 1 == clusters.Count)
                                OnValid?.Invoke(this, step.Layout);
                            yield return SearchStep<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>>.Candidate(step.Layout);
                            OnPerturbed?.Invoke(this, initialLayoutCopy);
                            yield return SearchStep<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>>.Iteration;
                        }
                        yield break;
                    }
                    yield return step.Iterations > before
                        ? SearchStep<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>>.Iteration
                        : default;
                }
            }
            finally
            {
                generator.CancelGeneration();
            }
        }

        public void InjectRandomGenerator(Random random)
        {
            this.random = random;
        }

        public void SetCancellationToken(CancellationToken? cancellationToken)
        {
            this.cancellationToken = cancellationToken;
        }
    }
}

using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using Edgar.Geometry;
using Edgar.Generators.Common;
using Edgar.Generators.Common.ChainDecomposition;
using Edgar.Generators.Common.Configurations;
using Edgar.Generators.Common.Doors;
using Edgar.Generators.Common.GeneratorPlanners;
using Edgar.Generators.Common.LayoutEvolvers.SimulatedAnnealing;
using Edgar.Generators.Common.LayoutGenerators;
using Edgar.Generators.Grid2D;
using Edgar.Generators.Grid2D.Internal;
using Edgar.Generators.RecursiveGrid2D.Internal;
using Edgar.Algorithms.Algorithms.Common;
using Edgar.Algorithms.Algorithms.Polygons;
using Edgar.Common.Interfaces;

using ConfigurationSpacesGenerator = Edgar.Generators.Grid2D.Internal.ConfigurationSpacesGenerator;

namespace Edgar.Generators.RecursiveGrid2D
{
    public class RecursiveGraphBasedGeneratorGrid2D<TRoom> : GraphBasedGeneratorGrid2DBase<LayoutGrid2D<TRoom>>
    {
        private readonly LevelDescriptionMapping<TRoom> levelDescriptionMapped;
        private readonly LevelDescriptionGrid2D<TRoom> levelDescription;
        private readonly GraphBasedGeneratorConfiguration<TRoom> configuration;

        private ChainBasedGenerator<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, LayoutGrid2D<TRoom>,
            RoomNode<TRoom>> generator;
        private GeneratorPlanner<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, RoomNode<TRoom>>
            generatorPlanner;
        private RecursiveLayoutEvolver<TRoom> layoutEvolver;
        private BasicLayoutConverterGrid2D<TRoom, ConfigurationGrid2D<TRoom, EnergyData>> layoutConverter;
        private ConfigurationSpacesGrid2D<ConfigurationGrid2D<TRoom, EnergyData>, RoomNode<TRoom>>
            configurationSpaces;

        public RecursiveGraphBasedGeneratorGrid2D(LevelDescriptionGrid2D<TRoom> levelDescription,
            GraphBasedGeneratorConfiguration<TRoom> configuration = null)
        {
            GraphBasedGeneratorGrid2DUtils.ValidateLevel(levelDescription);
            this.levelDescription = levelDescription;
            this.levelDescriptionMapped = new LevelDescriptionMapping<TRoom>(levelDescription);
            this.configuration = configuration ?? new GraphBasedGeneratorConfiguration<TRoom>();
            SetupGenerator();
        }

        protected override void DoInjectRandomGenerator(Random random)
        {
            generator.InjectRandomGenerator(random);
        }

        protected override void DoSetCancellationToken(CancellationToken? cancellationToken)
        {
            generator.SetCancellationToken(cancellationToken);
        }

        private protected override IEnumerable<SearchStep<LayoutGrid2D<TRoom>>> Search()
        {
            foreach (var step in generator.Search())
            {
                if (step.HasLayout && HasValid)
                    RaiseOnValid(step.Layout.Snapshot());
                yield return step;
            }
        }

        private void SetupGenerator()
        {
            // Dummy room template for corridors
            var dummyRoomTemplate =
                new RoomTemplateGrid2D(PolygonGrid2D.GetSquare(140), new SimpleDoorModeGrid2D(1, 20));

            var configurationSpacesGenerator = new ConfigurationSpacesGenerator(
                new PolygonOverlap(),
                DoorHandler.DefaultHandler,
                new OrthogonalLineIntersection(),
                new GridPolygonUtils());

            var geometryData = LevelGeometryData<RoomNode<TRoom>>.Create(
                levelDescriptionMapped,
                configurationSpacesGenerator.GetRoomTemplateInstances,
                new List<RoomTemplateGrid2D>() {dummyRoomTemplate}
            );

            var dummyRoomTemplateInstance = geometryData.RoomTemplateInstances[dummyRoomTemplate].Single();

            generatorPlanner =
                new GeneratorPlanner<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, RoomNode<TRoom>>(
                    configuration.SimulatedAnnealingMaxBranching);

            var isGraphDirected = geometryData.RoomTemplateInstances
                .Values
                .SelectMany(x => x)
                .SelectMany(x => x.DoorLines)
                .Any(x => x.Type != DoorType.Undirected);

            configurationSpaces =
                new ConfigurationSpacesGrid2D<ConfigurationGrid2D<TRoom, EnergyData>, RoomNode<TRoom>>(
                    levelDescriptionMapped, null, isGraphDirected);

            layoutConverter =
                new BasicLayoutConverterGrid2D<TRoom,
                    ConfigurationGrid2D<TRoom, EnergyData>>(levelDescription, configurationSpaces);

            var mapping = levelDescriptionMapped.GetMapping();
            var clusters = levelDescription
                .Clusters
                .Select(x => new Cluster<RoomNode<TRoom>>(x.Select(y => mapping[y]).ToList()))
                .ToList();
            var graph = levelDescriptionMapped.GetGraph();
            foreach (var edge in graph.Edges)
            {
                var cluster1 = clusters.First(x => x.Nodes.Contains(edge.From));
                var cluster2 = clusters.First(x => x.Nodes.Contains(edge.To));

                if (cluster1 != cluster2)
                {
                    cluster1.Edges.Add(new ClusterEdge<RoomNode<TRoom>>(edge.From, edge.To, cluster2));
                    cluster2.Edges.Add(new ClusterEdge<RoomNode<TRoom>>(edge.To, edge.From, cluster1));
                }
            }

            if (clusters.Count > 1 && clusters.Any(x => x.Edges.Count == 0))
            {
                throw new InvalidOperationException();
            }

            var i = 0;
            var chains = clusters.Select(x => new Chain<RoomNode<TRoom>>(x.Nodes, i++, false)).ToList();

            var initialLayout =
                new Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>(levelDescriptionMapped.GetGraph());
            layoutEvolver = new RecursiveLayoutEvolver<TRoom>(levelDescription, levelDescriptionMapped,
                geometryData, clusters, dummyRoomTemplateInstance);

            generator =
                new ChainBasedGenerator<Layout<TRoom, ConfigurationGrid2D<TRoom, EnergyData>>, LayoutGrid2D<TRoom>,
                    RoomNode<TRoom>>(initialLayout, generatorPlanner, chains, layoutEvolver, layoutConverter);

            generator.OnRandomInjected += InjectIntoComponents;
            generator.OnCancellationTokenInjected += PropagateCancellation;

            layoutEvolver.OnPerturbed += (_, layout) =>
            {
                NotifyPerturbed();
                if (HasPerturbed)
                    RaiseOnPerturbed(layoutConverter.Snapshot(layout, false));
            };
            layoutEvolver.OnValid += (_, layout) =>
            {
                if (HasPartialValid)
                    RaiseOnPartialValid(layoutConverter.Snapshot(layout, true));
            };
        }

        private void InjectIntoComponents(Random random)
        {
            ((IRandomInjectable) layoutEvolver).InjectRandomGenerator(random);
            ((IRandomInjectable) layoutConverter).InjectRandomGenerator(random);
            ((IRandomInjectable) configurationSpaces).InjectRandomGenerator(random);
        }

        private void PropagateCancellation(CancellationToken token)
        {
            ((ICancellable) generatorPlanner).SetCancellationToken(token);
            ((ICancellable) layoutEvolver).SetCancellationToken(token);
        }

        protected override bool IsEarlyStoppingEnabled() =>
            configuration.EarlyStopIfIterationsExceeded.HasValue ||
            configuration.EarlyStopIfTimeExceeded.HasValue;

        protected override bool IsIterationsExceeded(int iterations) =>
            configuration.EarlyStopIfIterationsExceeded.HasValue &&
            iterations > configuration.EarlyStopIfIterationsExceeded;

        protected override bool IsTimeExceeded(int iterations, TimeSpan elapsed) =>
            configuration.EarlyStopIfTimeExceeded.HasValue && elapsed >= configuration.EarlyStopIfTimeExceeded;
    }
}

using System;
using System.Collections.Generic;
using System.Linq;
using Edgar.Generators.Common.RoomTemplates;
using Edgar.Graphs;

namespace Edgar.Generators.Common
{
    public abstract class LevelDescriptionBase<TRoom, TRoomDescription> : ILevelDescription<TRoom>
        where TRoomDescription : IRoomDescription
    {
        /// <summary>
        /// Name of the level description. Optional. Used mainly for debugging purposes.
        /// </summary>
        public string Name { get; set; }

        private readonly Dictionary<TRoom, TRoomDescription> roomDescriptions = [];

        private readonly List<(TRoom Room1, TRoom Room2)> passages = [];
        private readonly HashSet<(TRoom, TRoom)> connections = [];

        /// <summary>
        /// Adds a given room to the level description.
        /// </summary>
        public void AddRoom(TRoom room, TRoomDescription roomDescription)
        {
            if (roomDescription == null) throw new ArgumentNullException(nameof(roomDescription));

            if (roomDescriptions.ContainsKey(room))
            {
                throw new ArgumentException($"Map description already contains node {room}", nameof(room));
            }

            roomDescriptions.Add(room, roomDescription);
        }

        /// <summary>
        /// Adds a connection between given two rooms.
        /// </summary>
        public void AddConnection(TRoom room1, TRoom room2)
        {
            if (EqualityComparer<TRoom>.Default.Equals(room1, room2))
                throw new ArgumentException("A room cannot be connected to itself.");

            if (!roomDescriptions.ContainsKey(room1))
            {
                throw new ArgumentException($"Map description does not contain room {room1}", nameof(room1));
            }

            if (!roomDescriptions.ContainsKey(room2))
            {
                throw new ArgumentException($"Map description does not contain room {room2}", nameof(room2));
            }

            if (connections.Contains((room2, room1)) || !connections.Add((room1, room2)))
            {
                throw new ArgumentException("Map description already contains given connection");
            }

            passages.Add((room1, room2));
        }

        /// <summary>
        /// Gets the graph of rooms with all rooms (including corridor rooms)
        /// </summary>
        /// <returns></returns>
        protected IGraph<TRoom> GetGraph<TGraph>()
            where TGraph : IGraph<TRoom>, new()
        {
            var graph = new TGraph();

            foreach (var room in roomDescriptions.Keys)
            {
                graph.AddVertex(room);
            }

            foreach (var passage in passages)
            {
                graph.AddEdge(passage.Room1, passage.Room2);
            }

            CheckIfValid(graph);

            return graph;
        }

        protected IGraph<TRoom> GetGraphWithoutCorridors<TGraph>(bool isDirected) where TGraph : IGraph<TRoom>, new()
        {
            var graph = GetGraph<TGraph>();
            var stageOneGraph = new TGraph();

            foreach (var room in graph.Vertices)
            {
                if (!roomDescriptions[room].IsCorridor)
                {
                    stageOneGraph.AddVertex(room);
                }
            }

            foreach (var room in graph.Vertices)
            {
                var roomDescription = roomDescriptions[room];

                if (roomDescription.IsCorridor)
                {
                    var neighbors = graph.GetNeighbors(room).ToList();

                    if (isDirected)
                    {
                        if (graph.HasEdge(neighbors[0], room) && graph.HasEdge(room, neighbors[1]))
                        {
                            stageOneGraph.AddEdge(neighbors[0], neighbors[1]);
                        }
                        else if (graph.HasEdge(neighbors[1], room) && graph.HasEdge(room, neighbors[0]))
                        {
                            stageOneGraph.AddEdge(neighbors[1], neighbors[0]);
                        }
                        else
                        {
                            throw new ArgumentException(
                                $"The orientation of edges between rooms {room}, {neighbors[0]} and {neighbors[1]} is incorrect. The orientation must be either Room1 -> Corridor -> Room2 or Room2 -> Corridor -> Room1. The orientation of edges is only relevant");
                        }
                    }
                    else
                    {
                        stageOneGraph.AddEdge(neighbors[0], neighbors[1]);
                    }
                }
            }

            foreach (var edge in graph.Edges)
            {
                var roomDescription1 = roomDescriptions[edge.From];
                var roomDescription2 = roomDescriptions[edge.To];

                if (!roomDescription1.IsCorridor && !roomDescription2.IsCorridor)
                {
                    stageOneGraph.AddEdge(edge.From, edge.To);
                }
            }

            return stageOneGraph;
        }

        public IGraph<TRoom> GetGraph()
        {
            return GetGraph(false, false);
        }

        public IGraph<TRoom> GetGraphWithoutCorridors()
        {
            return GetGraph(true, false);
        }

        public IGraph<TRoom> GetGraph(bool withoutCorridors, bool directed)
        {
            if (withoutCorridors)
            {
                if (directed)
                {
                    return GetGraphWithoutCorridors<BagOfEdgesGraph<TRoom>>(true);
                }
                else
                {
                    return GetGraphWithoutCorridors<UndirectedAdjacencyListGraph<TRoom>>(false);
                }
            }
            else
            {
                if (directed)
                {
                    return GetGraph<BagOfEdgesGraph<TRoom>>();
                }
                else
                {
                    return GetGraph<UndirectedAdjacencyListGraph<TRoom>>();
                }
            }
        }

        IRoomDescription ILevelDescription<TRoom>.GetRoomDescription(TRoom room)
        {
            return GetRoomDescription(room);
        }

        /// <summary>
        /// Get room description of a given room.
        /// </summary>
        /// <param name="room"></param>
        /// <returns></returns>
        public TRoomDescription GetRoomDescription(TRoom room)
        {
            return roomDescriptions[room];
        }

        private void CheckIfValid(IGraph<TRoom> graph)
        {
            foreach (var room in graph.Vertices)
            {
                var roomDescription = roomDescriptions[room];

                if (roomDescription.IsCorridor)
                {
                    var neighbors = graph.GetNeighbors(room).ToList();

                    if (neighbors.Count != 2)
                    {
                        throw new ArgumentException(
                            $"Each corridor must have exactly 2 neighbors but room {room} has {neighbors.Count} neighbors");
                    }

                    foreach (var neighbor in neighbors)
                    {
                        var neighborRoomDescription = roomDescriptions[neighbor];

                        if (neighborRoomDescription.IsCorridor)
                        {
                            throw new ArgumentException(
                                $"Each corridor must be connected only to basic rooms but room {room} is connected to room {neighbor} which is a corridors");
                        }
                    }
                }
            }
        }
    }
}

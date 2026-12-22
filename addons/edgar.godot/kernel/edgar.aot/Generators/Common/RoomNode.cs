namespace Edgar.Generators.Common
{
    public interface IRoomNode
    {
        int Id { get; }
    }

    public class RoomNode<TRoom> : IRoomNode
    {
        public TRoom Room { get; }

        public int Id { get; }

        public RoomNode(int id, TRoom room)
        {
            Id = id;
            Room = room;
        }

        public override string ToString()
        {
            return $"{Id}: {Room}";
        }
    }
}

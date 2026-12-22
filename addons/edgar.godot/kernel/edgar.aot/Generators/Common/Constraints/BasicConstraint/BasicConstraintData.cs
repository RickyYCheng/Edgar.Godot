namespace Edgar.Generators.Common.Constraints.BasicConstraint
{
    // TODO: should this be a struct or a class?
    public struct BasicConstraintData
    {
        /// <summary>
        /// Overlap area of the node.
        /// </summary>
        public long Overlap { get; set; }

        /// <summary>
        /// How far is the node from a valid position.
        /// </summary>
        public long MoveDistance { get; set; }
    }
}

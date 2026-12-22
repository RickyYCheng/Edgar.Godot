using System.Collections.Generic;
using Edgar.Generators.Common.ChainDecomposition;
using Edgar.Generators.Common.LayoutEvolvers;

namespace Edgar.Generators.Common.GeneratorPlanners
{
    /// <summary>
    /// Represents types that can generate a complete level from an initial layout and a set of chains.
    /// </summary>
    public interface IGeneratorPlanner<TLayout, TNode>
    {
        TLayout Generate(TLayout initialLayout, List<Chain<TNode>> chains,
            ILayoutEvolver<TLayout, TNode> layoutEvolver);

        internal IEnumerable<SearchStep<TLayout>> Search(TLayout initialLayout, List<Chain<TNode>> chains,
            ILayoutEvolver<TLayout, TNode> layoutEvolver)
        {
            var result = Generate(initialLayout, chains, layoutEvolver);
            if (result is not null)
                yield return SearchStep<TLayout>.Candidate(result);
        }
    }
}

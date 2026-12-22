using System;
using System.Collections.Generic;

namespace Edgar.Generators.Common.ConfigurationSpaces
{
    public interface IConfigurationSpace<TPosition>
    {
        TPosition GetRandomPosition(Random random);

        IEnumerable<TPosition> ShuffleAndSamplePositions(int maxPointsPerLine, Random random);
    }
}
using System;
using System.Collections.Generic;
using Edgar.Geometry;
using Edgar.Generators.Common.Doors;

namespace Edgar.Generators.Grid2D.Internal
{
    public class ConfigurationSpace
    {
        public List<OrthogonalLineGrid2D> Lines;

        public List<Tuple<OrthogonalLineGrid2D, DoorLine>> ReverseDoors;
    }
}

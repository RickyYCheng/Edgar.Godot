using Edgar.Generators.Common.LayoutConverters;

namespace Edgar.Generators.RecursiveGrid2D.Internal
{
    public class IdentityLayoutConverter<TLayout> : ILayoutConverter<TLayout, TLayout>
    {
        public TLayout Convert(TLayout layout, bool addDoors)
        {
            return layout;
        }
    }
}
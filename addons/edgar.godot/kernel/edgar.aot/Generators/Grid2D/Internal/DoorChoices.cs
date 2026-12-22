// SPDX-FileCopyrightText: 2026 RickyYCheng
// SPDX-License-Identifier: MIT

using System;
using System.Collections.Generic;
using System.Linq;
using Edgar.Geometry;

namespace Edgar.Generators.Grid2D.Internal;

// Keep ranges instead of enumerating every point on a long wall.
internal readonly record struct DoorChoice(DoorLineGrid2D Entry, DoorLineGrid2D Exit, int Low, int High)
{
    public static List<DoorChoice> Available(ConfigurationSpaceGrid2D space, Vector2Int delta, bool reverse)
    {
        var result = new List<DoorChoice>();
        if (space.ReverseDoors == null || !space.Lines.Any(line => line.Contains(delta) >= 0))
            return result;
        foreach (var source in space.ReverseDoors)
        {
            var index = source.ConfigurationSpaceLine.Contains(delta);
            if (index < 0)
                continue;
            var entry = reverse ? source.OtherDoorLine : source.DoorLine;
            var exit = reverse ? source.DoorLine : source.OtherDoorLine;
            result.Add(new(entry, exit, Math.Max(0, index - exit.Line.Length), Math.Min(index, entry.Line.Length)));
        }
        return result;
    }

    // Both ends must use different door runs. For point doors, coincident
    // corners on adjacent walls also count as a single opening.
    public static IEnumerable<DoorChoice> WithExit(List<DoorChoice> entries, List<DoorChoice> exits)
    {
        foreach (var current in entries)
        {
            var unrestricted = false;
            Vector2Int? blocked = null;
            foreach (var other in exits)
            {
                if (current.Entry.Equals(other.Entry))
                    continue;
                if (current.Entry.Length != 0 || other.Entry.Length != 0 || other.Low != other.High)
                {
                    unrestricted = true;
                    break;
                }
                var point = other.Entry.Line.GetNthPoint(other.Low);
                if (blocked.HasValue && !point.Equals(blocked.Value))
                {
                    unrestricted = true;
                    break;
                }
                blocked = point;
            }

            if (unrestricted)
                yield return current;
            else if (blocked.HasValue)
            {
                var cut = current.Entry.Line.Contains(blocked.Value);
                if (cut < current.Low || cut > current.High)
                    yield return current;
                else
                {
                    if (cut > current.Low)
                        yield return current with { High = cut - 1 };
                    if (cut < current.High)
                        yield return current with { Low = cut + 1 };
                }
            }
        }
    }

    public static DoorChoice Choose(IEnumerable<DoorChoice> choices, Random random, bool reverse)
    {
        long count = 0;
        var selected = default(DoorChoice);
        foreach (var choice in choices)
        {
            count += (long)choice.High - choice.Low + 1;
            var index = count <= int.MaxValue ? random.Next((int)count) : random.NextInt64(count);
            if (index <= choice.High - choice.Low)
            {
                var start = reverse ? choice.High - (int)index : choice.Low + (int)index;
                selected = choice with { Low = start, High = start };
            }
        }
        return count > 0 ? selected : throw new InvalidOperationException("Cannot reconstruct a legal door pair.");
    }
}

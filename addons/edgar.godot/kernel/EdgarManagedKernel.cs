// SPDX-FileCopyrightText: 2026 RickyYCheng
// SPDX-License-Identifier: MIT

using Edgar.Generators.Common;
using Godot;

[Tool, GlobalClass]
public partial class EdgarManagedKernel : RefCounted
{
    internal static RoomTemplateRepeatMode? FromInt(int? value)
        => value switch
        {
            0 => RoomTemplateRepeatMode.AllowRepeat,
            1 => RoomTemplateRepeatMode.NoImmediate,
            2 => RoomTemplateRepeatMode.NoRepeat,
            null or -1 => null,
            _ => throw new System.ArgumentOutOfRangeException(nameof(value))
        };
}

// Use the engine stream for every draw made by the standalone System.Random-based solver.
internal sealed class GodotRandom : System.Random
{
    private readonly RandomNumberGenerator _rng = new();

    internal void Reset(int seed) => _rng.Seed = unchecked((ulong)(long)seed);

    public override double NextDouble() => _rng.Randf();
    public override int Next() => Next(int.MaxValue);

    public override int Next(int maxValue)
    {
        System.ArgumentOutOfRangeException.ThrowIfNegative(maxValue);
        return maxValue <= 1 ? 0 : _rng.RandiRange(0, maxValue - 1);
    }

    public override int Next(int minValue, int maxValue)
    {
        System.ArgumentOutOfRangeException.ThrowIfLessThan(maxValue, minValue);
        return (int)(minValue + NextInt64((long)maxValue - minValue));
    }

    public override long NextInt64(long maxValue)
    {
        System.ArgumentOutOfRangeException.ThrowIfNegative(maxValue);
        if (maxValue <= 1)
            return 0;
        if (maxValue <= 1L << 31)
            return _rng.RandiRange(0, (int)(maxValue - 1));

        // Large spaces may span multiple signed 32-bit walls. Keep the same
        // rejection sampling order as the other kernels without modulo bias.
        var block = (maxValue - 1) >> 32;
        while (true)
        {
            long value = _rng.Randi();
            if (block != 0)
                value |= NextInt64(block + 1) << 32;
            if (value < maxValue)
                return value;
        }
    }
}

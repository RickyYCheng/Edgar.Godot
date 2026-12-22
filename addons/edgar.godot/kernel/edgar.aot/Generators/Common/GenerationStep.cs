// SPDX-FileCopyrightText: 2026 RickyYCheng
// SPDX-License-Identifier: MIT

namespace Edgar.Generators.Common;

public enum GenerationStatus
{
    Idle,
    Running,
    Success,
    Cancelled,
    IterationLimit,
    TimeLimit,
    NoSolution,
    InvalidBudget,
}

/// <summary>Only a successful final step contains a layout. Time excludes pauses between calls.</summary>
public readonly record struct GenerationStep<TLayout>(
    GenerationStatus Status, int Iterations, long ElapsedMilliseconds, TLayout Layout)
{
    public bool Done => Status is not (GenerationStatus.Running or GenerationStatus.InvalidBudget);
}

// A checkpoint may represent an expensive placement without a perturbation.
// Only a candidate can be passed to the next chain or the output converter.
internal readonly record struct SearchStep<TLayout>(bool HasLayout, TLayout Layout, bool CountsIteration)
{
    internal static SearchStep<TLayout> Candidate(TLayout layout) => new(true, layout, false);
    internal static SearchStep<TLayout> Iteration => new(false, default, true);
}

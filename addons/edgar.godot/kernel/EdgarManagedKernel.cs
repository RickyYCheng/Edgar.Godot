// SPDX-FileCopyrightText: 2026 RickyYCheng
// SPDX-License-Identifier: MIT

using Edgar.GraphBasedGenerator.Common;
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

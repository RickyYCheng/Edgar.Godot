# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends MultiplayerSynchronizer
## Reliable, on-change properties configured in the Replication dock. A new
## reader receives the current round, including values that haven't changed.

var map_seed := 0
var generation := 0
var layout_stamp := 0
var host_cell := Vector2i.ZERO
var guest_cell := Vector2i.ZERO
var keys := 0
var won := false
var timing := 0
## A denied move also advances this counter. An unrelated update cannot
## acknowledge an input, even if both players move on the same frame.
var moves_processed := 0

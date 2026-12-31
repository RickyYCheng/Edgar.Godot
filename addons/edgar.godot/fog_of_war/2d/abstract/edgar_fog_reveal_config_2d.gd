# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
@abstract
class_name EdgarFogRevealConfig2D
extends Resource
## Shared settings for one kind of fog reveal. Emit changed after editing a
## setting so each observer can replace its own runtime without moving.

## Return a fresh instance for each observer. Keep mutable state on that instance.
@abstract func create_reveal() -> EdgarFogReveal2D


## Opt in to the view's wall layer or custom blocker query.
func uses_blockers() -> bool:
	return false

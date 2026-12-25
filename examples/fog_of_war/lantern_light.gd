# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends "../shared/network/coop.gd"
## World and minimap use the same exploration history at different resolutions.

func _statistics() -> String:
	return "SIGHT  %d" % fog.vision_radius

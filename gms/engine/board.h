// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.

// HUDBOARD: the Tab scoreboard's facts on the match host (gms/core/stats/board.h has the rules): once a second every
// player's team, role, distance to the lanes, total vim, streaks and a Tactician's harass vim, read under SEH, then
// reportGMSUpdate's board (hostctl), which dgserver forwards as hud.board. [host] hud_board (1): 0 sends nothing, and
// the scoreboard leaves those lines out.
#pragma once

namespace board {

// match.cpp EverySecond while the match runs (not after its end), the server simulator bound.
void EverySecond(void* sim, double matchSeconds);

}  // namespace board

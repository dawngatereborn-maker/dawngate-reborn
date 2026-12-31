// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.

// HUDBOARD: gms/core/stats/board.h, the Tab scoreboard's lanes, vim and bounties.
#include <array>

#include "core/stats/board.h"
#include "tests/check.h"

using namespace gms::stats;

namespace {
using Seen = std::array<BoardSeen, kBoardSeats>;

// two in the top lane, two in the bottom lane, a Hunter, on both teams; player i holds 1000 + i vim
Seen FiveOnFive() {
  Seen s;
  for (int i = 0; i < kBoardSeats; ++i) {
    BoardSeen& p = s[static_cast<std::size_t>(i)];
    const int k = i % 5;
    p.present = p.alive = true;
    p.user = 100 + i;
    p.team = 1 + i / 5;
    p.role = k == 4 ? kBoardRoleHunter : k == 1 ? kBoardRoleTactician : 0;
    p.top = k < 2 ? 5.f : 200.f;
    p.bottom = k < 2 ? 200.f : 5.f;
    p.vim = 1000.0 + i;
    p.harass = 40.4;
  }
  return s;
}

void Run(BoardBook& b, const Seen& s, int from, int to) {
  for (int t = from; t <= to; ++t) b.Second(t, s);
}

bool Is(const BoardPair& p, std::int64_t blue, std::int64_t red) { return p.known && p.blue == blue && p.red == red; }
}  // namespace

GMS_TEST(Board_LanesVimBounty) {
  {  // the lanes come once, and only from the time the players had to walk there
    BoardBook b;
    const Seen s = FiveOnFive();
    Run(b, s, 0, 149);
    CHECK(b.Facts().vim.known && b.Facts().vim.blue == 5010 && b.Facts().vim.red == 5035);
    CHECK_EQ(b.Facts().seats[0].lane, kLaneNone);
    CHECK_EQ(b.Facts().seats[4].lane, kLaneHunter);
    CHECK(!b.Facts().lanes[0].known && !b.Facts().lanes[2].known);
    Run(b, s, 150, 150);
    CHECK_EQ(b.Facts().seats[1].lane, kLaneTop);
    CHECK_EQ(b.Facts().seats[7].lane, kLaneBottom);
    CHECK(Is(b.Facts().lanes[0], 2001, 2011));
    CHECK(Is(b.Facts().lanes[2], 1004, 1009));
    CHECK_EQ(b.Facts().seats[1].harass, 40);
    CHECK_EQ(b.Facts().seats[0].harass, 0);  // Tacticians only
    Seen moved = s;
    moved[0].top = 200.f, moved[0].bottom = 5.f;
    Run(b, moved, 151, 900);
    CHECK_EQ(b.Facts().seats[0].lane, kLaneTop);  // a later rotation changes nothing
  }
  {  // the base, close to both lanes, and the dead say nothing; whoever was never in a lane keeps the board as it is
    BoardBook b;
    Seen s = FiveOnFive();
    s[0].bottom = 20.f;
    s[2].alive = false;
    Run(b, s, 0, 900);
    CHECK_EQ(b.Facts().seats[0].lane, kLaneNone);
    CHECK_EQ(b.Facts().seats[2].lane, kLaneNone);
    CHECK_EQ(b.Facts().seats[3].lane, kLaneBottom);
    CHECK(!b.Facts().lanes[0].known && !b.Facts().lanes[1].known);
  }
  {  // one player away from the game: only their lane has no number, and not before five minutes
    BoardBook b;
    Seen s = FiveOnFive();
    s[0].top = s[0].bottom = 200.f;
    Run(b, s, 0, 299);
    CHECK(!b.Facts().lanes[0].known && !b.Facts().lanes[1].known && !b.Facts().lanes[2].known);
    Run(b, s, 300, 400);
    CHECK_EQ(b.Facts().seats[0].lane, kLaneNone);
    CHECK(!b.Facts().lanes[0].known && Is(b.Facts().lanes[1], 2005, 2015) && Is(b.Facts().lanes[2], 1004, 1009));
    s[0].bottom = 5.f;  // passing through says nothing
    Run(b, s, 401, 420);
    CHECK_EQ(b.Facts().seats[0].lane, kLaneNone);
    s[0].top = 5.f, s[0].bottom = 200.f;  // back, and in the top lane
    Run(b, s, 421, 480);
    CHECK_EQ(b.Facts().seats[0].lane, kLaneTop);
    CHECK(Is(b.Facts().lanes[0], 2001, 2011));
  }
  {  // someone who kept changing lanes: the one they stood in most, at five minutes
    BoardBook b;
    Seen s = FiveOnFive();
    for (int t = 0; t <= 300; ++t) {
      const bool top = t % 21 < 11;
      s[0].top = top ? 5.f : 200.f;
      s[0].bottom = top ? 200.f : 5.f;
      b.Second(t, s);
      if (t == 299) CHECK_EQ(b.Facts().seats[0].lane, kLaneNone);
    }
    CHECK_EQ(b.Facts().seats[0].lane, kLaneTop);
  }
  {  // uneven sides: no number for that lane
    BoardBook b;
    Seen s = FiveOnFive();
    s[9].role = 0;
    s[9].top = 5.f, s[9].bottom = 200.f;
    Run(b, s, 0, 200);
    CHECK(!b.Facts().lanes[0].known && b.Facts().lanes[1].known && !b.Facts().lanes[2].known);
  }
  {  // a level with one lane, spectators (team 0) and empty seats
    BoardBook b;
    Seen s;
    b.Second(1, s);
    CHECK(!b.Facts().vim.known && b.Facts().seats.empty());
    s[0].present = s[0].alive = s[1].present = true;
    s[0].team = 1;
    s[0].top = 3.f;
    s[0].bottom = -1.f;
    s[0].streak = 4;
    Run(b, s, 0, 400);
    CHECK_EQ(b.Facts().seats.size(), std::size_t{1});
    CHECK_EQ(b.Facts().seats[0].lane, kLaneNone);
    CHECK_EQ(b.Facts().seats[0].streak, 4);
  }
}

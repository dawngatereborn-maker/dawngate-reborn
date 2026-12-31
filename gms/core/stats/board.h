// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.

// HUDBOARD: the Tab scoreboard's facts that only the match host knows, engine-free (engine/board.cpp feeds it once a
// second; reportGMSUpdate's board carries it, dgserver forwards it to the HUD as hud.board):
//   - each player's lane, so that lane opponents stand side by side: a Hunter by role, anyone else by where they stood
//     in the first minutes. Only time close to one lane and well away from the other counts (the base and the middle of
//     the map don't);
//   - both teams' total vim, and each lane's, given only when as many players of both teams hold that lane;
//   - per player the kills since the last death and the deaths since the last kill (the bounty), and a Tactician's
//     harass vim. No player's own total vim is reported.
#pragma once

#include <array>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdlib>
#include <vector>

namespace gms::stats {

constexpr int kBoardSeats = 10;
constexpr int kLaneNone = 0, kLaneTop = 1, kLaneBottom = 2, kLaneHunter = 3;
constexpr int kBoardRoleTactician = 1, kBoardRoleHunter = 2;  // mRole

constexpr double kLaneFrom = 60.0;    // the first wave leaves the base
constexpr double kLaneSettle = 150.0; // from here on a clear lane counts
constexpr double kLaneUntil = 300.0;  // and at this time the lane they stood in most; who comes later needs a clear lane
constexpr int kLaneClear = 30;        // seconds in one lane that make it clear
constexpr int kLaneLeast = 5;         // fewer say nothing
constexpr float kLaneNear = 25.f;     // units from the lane's path
constexpr float kLaneApart = 50.f;    // units farther from the other lane

// One player in one second of the match.
struct BoardSeen {
  bool present = false;
  std::int64_t user = 0;
  std::uint32_t noun = 0;  // the Shaper's Noun asset id
  int team = 0;  // 1 blue, 2 red
  int role = -1;
  bool alive = false;
  float top = 0.f, bottom = 0.f;  // distance from each lane's path; negative = the level has no such lane
  double vim = 0.0;
  unsigned streak = 0, dry = 0;
  double harass = 0.0;
};

struct BoardSeat {
  std::int64_t user = 0;
  std::uint32_t noun = 0;
  int team = 0, lane = kLaneNone, streak = 0, dry = 0;
  std::int64_t harass = 0;
};

struct BoardPair {
  bool known = false;
  std::int64_t blue = 0, red = 0;
};

struct BoardFacts {
  BoardPair vim;
  std::array<BoardPair, 3> lanes;  // top, bottom, hunters
  std::vector<BoardSeat> seats;
};

class BoardBook {
 public:
  // Once a second, at `t` seconds of the match.
  void Second(double t, const std::array<BoardSeen, kBoardSeats>& seen) {
    for (int i = 0; i < kBoardSeats; ++i) {
      const BoardSeen& s = seen[static_cast<std::size_t>(i)];
      Lane& l = lanes_[static_cast<std::size_t>(i)];
      if (!s.present || (s.team != 1 && s.team != 2)) continue;
      if (s.role == kBoardRoleHunter) {
        l.lane = kLaneHunter;
        continue;
      }
      if (l.lane == kLaneHunter) l.lane = kLaneNone;  // the role changed before the start
      if (l.lane != kLaneNone || t < kLaneFrom) continue;
      if (s.alive && s.top >= 0.f && s.bottom >= 0.f) {
        if (s.top <= kLaneNear && s.bottom - s.top >= kLaneApart) ++l.top;
        if (s.bottom <= kLaneNear && s.top - s.bottom >= kLaneApart) ++l.bottom;
      }
      const int lead = l.top - l.bottom, most = lead > 0 ? l.top : l.bottom;
      const bool closing = t >= kLaneUntil && !l.asked;
      l.asked = t >= kLaneUntil;
      if ((t >= kLaneSettle && std::abs(lead) >= kLaneClear) || (closing && lead != 0 && most >= kLaneLeast))
        l.lane = lead > 0 ? kLaneTop : kLaneBottom;
    }
    Gather(t, seen);
  }

  const BoardFacts& Facts() const { return facts_; }
  int LaneOf(int seat) const { return lanes_[static_cast<std::size_t>(seat)].lane; }

 private:
  struct Lane {
    int top = 0, bottom = 0;  // seconds
    int lane = kLaneNone;     // once known it stays
    bool asked = false;       // kLaneUntil was looked at
  };

  void Gather(double t, const std::array<BoardSeen, kBoardSeats>& seen) {
    BoardFacts f;
    double team[3] = {}, lane[3][3] = {};
    int count[3][3] = {};
    bool all = true;
    for (int i = 0; i < kBoardSeats; ++i) {
      const BoardSeen& s = seen[static_cast<std::size_t>(i)];
      if (!s.present || (s.team != 1 && s.team != 2)) continue;
      const int at = lanes_[static_cast<std::size_t>(i)].lane;
      team[s.team] += s.vim;
      if (at == kLaneNone) {
        all = false;
      } else {
        lane[at - 1][s.team] += s.vim;
        ++count[at - 1][s.team];
      }
      BoardSeat b;
      b.user = s.user;
      b.noun = s.noun;
      b.team = s.team;
      b.lane = at;
      b.streak = static_cast<int>(s.streak);
      b.dry = static_cast<int>(s.dry);
      b.harass = s.role == kBoardRoleTactician ? std::llround(s.harass) : 0;
      f.seats.push_back(b);
    }
    if (f.seats.empty()) {
      facts_ = f;
      return;
    }
    f.vim = {true, std::llround(team[1]), std::llround(team[2])};
    // a lane's numbers need as many players on both sides of it, and until kLaneUntil every player's lane: after that
    // somebody without one (away from the game) only takes the number of the lane that is short of a player
    for (int k = 0; k < 3; ++k)
      if ((all || t >= kLaneUntil) && count[k][1] > 0 && count[k][1] == count[k][2])
        f.lanes[static_cast<std::size_t>(k)] = {true, std::llround(lane[k][1]), std::llround(lane[k][2])};
    facts_ = f;
  }

  std::array<Lane, kBoardSeats> lanes_;
  BoardFacts facts_;
};

}  // namespace gms::stats

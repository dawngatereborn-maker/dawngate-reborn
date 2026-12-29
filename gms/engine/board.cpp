// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.

// The Tab scoreboard's facts on the match host; see board.h and gms/core/stats/board.h.
#include "board.h"

#include <windows.h>

#include <array>
#include <cstddef>
#include <cstdint>
#include <vector>

#include "core/stats/board.h"
#include "core/stats/gold.h"
#include "death.h"
#include "director.h"
#include "game.h"
#include "host/control.h"
#include "host/host.h"
#include "log.h"
#include "matchstats_gold.h"

using namespace game;
namespace st = gms::stats;
namespace ctl = dggms::control;

namespace board {
namespace {

int g_enabled = -1;  // [host] hud_board
unsigned g_exceptions;
st::BoardBook g_book;
int g_lane[st::kBoardSeats];  // as logged

DWORD SehNote(EXCEPTION_POINTERS* ep, const char* what) {
  if (++g_exceptions <= 20)
    Log("EXCEPTION in the scoreboard's facts (HUDBOARD) (%s): code %08lX at %08lX", what,
        ep->ExceptionRecord->ExceptionCode, reinterpret_cast<DWORD>(ep->ExceptionRecord->ExceptionAddress));
  return EXCEPTION_EXECUTE_HANDLER;
}

bool Enabled() {
  if (g_enabled < 0) {
    g_enabled = HostOptionInt("hud_board", 1) != 0 ? 1 : 0;
    Log("scoreboard facts (HUDBOARD): %s", g_enabled ? "on" : "off ([host] hud_board 0)");
  }
  return g_enabled == 1;
}

bool SehSeat(void* sim, int seat, st::BoardSeen* s, float* pos) {
  __try {
    void* p = GetPlayerByIndex(sim, static_cast<unsigned>(seat));
    if (!p) return false;
    s->present = true;
    s->user = static_cast<std::int64_t>(Field<unsigned long long>(p, player::kOnlineId));
    s->team = Field<unsigned char>(p, player::kTeam);
    s->role = Field<unsigned char>(p, player::kRole);
    s->vim = Field<float>(p, player::kTotalGold);
    void* asset = Field<void*>(p, player::kNounDef);
    s->noun = asset ? Field<std::uint32_t>(asset, noun::kId) : 0;
    const std::uint32_t creature = Field<std::uint32_t>(p, player::kCurrentCreature);
    void* o = creature ? GetObjectById(creature) : nullptr;
    if (!o) return true;
    void* c = Field<void*>(o, combatant::kOfObject);
    s->alive = c && Field<float>(c, combatant::kHitPoints) > 0.f;
    pos[0] = Field<float>(o, gobj::kPosition);
    pos[1] = Field<float>(o, gobj::kPosition + 4);
    return true;
  } __except (SehNote(GetExceptionInformation(), "a player")) {
    return false;
  }
}

std::vector<std::int64_t> Pair(const st::BoardPair& p) {
  return p.known ? std::vector<std::int64_t>{p.blue, p.red} : std::vector<std::int64_t>{};
}

}  // namespace

void EverySecond(void* sim, double t) {
  if (!sim || !Enabled()) return;
  std::array<st::BoardSeen, st::kBoardSeats> seen;
  const st::RoleLedger& ledger = matchstats::gold::Ledger();
  for (int i = 0; i < st::kBoardSeats; ++i) {
    st::BoardSeen& s = seen[static_cast<std::size_t>(i)];
    float pos[2] = {};
    if (!SehSeat(sim, i, &s, pos)) {
      s = st::BoardSeen();
      continue;
    }
    s.top = director::LaneDistance(st::kLaneTop, pos[0], pos[1]);
    s.bottom = director::LaneDistance(st::kLaneBottom, pos[0], pos[1]);
    death::Streaks(i, &s.streak, &s.dry);
    s.harass = ledger.TacticianRanged(i) + ledger.TacticianMelee(i);
  }
  g_book.Second(t, seen);
  const st::BoardFacts& f = g_book.Facts();
  if (f.seats.empty()) return;
  ctl::Board b;
  b.vim = Pair(f.vim);
  for (const st::BoardPair& l : f.lanes) b.lanes.push_back(Pair(l));
  for (const st::BoardSeat& s : f.seats) b.seats.push_back(ctl::BoardSeat{s.user, s.team, s.lane, s.streak, s.dry, s.harass, s.noun});
  hostctl::BoardFacts(b);
  for (int i = 0; i < st::kBoardSeats; ++i) {
    const int lane = g_book.LaneOf(i);
    if (lane == g_lane[i]) continue;
    g_lane[i] = lane;
    const st::BoardSeen& s = seen[static_cast<std::size_t>(i)];
    Log("scoreboard facts (HUDBOARD) at match %.0f s: seat %d (team %d, role %d): lane %d (1 top, 2 bottom, 3 hunter)", t,
        i, s.team, s.role, lane);
  }
}

}  // namespace board

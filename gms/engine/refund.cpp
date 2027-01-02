// REFUND1: the undo of a purchase in the base, on the server player: see refund.h.
#include "refund.h"

#include <windows.h>

#include <cstdio>
#include <cstring>
#include <string>

#include "core/protocol/commands.h"
#include "game.h"
#include "log.h"

using namespace game;
using gms::refund::Entry;
using gms::refund::Inventory;
using gms::refund::Plan;
using gms::refund::Slot;

namespace refund {
namespace {

bool g_enabled = true;
bool g_shop = false;  // G15: the Undo button
int g_logLimit = 400;
unsigned g_logged;
gms::refund::Ledger g_ledger;

struct Stats {
  unsigned recorded = 0, notUndoable = 0, undone = 0, failed = 0, stale = 0;
  unsigned clearedLeft = 0, clearedChanged = 0;
  unsigned handedBack = 0, handBackFailed = 0;  // kill counts given back to Might (HandBack)
  unsigned sales = 0, unsold = 0, clearedFight = 0;  // G15
};
Stats g_st;

// G15: a returned item's counts, due once its passives have started
constexpr unsigned long long kKeptDelayMs = 150;
struct Due {
  const gms::refund::KeptItem* item = nullptr;
  gms::refund::Kept kept;
  unsigned long long timerEnd = 0;  // Valor: its cooldown's end before the undo (sim ms)
  unsigned long long atMs = 0;
};
Due g_due[gms::refund::kMaxPlayers];

bool LogBudget() {
  ++g_logged;
  return g_logged <= static_cast<unsigned>(g_logLimit) || g_logged % 50 == 0;
}

DWORD SehNote(EXCEPTION_POINTERS* ep, const char* what) {
  Log("EXCEPTION in refund (%s): code %08lX at %08lX", what, ep->ExceptionRecord->ExceptionCode,
      reinterpret_cast<DWORD>(ep->ExceptionRecord->ExceptionAddress));
  return EXCEPTION_EXECUTE_HANDLER;
}

const char* SehName(const void* asset) {
  __try {
    const char* n = asset ? Field<const char*>(const_cast<void*>(asset), asset::kName) : nullptr;
    return n ? n : "?";
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return "?";
  }
}

void* SehAsset(std::uint32_t id) {
  __try {
    return id ? FindAssetById(id) : nullptr;
  } __except (SehNote(GetExceptionInformation(), "AssetCatalog_FindById")) {
    return nullptr;
  }
}

bool SehIsSpell(void* asset) {
  __try {
    return asset && ItemIsSpell(asset);
  } __except (SehNote(GetExceptionInformation(), "Item_IsSpell")) {
    return false;
  }
}

bool SehIsCheat(void* asset) {
  __try {
    void* data = asset ? Field<void*>(asset, asset::kData) : nullptr;
    return data && Field<std::uint8_t>(data, itemdata::kCheatItem) != 0;
  } __except (SehNote(GetExceptionInformation(), "Item_IsCheatItem")) {
    return true;  // unreadable: not undoable
  }
}

// "Advanced_Motion.Item x1 (path Basic_Time.Item)" or "empty"
std::string SlotText(const Slot& s) {
  if (!s.item) return "empty";
  char buf[200];
  std::snprintf(buf, sizeof buf, "%s x%d", SehName(SehAsset(s.item)), s.count);
  std::string t = buf;
  if (s.path[0] || s.path[1]) {
    t += " (path ";
    t += s.path[0] ? SehName(reinterpret_cast<const void*>(static_cast<std::uintptr_t>(s.path[0]))) : "-";
    if (s.path[1]) {
      t += ", ";
      t += SehName(reinterpret_cast<const void*>(static_cast<std::uintptr_t>(s.path[1])));
    }
    t += ")";
  }
  return t;
}

// The undo's engine steps (refund.h). False on an exception (the steps up to it stay done).
bool SehUndo(void* player, void* asset, unsigned slot, void* readd, bool writePath, const std::uint32_t* path,
             float refund, float* goldBefore, float* goldAfter) {
  __try {
    *goldBefore = Field<float>(player, player::kAvailableGold);
    SellItem(player, asset, slot);
    if (readd) PurchaseItem(player, readd, slot, 0);
    if (writePath) {
      char* it = static_cast<char*>(player) + player::kItems + slot * player::kItemSize;
      Field<std::uint32_t>(it, player::kItemPath) = path[0];
      Field<std::uint32_t>(it, player::kItemPath + 4) = path[1];
    }
    SetAvailableGold(player, *goldBefore + refund);
    *goldAfter = Field<float>(player, player::kAvailableGold);
    return true;
  } __except (SehNote(GetExceptionInformation(), "undo")) {
    return false;
  }
}

// G15: the undo of a sale (refund.h). False on an exception.
bool SehUnsell(void* player, void* asset, unsigned slot, const std::uint32_t* path, float gain, float* goldBefore,
               float* goldAfter) {
  __try {
    *goldBefore = Field<float>(player, player::kAvailableGold);
    PurchaseItem(player, asset, slot, 0);
    char* it = static_cast<char*>(player) + player::kItems + slot * player::kItemSize;
    if (Field<void*>(it, 0) == asset) {  // the item is back: only then its gold goes
      Field<std::uint32_t>(it, player::kItemPath) = path[0];
      Field<std::uint32_t>(it, player::kItemPath + 4) = path[1];
      SetAvailableGold(player, *goldBefore - gain);
    }
    *goldAfter = Field<float>(player, player::kAvailableGold);
    return true;
  } __except (SehNote(GetExceptionInformation(), "undo of a sale")) {
    return false;
  }
}

float SehGold(void* player) {
  __try {
    return Field<float>(player, player::kAvailableGold);
  } __except (SehNote(GetExceptionInformation(), "gold")) {
    return 0;
  }
}

// G15: an ability timer of the creature (nAbility.ResetAbilityTimer / IsTimerRunning: the container's second map,
// 0x009031A0: node {id, +8 start, +0x10 end in sim ms}). False: never set.
bool SehReadTimerEnd(void* object, std::uint32_t id, unsigned long long* end) {
  __try {
    char* c = object ? Field<char*>(object, obj::kAbilityData) : nullptr;
    if (!c) return false;
    char* map = c + container::kCooldowns2;
    const unsigned buckets = Field<unsigned>(map, container::kMapBucketCount);
    if (!buckets) return false;
    for (char* node = Field<char**>(map, container::kMapBuckets)[id % buckets]; node;
         node = Field<char*>(node, container::kCooldown2Next)) {
      if (Field<std::uint32_t>(node, 0) != id) continue;
      *end = Field<unsigned long long>(node, 0x10);
      return true;
    }
    return false;
  } __except (SehNote(GetExceptionInformation(), "timer read")) {
    return false;
  }
}

unsigned long long SehNowMs(void* sim) {
  __try {
    return GetTimeMs(sim);
  } __except (SehNote(GetExceptionInformation(), "time")) {
    return 0;
  }
}

// The seat of a player's creature; -1 for anything else.
int SehPlayerSeat(void* object) {
  __try {
    return object && Field<unsigned char>(object, gobj::kPlayerControlled)
               ? static_cast<int>(Field<unsigned char>(object, gobj::kPlayerIndex))
               : -1;
  } __except (SehNote(GetExceptionInformation(), "hit target")) {
    return -1;
  }
}

// Starts it again with the seconds it had left, as the script's ResetAbilityTimer(id, object, seconds, true).
bool SehSetTimer(void* object, std::uint32_t id, float seconds) {
  __try {
    char* c = object ? Field<char*>(object, obj::kAbilityData) : nullptr;
    if (!c) return false;
    ResetAbilityTimer(c, id, seconds, 1);
    return true;
  } __except (SehNote(GetExceptionInformation(), "timer reset")) {
    return false;
  }
}

// ---- the kill count's hand-back (gms::refund::HandBack) ------------------------------------------------------------

// The creature's live (not ending) modifier instance whose script is `script`: its id, and its stack count in *stacks.
// 0 if none.
std::uint32_t SehFindModifier(void* object, const char* script, int* stacks) {
  __try {
    char* c = object ? Field<char*>(object, obj::kAbilityData) : nullptr;
    if (!c) return 0;
    for (const std::uint32_t* p = Field<const std::uint32_t*>(c, container::kModifiersBegin);
         p && p != Field<const std::uint32_t*>(c, container::kModifiersEnd); ++p) {
      void* in = GetInstance(*p);
      const char* st = in ? Field<const char*>(in, inst::kStatic) : nullptr;
      const char* n = st ? *reinterpret_cast<const char* const*>(st) : nullptr;
      if (!n || std::strcmp(n, script) != 0 || Field<unsigned char>(in, inst::kEndPending)) continue;
      if (stacks) *stacks = Field<int>(in, inst::kStackCount);
      return *p;
    }
    return 0;
  } __except (SehNote(GetExceptionInformation(), "modifier scan")) {
    return 0;
  }
}

// <passive>[kHandBackKey] = the hand-back function, on the server's lua_State (once per passive and state). The body is
// the passive's own code for a count: Might's Deactivate (RequestModifier, SetStackCount) and its kill branch (the
// bonus attribute modifiers, kept in the private table as healthModRemoval / damageModRemoval).
const char kHandBackChunk[] =
    "local t = %s\n"
    "if type(t) ~= 'table' then return 'no table' end\n"
    "if t.killCountMod == nil or t.healthPerMinion == nil or t.powerPerMinion == nil then return 'not a kill counter' end\n"
    "t[%d] = function(p)\n"
    "  local v = %s\n"
    "  local n = p.dgsimHandBack\n"
    "  p.dgsimHandBack = nil\n"
    "  if n == nil or n <= 0 or p.myObjectID == nil then return false end\n"
    "  local params = nTable.CreateTable()\n"
    "  nTable.SetTableValue(params, 'duration', 0)\n"
    "  local id = nModifier.RequestModifier(p.myObjectID, p.myObjectID, v.killCountMod, p.snapshot, p.rank, kZeroVector, "
    "params)\n"
    "  nModifier.SetStackCount(id, n)\n"
    "  p.countModID = nModifier.GetFirstModifierByGUID(p.myObjectID, v.killCountMod)\n"
    "  p.currentStackCount = nModifier.GetStackCount(p.countModID)\n"
    "  p.bonusHealthToAdd = v.healthPerMinion * p.currentStackCount\n"
    "  p.maxHealth = nGameObject.GetMaxHitPoints(p.myObjectID)\n"
    "  p.currentHealth = nGameObject.GetHitPoints(p.myObjectID)\n"
    "  p.noHealing = p.currentHealth < p.maxHealth\n"
    "  if p.healthModRemoval ~= nil then\n"
    "    nAttribute.UpdateAttributeModifier(p.myObjectID, p.healthModRemoval, p.bonusHealthToAdd, p.noHealing)\n"
    "  elseif p.noHealing then\n"
    "    p.healthModRemoval = nAttribute.AddHealthModifierWithoutHealing(p.myObjectID, p.bonusHealthToAdd, "
    "nAttributeOp.kAdd)\n"
    "  else\n"
    "    p.healthModRemoval = nAttribute.AddAttributeModifier(p.myObjectID, nAttributeType.MaxHealth, "
    "p.bonusHealthToAdd, nAttributeOp.kAdd)\n"
    "  end\n"
    "  p.bonusPowerToAdd = v.powerPerMinion * p.currentStackCount\n"
    "  if p.damageModRemoval ~= nil then\n"
    "    nAttribute.UpdateAttributeModifier(p.myObjectID, p.damageModRemoval, p.bonusPowerToAdd)\n"
    "  else\n"
    "    p.damageModRemoval = nAttribute.AddAttributeModifier(p.myObjectID, nAttributeType.Power, p.bonusPowerToAdd, "
    "nAttributeOp.kAdd)\n"
    "  end\n"
    "  return true\n"
    "end\n"
    "return 'ok'\n";

// G15: Strife's own kills and Might's, as its OnDealtDamage and Activate add them.
const char kStrifeChunk[] =
    "local t = %s\n"
    "if type(t) ~= 'table' then return 'no table' end\n"
    "if t.killCountMod == nil or t.previousKillCountModCounter == nil or UpdateHealthAndPowerBonuses_Strife == nil then "
    "return 'not Strife' end\n"
    "t[%d] = function(p)\n"
    "  local v = %s\n"
    "  local n, m = p.dgsimHandBack, p.dgsimHandBack2\n"
    "  p.dgsimHandBack, p.dgsimHandBack2 = nil, nil\n"
    "  if p.myObjectID == nil then return false end\n"
    "  local function give(mod, count)\n"
    "    if count == nil or count <= 0 then return end\n"
    "    local id = nModifier.RequestModifier(p.myObjectID, p.myObjectID, mod, p.snapshot, p.rank, kZeroVector, nil)\n"
    "    nModifier.SetStackCount(id, count)\n"
    "  end\n"
    "  give(v.killCountMod, n)\n"
    "  give(v.previousKillCountModCounter, m)\n"
    "  UpdateHealthAndPowerBonuses_Strife(p, v)\n"
    "  return true\n"
    "end\n"
    "return 'ok'\n";

// G15: Prosperity's minutes, as its Tick adds them. The Tick that started with the item waits its minute and then counts
// one more without looking at the maximum again, so a full count is held one short: that minute sets the same full bonus.
const char kProsperityChunk[] =
    "local t = %s\n"
    "if type(t) ~= 'table' then return 'no table' end\n"
    "if t.stackCountMod == nil or t.healthPerStack == nil or t.maxStacks == nil then return 'not Prosperity' end\n"
    "t[%d] = function(p)\n"
    "  local v = %s\n"
    "  local n = p.dgsimHandBack\n"
    "  p.dgsimHandBack, p.dgsimHandBack2 = nil, nil\n"
    "  if n == nil or n <= 0 or p.myObjectID == nil then return false end\n"
    "  local id = nModifier.RequestModifier(p.myObjectID, p.myObjectID, v.stackCountMod, p.snapshot, p.rank, "
    "kZeroVector, nil)\n"
    "  nModifier.SetStackCount(id, n)\n"
    "  p.currentStackCount = n\n"
    "  if n >= v.maxStacks then p.currentStackCount = v.maxStacks - 1 end\n"
    "  if nGameObject.GetHitPoints(p.myObjectID) < nGameObject.GetMaxHitPoints(p.myObjectID) then\n"
    "    p.healthModID = nAttribute.AddHealthModifierWithoutHealing(p.myObjectID, v.healthPerStack * n, "
    "nAttributeOp.kAdd)\n"
    "  else\n"
    "    p.healthModID = nAttribute.AddAttributeModifier(p.myObjectID, nAttributeType.MaxHealth, v.healthPerStack * n, "
    "nAttributeOp.kAdd)\n"
    "  end\n"
    "  p.armorModID = nAttribute.AddAttributeModifier(p.myObjectID, nAttributeType.PhysicalDamageReduction, "
    "v.armorPerStack * n, nAttributeOp.kAdd)\n"
    "  p.mrModID = nAttribute.AddAttributeModifier(p.myObjectID, nAttributeType.MagicalDamageReduction, "
    "v.mrPerStack * n, nAttributeOp.kAdd)\n"
    "  return true\n"
    "end\n"
    "return 'ok'\n";

void* g_aliasedState;  // the lua_State the alias was made on
std::string g_aliasedPassive;

bool SehAliasChunk(void* L, const char* chunk, std::size_t n, char* out, unsigned cap) {
  __try {
    out[0] = 0;
    const int top = LuaGetTop(L);
    int rc = LuaLoadBuffer(L, chunk, static_cast<unsigned>(n), "=dgsim_refund_handback");
    if (rc == 0) rc = LuaPcall(L, 0, 1, 0);
    const char* s = LuaToString(L, -1, nullptr);
    if (s) std::snprintf(out, cap, "%s", s);
    LuaSetTop(L, top);
    return rc == 0 && std::strcmp(out, "ok") == 0;
  } __except (SehNote(GetExceptionInformation(), "hand-back alias")) {
    return false;
  }
}

void* SehLuaState(void* sim) {
  __try {
    return Field<void*>(static_cast<char*>(sim) + sim::kLua, luasim::kLuaState);
  } __except (SehNote(GetExceptionInformation(), "lua_State")) {
    return nullptr;
  }
}

bool AliasHandBack(void* sim, const char* passive, char* why, unsigned cap, const char* format = kHandBackChunk) {
  void* L = SehLuaState(sim);
  if (!L) {
    std::snprintf(why, cap, "no lua_State");
    return false;
  }
  if (L == g_aliasedState && g_aliasedPassive == passive) return true;
  std::string chunk(std::strlen(format) + 257, '\0');
  const int len = std::snprintf(&chunk[0], chunk.size(), format, passive, kHandBackKey, passive);
  if (len <= 0 || static_cast<std::size_t>(len) >= chunk.size()) {
    std::snprintf(why, cap, "chunk too long");
    return false;
  }
  if (!SehAliasChunk(L, chunk.data(), static_cast<std::size_t>(len), why, cap)) return false;
  g_aliasedState = L;
  g_aliasedPassive = passive;
  return true;
}

// p.dgsimHandBack = count in the instance's private table, then <passive>[kHandBackKey](_PRIVATETHREADTABLE) on its
// thread. 1 called, 0 the call failed (a Lua error: GearsLua reports it), -1 no thread.
int SehCallHandBack(void* sim, std::uint32_t instId, const char* passive, int count, int count2 = 0) {
  __try {
    void* in = GetInstance(instId);
    if (!in || Field<unsigned char>(in, inst::kEndPending)) return -1;
    void* th = GetThread(static_cast<char*>(sim) + sim::kLua, Field<unsigned>(in, inst::kThreadId));
    if (!th) return -1;
    void* L = Field<void*>(th, kThreadLuaState);
    if (!L) return -1;
    const int top = LuaGetTop(L);
    LuaPushString(L, "_PRIVATETHREADTABLE");
    LuaGetTable(L, kLuaGlobalsIndex);
    if (LuaType(L, -1) != 5) {  // LUA_TTABLE
      LuaSetTop(L, top);
      return -1;
    }
    LuaPushString(L, "dgsimHandBack");
    LuaPushNumber(L, static_cast<float>(count));
    LuaSetTable(L, -3);
    if (count2) {  // G15: Strife's second count
      LuaPushString(L, "dgsimHandBack2");
      LuaPushNumber(L, static_cast<float>(count2));
      LuaSetTable(L, -3);
    }
    LuaSetTop(L, top);
    GearsLuaArg param = {kGearsArgGlobalTable, "_PRIVATETHREADTABLE", {0, 0}};
    GearsLuaArg result = {kGearsArgBool, reinterpret_cast<const void*>(1), {0, 0}};
    ++Field<int>(in, inst::kInUse);  // as LabsAbilities_CallEventFunction: an EndAbility meanwhile is deferred
    const bool ok = CallFunction(th, nullptr, passive, kHandBackKey, in, &param, 1,
                                 static_cast<int>(reinterpret_cast<std::uintptr_t>(&result)), 1);
    --Field<int>(in, inst::kInUse);
    return ok ? 1 : 0;
  } __except (SehNote(GetExceptionInformation(), "hand-back call")) {
    return 0;
  }
}

// After the undo's steps: the restored passive gets `count` (read from the Legendary before the steps). Appends what
// happened to *note; false on a failure.
bool GiveCountBack(void* sim, void* object, const gms::refund::HandBack& h, int count, std::string* note) {
  char buf[400];
  bool ok = true;
  if (count <= 0) {
    std::snprintf(buf, sizeof buf, "; kill count: %s held none, nothing to hand back", h.sourceStacks);
    *note += buf;
    return true;
  }
  char why[96] = "";
  const std::uint32_t inst = SehFindModifier(object, h.passive, nullptr);
  int rc = -2, got = -1;
  if (!inst) {
    std::snprintf(why, sizeof why, "the restored passive has no live instance");
  } else if (AliasHandBack(sim, h.passive, why, sizeof why)) {
    rc = SehCallHandBack(sim, inst, h.passive, count);
    if (!SehFindModifier(object, h.targetStacks, &got)) got = 0;
  }
  ok = rc == 1 && got == count;
  if (ok) ++g_st.handedBack;
  else ++g_st.handBackFailed;
  const char* call = rc == 1 ? "called" : rc == 0 ? "the call FAILED" : rc == -1 ? "NO THREAD" : "not called";
  std::snprintf(buf, sizeof buf, "; kill count handed back: %s x%d -> %s x%d (%s%s%s)%s", h.sourceStacks, count,
                h.targetStacks, got, call, why[0] ? ": " : "", why, ok ? "" : "; MISMATCH: the count differs");
  *note += buf;
  return ok;
}

}  // namespace

void Configure(bool enabled, int logLimit) {
  g_enabled = enabled;
  g_logLimit = logLimit;
  Log("refund: [host] item_undo %d (a sale in the base after a purchase undoes it), item_undo_log_limit %d", enabled,
      logLimit);
}

bool Enabled() { return g_enabled; }

void ConfigureShop(bool enabled) {
  g_shop = enabled && g_enabled;
  Log("refund: [host] shop_undo %d (the shop's Undo button: sales and purchases, newest first; a fight ends it)", g_shop);
}
bool ShopEnabled() { return g_shop && g_enabled; }

bool Any(unsigned index) { return g_enabled && g_ledger.Any(index); }

bool ReadInventory(void* player, Inventory* out) {
  __try {
    for (unsigned s = 0; s < player::kItemSlots && s < static_cast<unsigned>(gms::refund::kSlots); ++s) {
      char* it = static_cast<char*>(player) + player::kItems + s * player::kItemSize;
      void* a = Field<void*>(it, 0);
      out->slot[s].item = a ? Field<std::uint32_t>(a, asset::kId) : 0;
      out->slot[s].count = Field<std::int32_t>(it, player::kItemCount);
      out->slot[s].path[0] = Field<std::uint32_t>(it, player::kItemPath);
      out->slot[s].path[1] = Field<std::uint32_t>(it, player::kItemPath + 4);
    }
    return true;
  } __except (SehNote(GetExceptionInformation(), "ReadInventory")) {
    return false;
  }
}

bool TryUndo(void* sim, void* player, void* object, unsigned index, void* asset, std::uint32_t item, unsigned slot,
             char* text, std::size_t n) {
  if (!g_enabled || slot >= static_cast<unsigned>(gms::refund::kSlots) || !g_ledger.Any(index)) return false;
  Inventory before;
  if (!ReadInventory(player, &before)) return false;
  const std::size_t depth = g_ledger.Depth(index, slot);
  const Entry* found = g_ledger.UndoFor(index, slot, item, before.slot[slot]);
  if (!found) {
    if (depth) {
      ++g_st.stale;
      Log("refund: player %u slot %u: history of %u dropped (the slot is %s, not what the last purchase left); a "
          "plain sale",
          index, slot, static_cast<unsigned>(depth), SlotText(before.slot[slot]).c_str());
    }
    return false;
  }
  const Entry e = *found;
  const Plan p = gms::refund::PlanUndo(e, before.slot[slot]);
  void* readd = p.readd ? SehAsset(p.readd) : nullptr;
  if (!p.valid || (p.readd && !readd)) {
    ++g_st.stale;
    g_ledger.Clear(index, slot);
    Log("refund: player %u slot %u: no undo (%s); a plain sale", index, slot,
        !p.valid ? p.why : "the component's asset wasn't found");
    return false;
  }
  // the kill count the Legendary took over, read before its removal deletes it
  int handCount = 0;
  if (p.handBack && !SehFindModifier(object, p.handBack->sourceStacks, &handCount)) handCount = 0;
  if (p.handBack) handCount = gms::refund::HandBackCount(*p.handBack, handCount);
  float goldBefore = 0, goldAfter = 0;
  const bool ran = SehUndo(player, asset, slot, readd, p.writePath, p.path, static_cast<float>(p.refund), &goldBefore,
                           &goldAfter);
  Inventory after;
  const bool read = ReadInventory(player, &after);
  const bool ok = ran && read && gms::refund::UndoTookEffect(e, after.slot[slot], goldBefore, goldAfter);
  g_ledger.Pop(index, slot);
  if (ok) {
    ++g_st.undone;
  } else {
    ++g_st.failed;
    g_ledger.Clear(index, slot);
  }
  std::string hand;
  if (p.handBack && ran) GiveCountBack(sim, object, *p.handBack, handCount, &hand);
  std::snprintf(text, n, "undone (%s): %s -> %s, refund %d: gold %.1f -> %.1f; history left %u%s%s", p.why,
                SlotText(before.slot[slot]).c_str(), read ? SlotText(after.slot[slot]).c_str() : "?", p.refund,
                goldBefore, goldAfter, static_cast<unsigned>(g_ledger.Depth(index, slot)),
                ok ? "" : !ran ? "; MISMATCH: an exception in the steps" : "; MISMATCH: the slot or the gold differ",
                hand.c_str());
  return true;
}

gms::refund::Kept ReadKept(void* object, std::uint32_t item) {
  gms::refund::Kept k;
  const gms::refund::KeptItem* ki = ShopEnabled() ? gms::refund::FindKept(item) : nullptr;
  for (int i = 0; ki && i < 2; ++i) {
    int n = 0;
    if (ki->stacks[i] && SehFindModifier(object, ki->stacks[i], &n)) k.stacks[i] = gms::refund::KeptCount(*ki, i, n);
  }
  return k;
}

bool Newest(unsigned index, void* player, Step* out) {
  *out = Step{};
  if (!ShopEnabled() || index >= static_cast<unsigned>(gms::refund::kMaxPlayers)) return false;
  Inventory now;
  if (!g_ledger.Any(index) || !ReadInventory(player, &now)) return true;
  const Entry* e = g_ledger.Newest(index, now, &out->slot);
  if (!e) return true;
  out->kind = e->sale ? 2 : 1;
  out->seq = e->seq;
  out->item = e->sale ? e->before.item : e->after.item;
  out->name = SehName(SehAsset(out->item));
  out->vim = e->sale ? static_cast<int>(e->gain + 0.5f) : e->cost;
  out->can = !e->sale || gms::refund::CheckUnsell(*e, now.slot[out->slot], SehGold(player)) ==
                             gms::refund::UnsellCheck::kOk;
  out->settled = !e->sale || GetTickCount64() - e->soldMs >= gms::refund::kSaleSettleMs;
  out->refundSlots = g_ledger.RefundSlots(index);
  return true;
}

bool TakeSaleBack(void* player, void* object, unsigned index, char* text, std::size_t n) {
  std::snprintf(text, n, "nothing to undo");
  Inventory before;
  unsigned slot = 0;
  if (!ShopEnabled() || !ReadInventory(player, &before)) return false;
  const Entry* found = g_ledger.Newest(index, before, &slot);
  if (!found || !found->sale) return false;
  const Entry e = *found;
  void* asset = SehAsset(e.before.item);
  const gms::refund::UnsellCheck check = gms::refund::CheckUnsell(e, before.slot[slot], SehGold(player));
  if (!asset || check != gms::refund::UnsellCheck::kOk) {
    std::snprintf(text, n, "%s", !asset ? "the item's asset wasn't found"
                                  : check == gms::refund::UnsellCheck::kShort ? "the sale's gold is already spent"
                                                                              : "the slot changed");
    return false;
  }
  Due due;
  due.item = gms::refund::FindKept(e.before.item);
  due.kept = e.kept;
  if (due.item && due.item->kind == gms::refund::KeptKind::kTimer &&
      !SehReadTimerEnd(object, gms::refund::kValorTimer, &due.timerEnd))
    due.timerEnd = 0;
  float goldBefore = 0, goldAfter = 0;
  const bool ran = SehUnsell(player, asset, slot, e.before.path, e.gain, &goldBefore, &goldAfter);
  Inventory after;
  const bool read = ReadInventory(player, &after);
  const bool ok = ran && read && gms::refund::UnsellTookEffect(e, after.slot[slot], goldBefore, goldAfter);
  if (ok) {
    g_ledger.Pop(index, slot);
    ++g_st.unsold;
    if (due.item) {
      due.atMs = GetTickCount64() + kKeptDelayMs;
      g_due[index] = due;
    }
  } else {
    ++g_st.failed;
    g_ledger.Clear(index, slot);
  }
  std::snprintf(text, n, "sale taken back: slot %u: %s -> %s, gold %.1f -> %.1f (the sale paid %.1f)%s", slot,
                SlotText(before.slot[slot]).c_str(), read ? SlotText(after.slot[slot]).c_str() : "?", goldBefore,
                goldAfter, e.gain,
                ok ? "" : !ran ? "; MISMATCH: an exception in the steps" : "; MISMATCH: the slot or the gold differ");
  return ok;
}

void GiveKept(void* sim, unsigned index, void* object) {
  if (index >= static_cast<unsigned>(gms::refund::kMaxPlayers)) return;
  Due& slot = g_due[index];
  if (!slot.item || GetTickCount64() < slot.atMs) return;
  const Due d = slot;
  slot = Due{};
  const gms::refund::KeptItem& k = *d.item;
  if (k.kind == gms::refund::KeptKind::kTimer) {
    const unsigned long long now = SehNowMs(sim);
    if (!now || d.timerEnd <= now) return;  // the shield was ready before the sale, or is by now
    const float left = static_cast<float>(d.timerEnd - now) / 1000.f;
    const bool set = SehSetTimer(object, gms::refund::kValorTimer, left);
    Log("refund: player %u: %s: its cooldown goes on, %.1f s left%s", index, k.passive, left, set ? "" : ": FAILED");
    return;
  }
  const int a = d.kept.stacks[0], b = d.kept.stacks[1];
  if (a <= 0 && b <= 0) return;
  char why[96] = "";
  const std::uint32_t inst = SehFindModifier(object, k.passive, nullptr);
  const char* chunk = k.kind == gms::refund::KeptKind::kStrife       ? kStrifeChunk
                      : k.kind == gms::refund::KeptKind::kProsperity ? kProsperityChunk
                                                                     : kHandBackChunk;
  int rc = -2, gotA = 0, gotB = 0;
  if (!inst) {
    std::snprintf(why, sizeof why, "the returned passive has no live instance");
  } else if (AliasHandBack(sim, k.passive, why, sizeof why, chunk)) {
    rc = SehCallHandBack(sim, inst, k.passive, a, b);
    if (!SehFindModifier(object, k.stacks[0], &gotA)) gotA = 0;
    if (k.stacks[1] && !SehFindModifier(object, k.stacks[1], &gotB)) gotB = 0;
  }
  const bool ok = rc == 1 && gotA == a && gotB == b;
  if (ok) ++g_st.handedBack;
  else ++g_st.handBackFailed;
  Log("refund: player %u: %s: its count is back: %d and %d, wanted %d and %d (call %d%s%s)%s", index, k.passive, gotA,
      gotB, a, b, rc, why[0] ? ", " : "", why, ok ? "" : "; MISMATCH");
}

void OnFight(void* target, int attackerSeat) {
  if (!ShopEnabled() || attackerSeat < 0 || attackerSeat >= gms::refund::kMaxPlayers) return;
  bool any = false;
  for (unsigned i = 0; i < static_cast<unsigned>(gms::refund::kMaxPlayers) && !any; ++i) any = g_ledger.Any(i);
  if (!any) return;  // nearly every hit of a match
  const int victim = SehPlayerSeat(target);
  if (victim < 0 || victim >= gms::refund::kMaxPlayers) return;
  for (const int seat : {attackerSeat, victim}) {
    const int n = g_ledger.ClearPlayer(static_cast<unsigned>(seat));
    if (!n) continue;
    g_st.clearedFight += static_cast<unsigned>(n);
    if (LogBudget()) Log("refund: player %d fights player %d: %d history entr%s cleared", seat,
                         seat == victim ? attackerSeat : victim, n, n == 1 ? "y" : "ies");
  }
}

void AfterTransaction(void* player, unsigned index, std::uint8_t type, void* asset, unsigned slot, int cost, float gain,
                      const gms::refund::Kept& kept, const Inventory& before, const Inventory& after) {
  (void)player;
  if (!g_enabled || index >= static_cast<unsigned>(gms::refund::kMaxPlayers)) return;
  if (type == gms::kItemPurchase) {
    gms::refund::PurchaseFacts f;
    f.spell = SehIsSpell(asset);
    f.cheat = !f.spell && SehIsCheat(asset);
    if (g_ledger.OnPurchase(index, slot, before, after, cost, f)) {
      ++g_st.recorded;
      if (LogBudget())
        Log("refund: player %u slot %u: purchase recorded (cost %d): %s -> %s; history %u", index, slot, cost,
            SlotText(before.slot[slot]).c_str(), SlotText(after.slot[slot]).c_str(),
            static_cast<unsigned>(g_ledger.Depth(index, slot)));
    } else {
      ++g_st.notUndoable;
      if (LogBudget())
        Log("refund: player %u slot %u: purchase of %s not undoable (%s)", index, slot, SehName(asset),
            f.spell ? "a spell" : f.cheat ? "a cheat item" : "it didn't change exactly its slot");
    }
    return;
  }
  if (type == gms::kItemSell && ShopEnabled()) {
    gms::refund::PurchaseFacts f;
    f.spell = SehIsSpell(asset);
    f.cheat = !f.spell && SehIsCheat(asset);
    if (g_ledger.OnSale(index, slot, before, after, gain, f, GetTickCount64(), kept)) {
      ++g_st.sales;
      if (LogBudget())
        Log("refund: player %u slot %u: sale recorded (paid %.1f, counts %d and %d): %s -> %s; history %u", index, slot,
            gain, kept.stacks[0], kept.stacks[1], SlotText(before.slot[slot]).c_str(),
            SlotText(after.slot[slot]).c_str(), static_cast<unsigned>(g_ledger.Depth(index, slot)));
    }
    return;
  }
  int n = g_ledger.OnOtherChange(index, before, after);
  if (type == gms::kItemUse && ShopEnabled()) n += g_ledger.Clear(index, slot);  // an activatable item stays in its slot
  if (n) {
    g_st.clearedChanged += static_cast<unsigned>(n);
    if (LogBudget())
      Log("refund: player %u: %s changed a slot: %d history entr%s cleared", index, gms::ItemTransactionName(type), n,
          n == 1 ? "y" : "ies");
  }
}

void OnPosition(unsigned index, bool alive, bool inReach, float distance) {
  if (!g_enabled) return;
  const int n = g_ledger.OnPosition(index, alive, inReach);
  if (!n) return;
  g_st.clearedLeft += static_cast<unsigned>(n);
  if (LogBudget())
    Log("refund: player %u alive and out of the shop's reach (%.2f from the base object): %d history entr%s cleared",
        index, distance, n, n == 1 ? "y" : "ies");
}

void FormatStats(char* buf, std::size_t size) {
  std::snprintf(buf, size,
                "undo: recorded %u, not undoable %u, undone %u (failed %u), plain sales after a stale history %u, "
                "cleared by leaving %u, by a change %u, by a fight %u; sales recorded %u, taken back %u; counts handed back "
                "%u (failed %u)",
                g_st.recorded, g_st.notUndoable, g_st.undone, g_st.failed, g_st.stale, g_st.clearedLeft,
                g_st.clearedChanged, g_st.clearedFight, g_st.sales, g_st.unsold, g_st.handedBack, g_st.handBackFailed);
}

}  // namespace refund

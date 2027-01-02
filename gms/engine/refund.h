// REFUND1: a sale while still in the base undoes the purchase. The rule is engine-free in core/commands/refund.h; this part reads the server player's inventory with its
// build paths and carries an undo out with the client's own inventory functions:
//   LabsPlayer_SellItem (0x00914080): one of the bought item leaves the slot (LabsPlayer_RemoveItem 0x00913EE0: the
//     item's passives end through LabsPlayer_OnItemRemoved 0x00913C50, the attributes are recalculated),
//   LabsPlayer_PurchaseItem (0x00914690) at cost 0 for an upgrade's component: InventoryItem_Add (0x009139B0) into the
//     emptied slot, its passives start (LabsPlayer_OnItemAdded 0x00912950), AttributeData_Recalculate,
//   the slot's build path (+0x1C/+0x20) written back as it was before the purchase,
//   LabsPlayer_SetAvailableGold (0x009111C0): the gold before the sale plus the purchase's cost,
//   for Decay or Strife over Might: Might's kill count back (TryUndo).
// commands.cpp answers the request success 0 (no client repeats a sale on its copy); the AA delta brings the slot and
// the gold. [host] item_undo (1; 0 = every sale is a plain one), item_undo_log_limit (400).
//
// G15, the shop's Undo button ([host] shop_undo, 0; needs item_undo): plain sales are steps too, the newest step of all
// slots is undone on request (commands.cpp RequestUndo), and a hit between two enemy Shapers ends both histories. The undo
// of a sale is LabsPlayer_PurchaseItem at cost 0 into the slot, the build path, and the sale's gold taken back; a few
// ticks later (kKeptDelayMs, so the item's Activate has run) what it had gathered comes back (gms::refund::KeptItem).
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>

#include "core/commands/refund.h"

namespace refund {

void Configure(bool enabled, int logLimit);
bool Enabled();
void ConfigureShop(bool enabled);
bool ShopEnabled();

// The server player's 11 slots (asset id, count, the build path's two asset pointers). Server simulator bound; false
// on an exception.
bool ReadInventory(void* player, gms::refund::Inventory* out);

// A sale the shop check (LabsPlayer_CanUseItemShop) and LabsPlayer_CanSellItem allowed: if the slot has history, the
// undo is carried out and true returned (the caller answers success 0); `text` gets the log's part. False: a plain sale.
// `object` is the player's creature: an upgrade that took a kill count over (Decay or Strife over Might,
// gms::refund::HandBack) gives it back to the restored passive. Its function, aliased into the passive's Lua table at
// kHandBackKey, does what the script does with a count: RequestModifier + SetStackCount of the passive's count
// modifier, then the MaxHealth and Power bonus as the passive's kill branch adds it (kept in its private table, so its
// Deactivate removes them), run on the instance's thread through GearsLua_CallFunction as shop.cpp calls
// onItemPurchased.
bool TryUndo(void* sim, void* player, void* object, unsigned index, void* asset, std::uint32_t item, unsigned slot,
             char* text, std::size_t n);

// The key the host stores the hand-back function under in the passive's table (nAbilityFns ends at 66; shop.h uses
// 1001).
constexpr int kHandBackKey = 1002;

// After a transaction the binary carried out (type 1-5), with the inventories around it; `cost` is CheckPurchase's, `gain`
// the gold a sale paid, `kept` ReadKept's from before the sale.
void AfterTransaction(void* player, unsigned index, std::uint8_t type, void* asset, unsigned slot, int cost, float gain,
                      const gms::refund::Kept& kept, const gms::refund::Inventory& before,
                      const gms::refund::Inventory& after);

// G15: what the item in a sale had gathered on `object` (zeros without the button or for any other item).
gms::refund::Kept ReadKept(void* object, std::uint32_t item);

// G15: the newest step of the player, for the button and its line. kind 0: nothing to undo.
struct Step {
  int kind = 0;  // 1 a purchase, 2 a sale
  std::uint32_t seq = 0;
  unsigned slot = 0;
  std::uint32_t item = 0;  // the item bought or sold
  std::string name;        // "Advanced_Motion.Item"
  int vim = 0;             // what its undo gives back or takes
  bool can = false;        // false: the player no longer has the sale's gold
  bool settled = true;     // false: a sale of the last kSaleSettleMs; its undo waits
  unsigned refundSlots = 0;  // the slots whose own sale is a refund (bit = slot)
};
// False without the button.
bool Newest(unsigned index, void* player, Step* out);

// G15: undoes the newest step when it is a sale. False: refused (`text` says why) or failed.
bool TakeSaleBack(void* player, void* object, unsigned index, char* text, std::size_t n);

// G15, every tick for each player: the gathered counts of a returned item, once its passives run.
void GiveKept(void* sim, unsigned index, void* object);

// G15: a hit between two enemy Shapers (damage.cpp): both players' histories end.
void OnFight(void* target, int attackerSeat);

// Every tick for each player: alive and out of the shop's reach clears the player's history (logged with `distance`).
void OnPosition(unsigned index, bool alive, bool inReach, float distance);

// Whether the player has any history (cheap; AfterTick asks before it reads the position).
bool Any(unsigned index);

// "undo: recorded N, undone N (failed N), cleared N (left N, changed N)".
void FormatStats(char* buf, std::size_t size);

}  // namespace refund

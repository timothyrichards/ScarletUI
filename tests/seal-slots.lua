-- Run from the addon root: lua tests/seal-slots.lua
-- Seal Slots' reels: which events after a twisting swing land on the reels.
ScarletUI = {}
dofile("Modules/Gimmicks.lua")
local ns = ScarletUI.Gimmicks.SealSlots

local hit, crit = { amount = 90 }, { amount = 200, crit = true }
local mana1, mana2 = { amount = 40, mana = true }, { amount = 41, mana = true }
local dodge, cast = { miss = "DODGE" }, { cast = true }

-- Damage seals: holy hits fill the reels, mana gains are ignored.
local procs = ns.Procs({ mana1, hit, mana2, crit }, 3)
assert(#procs == 2 and procs[1] == hit and procs[2] == crit)

-- Wisdom: the mana gains alone fill the reels, in order, up to the stacks.
procs = ns.Procs({ hit, mana1, cast, dodge, mana2, crit, { amount = 42, mana = true } }, 2, false, true)
assert(#procs == 2 and procs[1] == mana1 and procs[2] == mana2)
assert(ns.Tier(2, procs) == "WIN")
assert(ns.Tier(3, ns.Procs({ mana1, mana2, mana1 }, 3, false, true)) == "JACKPOT")
assert(ns.Tier(3, ns.Procs({ hit, crit }, 3, false, true)) == "BUST")

-- Twisting Wisdom into Righteousness: its own holy hit takes no mana reel.
procs = ns.Procs({ hit, mana1 }, 1, true, true)
assert(#procs == 1 and procs[1] == mana1)

-- A cast's claim still eats the next target event, not a mana gain.
procs = ns.Procs({ cast, mana1, dodge, hit }, 3)
assert(#procs == 1 and procs[1] == hit)

print("seal-slots: ok")

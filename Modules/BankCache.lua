-- Cached bank and character viewer: the client only shows bank contents while
-- the bank is open, so each character's bank is saved when seen
-- (db.global.bankCache, keyed by AceDB's character key) and shown later in a
-- viewer (/sui bank) and as bank counts on item tooltips. Bags, money, level,
-- rested XP, Forever's Well Rested rank, and zone are saved at login, logout, and on change
-- (db.global.characterCache) and shown in the same viewer, and at login a small
-- window lists the other characters with rested XP to use. Retail and Forever
-- keep the bank in purchased tabs
-- (C_Bank.FetchPurchasedBankTabIDs; Forever's are bank bags, and its bag -1 is
-- the keyring, not a bank container); Era, TBC, and Mists in the bank container
-- and bank bags. The Warband/account bank is not saved. Only add-on data is
-- written; tooltips get post-hooked lines.
-- Neither cache has an AceDB default, so AceDB's logout strip of default-only
-- tables never touches them; Reset Defaults (db:ResetDB) wipes both.
local BankCache = {}
ScarletUI.BankCache = BankCache

local function IsSecret(value) return issecretvalue ~= nil and issecretvalue(value) end
local COLUMNS, SIZE, GAP = 10, 37, 4 -- the bags' slots per row, size and spacing
local PORTRAIT = "Interface\\Icons\\INV_Box_02" -- a chest
local TOOLTIP_COLOR = { r = 0.5, g = 0.75, b = 1 }

local function NumSlots(bag)
    local GetNumSlots = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
    return GetNumSlots and GetNumSlots(bag) or 0
end

local function ItemID(link)
    return type(link) == "string" and tonumber(link:match("item:(%-?%d+)")) or nil
end

-- link, count, icon, item ID of a filled slot.
local function SlotItem(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info then return info.hyperlink, info.stackCount, info.iconFileID, info.itemID end
    elseif GetContainerItemInfo then
        local icon, count, _, _, _, _, link, _, _, itemID = GetContainerItemInfo(bag, slot)
        if icon or link then return link, count, icon, itemID end
    end
end

-- The bag IDs holding the character's bank, or nil when it cannot be viewed.
function BankCache.Containers()
    if C_Bank and C_Bank.FetchPurchasedBankTabIDs and Enum and Enum.BankType then
        local character = Enum.BankType.Character
        -- Retail opens the bank frame for Warband-only bankers too.
        if C_Bank.CanViewBank and not C_Bank.CanViewBank(character) then return end
        local list = {}
        for _, bag in ipairs(C_Bank.FetchPurchasedBankTabIDs(character) or {}) do list[#list + 1] = bag end
        return list
    end
    local bagIndex = Enum and Enum.BagIndex or {}
    local list = { bagIndex.Bank or BANK_CONTAINER or -1 }
    local first = (NUM_BAG_SLOTS or 4) + 1
    for bag = first, first + (NUM_BANKBAGSLOTS or 0) - 1 do list[#list + 1] = bag end
    -- No current client has one; kept for clients with a reagent bank.
    if IsReagentBankUnlocked and IsReagentBankUnlocked() then
        list[#list + 1] = bagIndex.Reagentbank or REAGENTBANK_CONTAINER or -3
    end
    return list
end

-- Equipment Manager sets of banked items: { exact = { ["bag:slot"] = names },
-- byID = { [itemID] = names } }, or nil on clients without sets. A set slot
-- whose location is a bank/bag slot marks exactly that slot; one whose
-- location cannot be read marks every banked copy of its item ID instead.
local function SetNames(list, name)
    for _, have in ipairs(list) do if have == name then return end end
    list[#list + 1] = name
end
local function EquipmentSets()
    if not (C_EquipmentSet and C_EquipmentSet.GetEquipmentSetIDs) then return end
    local exact, byID = {}, {}
    for _, setID in ipairs(C_EquipmentSet.GetEquipmentSetIDs() or {}) do
        local name = C_EquipmentSet.GetEquipmentSetInfo(setID)
        local ids = C_EquipmentSet.GetItemIDs and C_EquipmentSet.GetItemIDs(setID) or {}
        local locations = C_EquipmentSet.GetItemLocations and C_EquipmentSet.GetItemLocations(setID)
        local UnpackLocation = EquipmentManager_UnpackLocation
        if name then
            for slot, itemID in pairs(ids) do
                local location = locations and locations[slot]
                if itemID and itemID ~= 0 then
                    if location and UnpackLocation then
                        if location > 1 then -- 0, 1: empty, missing, or ignored slot
                            local _, bank, bags, _, bagSlot, bag = UnpackLocation(location)
                            if (bank or bags) and bag then
                                local key = bag .. ":" .. bagSlot
                                exact[key] = exact[key] or {}
                                SetNames(exact[key], name)
                            end -- else equipped, or a bank slot without a bag: not matched
                        end
                    else
                        byID[itemID] = byID[itemID] or {}
                        SetNames(byID[itemID], name)
                    end
                end
            end
        end
    end
    return { exact = exact, byID = byID }
end

-- One bag's filled slots in order: { size, items, ids } (ids[i] is items[i]'s item ID).
local function ReadBag(bag, sets)
    local items, ids, slots = {}, {}, NumSlots(bag)
    for slot = 1, slots do
        local link, count, icon, itemID = SlotItem(bag, slot)
        itemID = itemID or ItemID(link)
        if itemID and not IsSecret(itemID) then
            local item = { link = link or ("item:" .. itemID), count = count or 1, icon = icon }
            local names = sets and (sets.exact[bag .. ":" .. slot] or sets.byID[itemID])
            if names then
                item.sets = { unpack(names) }
                table.sort(item.sets)
            end
            items[#items + 1], ids[#items + 1] = item, itemID
        end
    end
    return { size = slots, items = items, ids = ids }
end

-- Bag reads (reads[bag], from ReadBag) joined in `containers` order. Nil while
-- they have no slots, which means not loaded or cannot be seen.
local function Join(reads, containers)
    local items, counts, size = {}, {}, 0
    for _, bag in ipairs(containers) do
        local read = reads[bag]
        size = size + read.size
        for i, item in ipairs(read.items) do
            items[#items + 1] = item
            counts[read.ids[i]] = (counts[read.ids[i]] or 0) + item.count
        end
    end
    if size == 0 then return end
    return { items = items, counts = counts, size = size }
end

-- Whether two plain values hold the same thing, tables compared by contents.
local function Same(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for key, value in pairs(a) do
        if not Same(value, b[key]) then return false end
    end
    for key in pairs(b) do
        if a[key] == nil then return false end
    end
    return true
end

-- What `containers` hold: items in slot order and the total per item ID.
-- Nil while they have no slots, which means not loaded or cannot be seen.
function BankCache.ReadContainers(containers)
    local sets, reads = EquipmentSets(), {}
    for _, bag in ipairs(containers) do reads[bag] = ReadBag(bag, sets) end
    return Join(reads, containers)
end

-- What the open bank holds, or nil when it cannot be read.
function BankCache.Read()
    local containers = BankCache.Containers()
    return containers and BankCache.ReadContainers(containers)
end

-- The carried bags: the backpack and bag slots, plus Retail's reagent bag.
-- On Era, TBC, and Mists bag NUM_BAG_SLOTS + 1 is the first bank bag, so the
-- reagent bag is only taken on bank-tab clients, and never when it is a tab.
-- The keyring (-1 on Forever) is not read.
function BankCache.BagContainers()
    local list = {}
    for bag = 0, NUM_BAG_SLOTS or 4 do list[#list + 1] = bag end
    local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    if reagent and C_Bank and C_Bank.FetchPurchasedBankTabIDs and Enum.BankType then
        for _, tab in ipairs(C_Bank.FetchPurchasedBankTabIDs(Enum.BankType.Character) or {}) do
            if tab == reagent then return list end
        end
        list[#list + 1] = reagent
    end
    return list
end

-- The bank bag slots the character has bought (Era, TBC, and Mists); nil on
-- bank-tab clients, whose tabs are not equipped bags.
function BankCache.BankBags()
    if C_Bank and C_Bank.FetchPurchasedBankTabIDs and Enum and Enum.BankType then return end
    local first = (NUM_BAG_SLOTS or 4) + 1
    local owned = GetNumBankSlots and GetNumBankSlots() or NUM_BANKBAGSLOTS or 0
    local list = {}
    for bag = first, first + owned - 1 do list[#list + 1] = bag end
    return list
end

-- The bags equipped in `containers`, in order: { link, icon, size } each; the
-- backpack (bag 0) has no link, an empty slot neither link nor icon. Nil on a
-- client without ContainerIDToInventoryID.
local BACKPACK = "Interface\\Buttons\\Button-Backpack-Up"
function BankCache.ReadEquipped(containers)
    local ToInventory = C_Container and C_Container.ContainerIDToInventoryID or ContainerIDToInventoryID
    if not (ToInventory and containers) then return end
    local list = {}
    for _, bag in ipairs(containers) do
        local slot = { size = NumSlots(bag) }
        if bag == 0 then
            slot.icon = BACKPACK
        else
            local inventory = ToInventory(bag)
            local link = inventory and GetInventoryItemLink("player", inventory)
            if link and not IsSecret(link) then
                slot.link, slot.icon = link, GetInventoryItemTexture("player", inventory)
            end
        end
        list[#list + 1] = slot
    end
    return list
end

-- Forever's "Well Rested" legacy talent: its active rank (0-5), found by name
-- in the legacy talent trees, or nil on clients without them or before they load.
-- ponytail: matched by the English name, so other locales read nil (no bonus);
-- match its spell ID instead if that matters.
local wellRested -- { tree, node } once found, false when the loaded trees lack it
local lacking = {} -- [tree] = true: read with names, and Well Rested is not in it
-- A trait definition's name: its override unless empty (Blizzard's
-- TalentUtil.GetTalentName skips "" too), else its spell's.
local function DefinitionName(definition)
    local override = definition.overrideName
    if override and not IsSecret(override) and override ~= "" then return override end
    return definition.spellID and C_Spell and C_Spell.GetSpellName(definition.spellID)
end
function BankCache.WellRestedRank()
    local legacy = C_Traits and C_Traits.GetConfigIDByTreeID and Constants and Constants.LegacyConsts
    if not legacy or wellRested == false then return end
    if wellRested then
        local config = C_Traits.GetConfigIDByTreeID(wellRested[1])
        local info = config and C_Traits.GetNodeInfo(config, wellRested[2])
        return info and info.activeRank
    end
    -- A tree is read again only until it has readable names: an early read may
    -- have none yet. Every node of a tree is a few API tables, so not every snapshot.
    local named = 0
    local trees = { legacy.LEGACY_TREE_ADVENTURE_ID, legacy.LEGACY_TREE_PROGRESSION_ID, legacy.LEGACY_TREE_PROFESSIONS_ID }
    for _, tree in ipairs(trees) do
        local config = not lacking[tree] and C_Traits.GetConfigIDByTreeID(tree)
        local treeNamed = lacking[tree] or false
        for _, node in ipairs(config and C_Traits.GetTreeNodes(tree) or {}) do
            ScarletUI.Pause() -- in a spread snapshot; each node is a few API tables
            local info = C_Traits.GetNodeInfo(config, node)
            for _, entryID in ipairs(info and info.entryIDs or {}) do
                local entry = C_Traits.GetEntryInfo(config, entryID)
                local definition = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
                local name = definition and DefinitionName(definition)
                if not IsSecret(name) and name then treeNamed = true end
                if not IsSecret(name) and name == "Well Rested" then
                    wellRested = { tree, node }
                    return info.activeRank
                end
            end
        end
        if treeNamed then named, lacking[tree] = named + 1, true end
    end
    if named == #trees then wellRested = false end
end

-- The logged-in character's summary; maxLevel means it cannot gain XP. A value the client keeps secret (Forever)
-- or has not loaded (an empty zone name) keeps the `previous` saved one, and so
-- does 0 gold over saved gold unless `moneyChanged` (PLAYER_MONEY this session):
-- before the client knows the money it reads 0.
function BankCache.ReadCharacter(previous, moneyChanged)
    previous = previous or {}
    local className, class = UnitClass("player")
    local read = {
        class = class, className = className, faction = UnitFactionGroup("player"),
        level = UnitLevel("player"), money = GetMoney(), zone = GetRealZoneText(),
        xp = UnitXP("player"), xpMax = UnitXPMax("player"), rested = GetXPExhaustion(), resting = IsResting(),
        maxLevel = ScarletUI.XPDisabled(), -- XPPerHour.lua's check
        wellRested = BankCache.WellRestedRank(),
    }
    for field, value in pairs(read) do
        if IsSecret(value) or value == "" then read[field] = previous[field] end
    end
    if read.wellRested == nil then read.wellRested = previous.wellRested end
    if read.money == 0 and not moneyChanged then read.money = previous.money or 0 end
    -- Tested only now: a secret value cannot be.
    read.rested, read.resting, read.maxLevel = read.rested or 0, read.resting and true or false, read.maxLevel and true or false
    return read
end

-- Rested XP as a percent of the saved level, projected from the last save to
-- `now` unless `online`: 5% of the level per 8 hours resting, a quarter of that
-- outside, up to 150%, each raised 4% per saved Well Rested rank (none when
-- unsaved). Returns percent, percent gained since the save, and whether it is
-- at the cap; nil at max level or without a level size.
-- ponytail: Forever's base rate is assumed to match Classic's; unchecked in game.
-- ponytail: 4% a rank is 20% at 5/5 split evenly, and "cap increased by 20%" is
-- read as 150% x 1.2 = 180%; the other reading is 150% + 20 points = 170%.
-- A capped 5/5 character's rested percent in game tells which.
local RESTED_PER_SECOND, RESTED_CAP, WELL_RESTED_PER_RANK = 0.05 / (8 * 3600), 1.5, 0.04
function BankCache.Rested(entry, now, online)
    local max = entry.xpMax
    if entry.maxLevel or not max or max <= 0 then return end
    local rested, projected = entry.rested or 0, entry.rested or 0
    if not online and entry.time then
        local bonus = 1 + WELL_RESTED_PER_RANK * (entry.wellRested or 0)
        local rate = RESTED_PER_SECOND * bonus * (entry.resting and 1 or 0.25)
        projected = math.max(rested, math.min(RESTED_CAP * bonus * max, rested + math.max(0, now - entry.time) * rate * max))
    end
    local cap = RESTED_CAP * (1 + WELL_RESTED_PER_RANK * (entry.wellRested or 0)) * max
    return projected / max * 100, (projected - rested) / max * 100, projected >= cap
end

-- The login reminder's rows: each saved character but `current` (every one is
-- on this account: db.global is per account) that can still gain XP and has
-- rested XP of at least half a level now (offline projection), most rested
-- first, as "Name, level 34: 150% of a level (full)", every one listed.
-- Characters off `realm` get "(realm)". Empty when none qualify.
local RESTED_WORTH = 50 -- percent of a level
function BankCache.RestedLines(characters, current, realm, now)
    local rows = {}
    for _, c in ipairs(characters) do
        if c.key ~= current and c.info then
            local percent, _, full = BankCache.Rested(c.info, now)
            if percent and percent >= RESTED_WORTH then
                rows[#rows + 1] = { c = c, percent = percent, full = full }
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.percent ~= b.percent then return a.percent > b.percent end
        return a.c.key < b.c.key
    end)
    local lines = {}
    for i = 1, #rows do
        local c, info = rows[i].c, rows[i].c.info
        local name = c.label
        local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[info.class]
        if color then name = ("|cff%02x%02x%02x%s|r"):format(color.r * 255, color.g * 255, color.b * 255, name) end
        if c.realm ~= realm then name = name .. " (" .. tostring(c.realm) .. ")" end
        lines[i] = ("%s, level %s: %d%% of a level%s"):format(name, tostring(info.level or "?"),
            math.floor(rows[i].percent + 0.5), rows[i].full and " (full)" or "")
    end
    return lines
end

-- Copper as coloured gold, silver, and copper (Craft Profit's format).
function BankCache.Money(copper)
    return ScarletUI.CraftProfit.Money(copper or 0)
end

-- The money of the listed characters, on `realm` only when given.
function BankCache.AccountMoney(list, realm)
    local total = 0
    for _, c in ipairs(list) do
        if c.info and c.info.money and (not realm or c.realm == realm) then total = total + c.info.money end
    end
    return total
end

-- The name shown for a saved character: its key without " - Realm". Forever's
-- keys are first name and surname, which already tell same-named ones apart.
function BankCache.Label(key, realm)
    local suffix = " - " .. tostring(realm)
    return key:sub(-#suffix) == suffix and key:sub(1, -#suffix - 1) or key
end

-- A character's name with its faction icon before it; banks saved before the
-- faction was recorded have none until they are seen again.
local FACTION_ICONS = { Horde = "PlusManz-Horde", Alliance = "PlusManz-Alliance" }
function BankCache.Named(label, faction)
    local icon = FACTION_ICONS[faction]
    return icon and ("|TInterface\\FriendsFrame\\" .. icon .. ":14|t " .. label) or label
end

-- Saved characters on `realm` (AceDB's realm key), `current` first, then by
-- name: { key, label, realm, entry = saved bank, info = saved summary }.
-- `characterCache` adds characters with only a summary; `allRealms` lists
-- every realm, `realm` first and the others by name.
function BankCache.Characters(cache, realm, current, characterCache, allRealms)
    local list, seen = {}, {}
    for _, source in ipairs({ cache or {}, characterCache or {} }) do
        for key, saved in pairs(source) do
            if not seen[key] then
                seen[key] = true
                local entry, info = cache and cache[key], characterCache and characterCache[key]
                local where = saved.realm
                if where == realm or (allRealms and where) then
                    list[#list + 1] = { key = key, label = BankCache.Label(key, where), realm = where, entry = entry, info = info }
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.realm ~= b.realm then
            if (a.realm == realm) ~= (b.realm == realm) then return a.realm == realm end
            return tostring(a.realm) < tostring(b.realm)
        end
        if (a.key == current) ~= (b.key == current) then return a.key == current end
        return a.label < b.label
    end)
    return list
end

-- Item tooltip lines for itemID, per character in `characters`: "Bags: Name xN",
-- then "Bank: Name xN (age)". Characters off `realm` are named "Name (realm)".
function BankCache.ItemLines(characters, itemID, realm, now)
    local lines = {}
    for _, c in ipairs(characters) do
        local label = c.realm == realm and c.label or (c.label .. " (" .. tostring(c.realm) .. ")")
        local bags = c.info and c.info.bags and c.info.bags.counts and c.info.bags.counts[itemID]
        local bank = c.entry and c.entry.counts and c.entry.counts[itemID]
        if bags then lines[#lines + 1] = ("Bags: %s x%d"):format(label, bags) end
        if bank then lines[#lines + 1] = ("Bank: %s x%d (%s)"):format(label, bank, BankCache.Age(c.entry.time, now)) end
    end
    return lines
end

-- Count of itemID in all of `characters`' bags and banks.
function BankCache.Total(characters, itemID)
    local total = 0
    for _, c in ipairs(characters) do
        total = total + (c.info and c.info.bags and c.info.bags.counts and c.info.bags.counts[itemID] or 0)
            + (c.entry and c.entry.counts and c.entry.counts[itemID] or 0)
    end
    return total
end

-- How old a snapshot is, compactly: "just now", "5m ago", "3h ago", "2d ago".
-- Minutes under an hour, hours under a day, then days, each rounded down.
function BankCache.Age(saved, now)
    if not saved then return "" end
    local seconds = math.max(0, now - saved)
    if seconds < 60 then return "just now" end
    if seconds < 3600 then return math.floor(seconds / 60) .. "m ago" end
    if seconds < 86400 then return math.floor(seconds / 3600) .. "h ago" end
    return math.floor(seconds / 86400) .. "d ago"
end

-- Item name from a saved link or "item:ID": the client's item data, else the
-- [Name] saved inside the link, else nil while the client has not loaded it.
function BankCache.ItemName(link)
    local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
    local name = GetItemInfo and GetItemInfo(link)
    return name or link:match("%[(.-)%]")
end

-- Whether the item's name or one of its set names (`sets`, saved with the
-- item) contains `query`, ignoring case and surrounding spaces; "set:Ret"
-- looks at set names only, and bare "set:" takes any set item. An empty query
-- matches everything. Unknown names do not match.
-- Second result: the name is not loaded yet, so asking again later may differ.
-- ponytail: lower() folds ASCII only; accented capitals need a UTF-8 aware fold.
function BankCache.Matches(link, query, sets)
    query = query:match("^%s*(.-)%s*$"):lower()
    if query == "" then return true end
    local setQuery = query:match("^set:%s*(.-)$")
    for _, set in ipairs(sets or {}) do
        if set:lower():find(setQuery or query, 1, true) then return true end
    end
    if setQuery then return false end
    local name = BankCache.ItemName(link)
    if not name then return false, true end
    return name:lower():find(query, 1, true) ~= nil
end

-- The viewer's groups cut down to what `query` matches. A group is
-- { header, items, note, rank }: groups with a `rank` are headings (1 realm,
-- 2 character) that hold no items; the rest are item sections. Non-matching
-- items go, sections left empty go (notes included), and a heading stays only
-- while a section under it does. A blank query returns `groups` untouched.
-- Second result: some item's name is not loaded yet, so asking again later may differ.
function BankCache.Filter(groups, query)
    if query:match("^%s*$") then return groups end
    local unknown, kept, out = false, {}, {}
    for i = #groups, 1, -1 do
        local group = groups[i]
        if group.rank then
            if kept[group.rank] then out[#out + 1] = group end
            kept[group.rank] = false
            if group.rank == 1 then kept[2] = false end
        else
            local items = {}
            for _, item in ipairs(group.items) do
                local match, pending = BankCache.Matches(item.link, query, item.sets)
                if match then items[#items + 1] = item end
                unknown = unknown or pending == true
            end
            if #items > 0 then
                out[#out + 1] = { header = group.header, items = items }
                kept[1], kept[2] = true, true
            end
        end
    end
    for i = 1, math.floor(#out / 2) do out[i], out[#out - i + 1] = out[#out - i + 1], out[i] end
    return out, unknown
end

-- A viewer slot dressed as a bag slot: the item level on gear (the bags'
-- setting), a quality-coloured border from Common up, and junk greyed with a
-- coin, and the gear set outline from the set names saved with the item
-- (`button.sets`), so another character's sets show too. Returns true while
-- the item's data has not loaded.
function BankCache.Decorate(button, link)
    local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
    local quality = select(3, GetItemInfo(link))
    local color = quality and quality >= 1 and (BAG_ITEM_QUALITY_COLORS or ITEM_QUALITY_COLORS)[quality]
    if color then button.IconBorder:SetVertexColor(color.r, color.g, color.b) end
    button.IconBorder:SetShown(color and true or false)
    button.texture:SetDesaturated(quality == 0)
    button.junkCoin:SetShown(quality == 0)
    ScarletUI.ItemLevelText(link, nil, button, not ScarletUI.db.global.itemLevelBag, button.sets or false)
    return quality == nil
end

local bankOpen, pending, pendingCharacter, moneyChanged, viewer, viewerTip
local ALL = "ALL" -- the viewer's "All characters" choice

function ScarletUI:SnapshotBank()
    local settings = self.db.global.bankCacheModule
    if not (bankOpen and settings.enabled) then return end
    local snapshot = BankCache.Read()
    if not snapshot then return end
    snapshot.realm = self.db.keys.realm
    snapshot.class = select(2, UnitClass("player"))
    snapshot.faction = UnitFactionGroup("player")
    snapshot.time = time()
    snapshot.equipped = BankCache.ReadEquipped(BankCache.BankBags())
    self.db.global.bankCache = self.db.global.bankCache or {}
    self.db.global.bankCache[self.db.keys.char] = snapshot
    if viewer and viewer:IsShown() then viewer:Refresh() end
end

-- Bag and bank updates come in bursts; one snapshot after each.
function ScarletUI:ScheduleBankSnapshot()
    if pending then return end
    pending = true
    C_Timer.After(0.2, self:Timed("bank snapshot", function()
        pending = false
        self:SnapshotBank()
    end))
end

-- The logged-in character's summary, bags, and last-seen time, in
-- db.global.characterCache. Bags that read as nothing keep the saved ones.
-- `atLogout` only sets the time: Forever reads 0 gold, XP, and rest while
-- logging out (not on /reload), so the last save from the session stands.
-- ponytail: a change in the last 0.2s before logout or /reload (its queued
-- snapshot never runs) is lost until the next login; resting also reads false
-- at logout, so no field is known safe to read then. Fix only if it bites.
-- Only what an event marked is read again: the bags BAG_UPDATE names (each
-- bag's last read is kept in bagReads), the summary on any other event. With
-- nothing marked it reads nothing, and a read that matches the saved entry
-- saves nothing (the time stays that of the last change; the viewer counts the
-- logged-in character as online, and logout sets the time). Marks are taken
-- as each part is read, so an event during a spread snapshot marks it again.
local bagReads, dirtyBags, summaryDirty = {}, { all = true }, true
function ScarletUI:SnapshotCharacter(atLogout)
    if not self.db.global.bankCacheModule.enabled then return end
    local global, key = self.db.global, self.db.keys.char
    global.characterCache = global.characterCache or {}
    local previous = global.characterCache[key]
    if atLogout and previous and previous.time then
        previous.time = time()
        return
    end
    if previous and not summaryDirty and not next(dirtyBags) then return end
    previous = previous or {}
    local containers = BankCache.BagContainers()
    local bagsChanged, all = not previous.bags, dirtyBags.all
    local sets -- read once, with the first bag
    dirtyBags.all = nil
    for _, bag in ipairs(containers) do
        if all or dirtyBags[bag] or not bagReads[bag] then
            dirtyBags[bag] = nil
            if sets == nil then sets = EquipmentSets() or false end
            local read = ReadBag(bag, sets)
            if not Same(read, bagReads[bag]) then bagReads[bag], bagsChanged = read, true end
            ScarletUI.Pause()
        end
    end
    summaryDirty = false
    local entry = BankCache.ReadCharacter(previous, moneyChanged)
    entry.realm, entry.time = self.db.keys.realm, previous.time
    entry.bags = bagsChanged and Join(bagReads, containers) or previous.bags
    entry.equipped = BankCache.ReadEquipped(containers) or previous.equipped
    if Same(entry, previous) then return end
    entry.time = time()
    global.characterCache[key] = entry
    if viewer and viewer:IsShown() then viewer:Refresh() end
end

-- The login reminder's window: small, near the top, movable; the X or Escape
-- closes it. Plain frames only, built like the What's new window; nothing in
-- it is secure, so it can stay up through combat. One row per line, sized to
-- them; past RESTED_VISIBLE rows the list scrolls inside the window.
local RESTED_VISIBLE, RESTED_ROW, RESTED_BAR = 20, 16, 24 -- rows, row height, scroll bar room
local restedWindow, restedRows = nil, {}

-- PortraitFrameTemplate's corner pieces have a fixed height, made for tall
-- windows. In a short one the bottom pieces reach up over the top ones, and
-- so over the portrait's ring (on Forever they are 95 and 100 high: any window
-- under 171). Cut the bottom pieces' straight upper part off where the top
-- pieces end; the bottom keeps at least CORNER_BEND, its bend, and the top
-- pieces give way for that. The older clients' template has small corners and
-- no such pieces.
local CORNER_BEND = 24
local cornerHeights = {} -- [piece] = its uncut height
local function FitCorners(f)
    local nine = f.NineSlice
    if not (nine and nine.TopLeftCorner and nine.BottomLeftCorner) then return end
    for _, side in ipairs({ "Left", "Right" }) do
        local top, bottom = nine["Top" .. side .. "Corner"], nine["Bottom" .. side .. "Corner"]
        local topFull = cornerHeights[top] or top:GetHeight()
        local bottomFull = cornerHeights[bottom] or bottom:GetHeight()
        cornerHeights[top], cornerHeights[bottom] = topFull, bottomFull
        if topFull > 0 and bottomFull > 0 then
            local room = f:GetHeight() + select(5, top:GetPoint(1)) - select(5, bottom:GetPoint(1))
            local bottomHeight = math.min(bottomFull, math.max(room - topFull, CORNER_BEND))
            local topHeight = math.min(topFull, room - bottomHeight)
            top:SetHeight(topHeight)
            top:SetTexCoord(0, 1, 0, topHeight / topFull)
            bottom:SetHeight(bottomHeight)
            bottom:SetTexCoord(0, 1, 1 - bottomHeight / bottomFull, 1)
        end
    end
end

local function ShowRestedWindow(lines)
    local f = restedWindow
    if not f then
        f = CreateFrame("Frame", "ScarletUIRested", UIParent, "PortraitFrameTemplate")
        restedWindow = f
        f:SetPoint("TOP", 0, -120)
        f:SetFrameStrata("HIGH")
        f:SetToplevel(true)
        f:SetClampedToScreen(true)
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f:Hide()
        tinsert(UISpecialFrames, "ScarletUIRested") -- Escape closes it
        -- The template's X calls HideUIPanel, which refuses addon code in combat.
        if f.CloseButton then f.CloseButton:SetScript("OnClick", function() f:Hide() end) end
        if f.SetTitle then f:SetTitle("Rested XP to use") else f.TitleText:SetText("Rested XP to use") end
        if f.SetPortraitToAsset then f:SetPortraitToAsset(PORTRAIT) else SetPortraitToTexture(f.portrait, PORTRAIT) end
        -- ScrollFrameTemplate has the thin modern bar; older clients lack it.
        local ok, scroll = pcall(CreateFrame, "ScrollFrame", nil, f, "ScrollFrameTemplate")
        if not ok then scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate") end
        scroll:SetPoint("TOPLEFT", 72, -34) -- right of the portrait
        f.scroll, f.content = scroll, CreateFrame("Frame", nil, scroll)
        scroll:SetScrollChild(f.content)
    end
    local width = 0
    for i, line in ipairs(lines) do
        local row = restedRows[i] or f.content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        restedRows[i] = row
        row:SetPoint("TOPLEFT", 0, -(i - 1) * RESTED_ROW)
        row:SetText(line)
        row:Show()
        width = math.max(width, row:GetStringWidth())
    end
    for i = #lines + 1, #restedRows do restedRows[i]:Hide() end
    local shown, scrolls = math.min(#lines, RESTED_VISIBLE), #lines > RESTED_VISIBLE
    f.content:SetSize(width, #lines * RESTED_ROW)
    f.scroll:SetSize(width, shown * RESTED_ROW)
    f.scroll:SetVerticalScroll(0)
    f.scroll:EnableMouseWheel(scrolls)
    if type(f.scroll.ScrollBar) == "table" then f.scroll.ScrollBar:SetShown(scrolls) end
    f:SetSize(math.max(240, 72 + width + 20 + (scrolls and RESTED_BAR or 0)), math.max(80, 34 + shown * RESTED_ROW + 14))
    FitCorners(f)
    f:Show()
    f:Raise()
end

-- Once per login (not /reload), a window listing the other characters with
-- rested XP to use (BankCache.RestedLines); in combat it waits until combat
-- ends. Nothing when none qualify.
local restedWaiting
function ScarletUI:ShowRestedReminder()
    local settings = self.db.global.bankCacheModule
    restedWaiting = nil
    if not (settings.enabled and settings.restedReminder) then return end
    if self:InCombat() then
        restedWaiting = true
        return
    end
    local db = self.db
    local characters = BankCache.Characters(db.global.bankCache, db.keys.realm, db.keys.char, db.global.characterCache, true)
    local lines = BankCache.RestedLines(characters, db.keys.char, db.keys.realm, time())
    if #lines > 0 then ShowRestedWindow(lines) end
end

-- One snapshot per burst of events: an event while one is queued puts it off
-- another 0.2s (up to WAITS times, so a steady stream still saves), as an
-- equipment swap or a set equip sends bag, set and inventory events over
-- more than 0.2s.
local WAITS = 5
-- The snapshot itself is spread over frames (ScarletUI:Spread): at login it
-- reads every bag and looks for Well Rested in the legacy talent trees.
local characterAgain, characterWaits, snapshotRunning = false, 0, false
local function SnapshotDone() snapshotRunning = false end
local function Snapshot() ScarletUI:SnapshotCharacter() end
local function RunCharacter()
    if snapshotRunning or (characterAgain and characterWaits < WAITS) then
        characterAgain, characterWaits = false, characterWaits + 1
        C_Timer.After(0.2, RunCharacter)
        return
    end
    pendingCharacter, snapshotRunning = false, true
    ScarletUI:Spread("character snapshot", Snapshot, SnapshotDone)
end
function ScarletUI:ScheduleCharacterSnapshot()
    if pendingCharacter then
        characterAgain = true
        return
    end
    pendingCharacter, characterAgain, characterWaits = true, false, 0
    C_Timer.After(0.2, RunCharacter)
end

local function AddLines(tooltip, lines)
    for _, line in ipairs(lines) do
        tooltip:AddLine(line, TOOLTIP_COLOR.r, TOOLTIP_COLOR.g, TOOLTIP_COLOR.b)
    end
    return #lines > 0
end

-- One line: the item's total across every saved character's bags and banks.
local function AddBankCounts(tooltip, itemID)
    local self = ScarletUI
    local settings = self.db.global.bankCacheModule
    if viewerTip or not (settings.enabled and settings.tooltip) or not itemID or IsSecret(itemID)
        or (tooltip.IsForbidden and tooltip:IsForbidden()) then
        return
    end
    local db = self.db
    local characters = BankCache.Characters(db.global.bankCache, db.keys.realm, db.keys.char, db.global.characterCache, true)
    local total = BankCache.Total(characters, itemID)
    return total > 0 and AddLines(tooltip, { "Total: " .. total })
end

local function HookTooltips()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, ScarletUI:Timed("bank counts tooltip",
            function(tooltip, data) AddBankCounts(tooltip, data and data.id) end))
        return
    end
    for _, tooltip in ipairs({ GameTooltip, ItemRefTooltip }) do
        tooltip:HookScript("OnTooltipSetItem", function(self)
            local _, link = self:GetItem()
            if AddBankCounts(self, ItemID(link)) then self:Show() end -- resize; no Show after hooks here
        end)
    end
end

function ScarletUI:SetupBankCache()
    if self.bankCacheHooked then return end
    self.bankCacheHooked = true
    local function Update(event)
        if event == "BANKFRAME_OPENED" then
            bankOpen = true
        elseif event == "BANKFRAME_CLOSED" then
            -- The bank is still readable now; save a change made just before
            -- closing. The queued timer then finds the bank closed.
            if pending then self:SnapshotBank() end
            bankOpen = false
        end
        if bankOpen then self:ScheduleBankSnapshot() end
    end
    for _, event in ipairs({ "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "BAG_UPDATE", "PLAYERBANKSLOTS_CHANGED" }) do
        self:RegisterEventHandler(event, Update)
    end
    if C_Bank and C_Bank.FetchPurchasedBankTabIDs then
        self:RegisterEventHandler("BANK_TABS_CHANGED", Update)
    else
        self:RegisterEventHandler("PLAYERBANKBAGSLOTS_CHANGED", Update) -- a bank bag swapped or bought
    end
    HookTooltips()
    -- What each event can change: BAG_UPDATE its bag (a carried one: bank
    -- bags, tabs and the keyring are not in the snapshot, and a mark on one
    -- would never be cleared); a set change every bag's set names; login
    -- everything; the rest the summary.
    local function Character(event, bag)
        if event == "PLAYER_MONEY" then moneyChanged = true end
        if event == "BAG_UPDATE" and bag then
            for _, carried in ipairs(BankCache.BagContainers()) do
                if carried == bag then dirtyBags[bag] = true end
            end
        elseif event == "BAG_UPDATE" or event == "EQUIPMENT_SETS_CHANGED" then
            dirtyBags.all = true
        else
            summaryDirty = true
            if event == nil or event == "PLAYER_ENTERING_WORLD" then dirtyBags.all = true end
        end
        self:ScheduleCharacterSnapshot()
    end
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE", "PLAYER_MONEY", "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION",
        "PLAYER_UPDATE_RESTING", "PLAYER_LEVEL_UP", "ZONE_CHANGED_NEW_AREA" }) do
        self:RegisterEventHandler(event, Character)
    end
    -- Saved set names drive the viewer's set search and outline. Era and TBC
    -- have no Equipment Manager, and unknown events error on register.
    if C_EquipmentSet and C_EquipmentSet.GetEquipmentSetIDs then
        self:RegisterEventHandler("EQUIPMENT_SETS_CHANGED", Character)
    end
    -- A legacy talent change (Well Rested's rank) commits a trait config.
    if C_Traits and Constants and Constants.LegacyConsts then
        self:RegisterEventHandler("TRAIT_CONFIG_UPDATED", Character)
    end
    -- The logout time is what the rested projection counts from. AceDB strips
    -- default-only tables (such as bankCacheModule) on PLAYER_LOGOUT before our
    -- handlers run; this fires first.
    self.db.RegisterCallback("ScarletUI-BankCache", "OnDatabaseShutdown", function() self:SnapshotCharacter(true) end)
    Character()
    self:RegisterEventHandler("PLAYER_ENTERING_WORLD", function(_, isInitialLogin)
        if isInitialLogin then C_Timer.After(3, function() self:ShowRestedReminder() end) end
    end)
    self:RegisterEventHandler("PLAYER_REGEN_ENABLED", function()
        if restedWaiting then self:ShowRestedReminder() end
    end)
end

-- Viewer: the saved bags and bank of any character, as item icons. The
-- search box hides items whose name does not match and packs the rest.
-- The open backpack the viewer sits beside: Bag.lua's frame, Blizzard's
-- combined bags, or the separate backpack.
local function OpenBag()
    for _, bag in ipairs({ ScarletUI_BagFrame or false, ContainerFrameCombinedBags or false, ContainerFrame1 or false }) do
        if bag and bag:IsShown() then return bag end
    end
end

-- In the bags' frame and slots (PortraitFrameTemplate, the bag slot art). It
-- opens beside the backpack and closes with it; a drag moves it until the
-- backpack opens again.
local function BuildViewer()
    viewer = CreateFrame("Frame", "ScarletUIBank", UIParent, "PortraitFrameTemplate")
    viewer:SetSize(COLUMNS * (SIZE + GAP) + 44, 500)
    viewer:SetPoint("CENTER")
    viewer:SetFrameStrata("HIGH")
    viewer:SetToplevel(true)
    viewer:SetClampedToScreen(true)
    viewer:SetMovable(true)
    viewer:EnableMouse(true)
    viewer:RegisterForDrag("LeftButton")
    local moved
    viewer:SetScript("OnDragStart", viewer.StartMoving)
    viewer:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        moved = true
    end)
    local function Anchor()
        local bag = OpenBag()
        if not bag then return end
        viewer:ClearAllPoints()
        viewer:SetPoint("BOTTOMRIGHT", bag, "BOTTOMLEFT", -14, 0)
    end
    local hooked = {}
    local function HookBags() -- Bag.lua builds its frame late, so this reruns on each opening
        for _, bag in ipairs({ ScarletUI_BagFrame or false, ContainerFrameCombinedBags or false, ContainerFrame1 or false }) do
            if bag and not hooked[bag] then
                hooked[bag] = true
                bag:HookScript("OnShow", function()
                    moved = false
                    if viewer:IsShown() then Anchor() end
                end)
                -- Closing the backpack closes the viewer. The check waits a tick:
                -- a rebuild or swap of the bag frames hides one just as another opens.
                bag:HookScript("OnHide", function()
                    C_Timer.After(0, function()
                        if viewer:IsShown() and not OpenBag() then viewer:Hide() end
                    end)
                end)
            end
        end
    end
    viewer:Hide()
    tinsert(UISpecialFrames, "ScarletUIBank")
    -- The template's X calls HideUIPanel, which refuses addon code in combat.
    if viewer.CloseButton then viewer.CloseButton:SetScript("OnClick", function() viewer:Hide() end) end
    if viewer.SetTitle then viewer:SetTitle("Scarlet UI Characters") else viewer.TitleText:SetText("Scarlet UI Characters") end
    if viewer.SetPortraitToAsset then viewer:SetPortraitToAsset(PORTRAIT) else SetPortraitToTexture(viewer.portrait, PORTRAIT) end

    local selected, query, shown, waiting = nil, "", {}, false
    local allMode -- the grid shows every character, so slots name their owner on hover
    local listed = {} -- the characters in the dropdown
    -- Layout dresses the slots of the matching items; items without loaded data
    -- wait for GET_ITEM_INFO_RECEIVED.
    local buttons = {}
    local Layout, allGroups, savedCount

    -- SearchBoxTemplate has the clear button and placeholder; older clients lack it.
    local ok, search = pcall(CreateFrame, "EditBox", nil, viewer, "SearchBoxTemplate")
    if not ok then search = CreateFrame("EditBox", nil, viewer, "InputBoxTemplate") end
    search:SetAutoFocus(false)
    search:SetHeight(20)
    search:SetPoint("TOPLEFT", 72, -33) -- right of the portrait
    search:SetPoint("TOPRIGHT", -14, -33)
    search:HookScript("OnTextChanged", function(self)
        query = self:GetText()
        if Layout then Layout() end
    end)
    -- Escape clears the search first, then closes the frame.
    search:SetScript("OnEscapePressed", function(self)
        local hadText = self:GetText() ~= ""
        self:SetText("")
        self:ClearFocus()
        if not hadText then viewer:Hide() end
    end)
    local dropdown = CreateFrame("DropdownButton", nil, viewer, "WowStyle1DropdownTemplate")
    dropdown:SetPoint("TOPLEFT", 66, -60)
    dropdown:SetWidth(180)
    dropdown:SetDefaultText("No characters saved")
    local account = viewer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    account:SetPoint("RIGHT", viewer, "TOPRIGHT", -16, -73) -- the dropdown's row
    -- The chosen character: level, class, zone, last seen; then money and rested XP.
    local info = viewer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    info:SetPoint("TOPLEFT", 18, -96)
    local info2 = viewer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    info2:SetPoint("TOPLEFT", 18, -113)
    local empty = viewer:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    empty:SetPoint("CENTER", 0, -20)

    -- ScrollFrameTemplate has the thin modern bar; older clients lack it.
    local ok, scroll = pcall(CreateFrame, "ScrollFrame", nil, viewer, "ScrollFrameTemplate")
    if not ok then scroll = CreateFrame("ScrollFrame", nil, viewer, "UIPanelScrollFrameTemplate") end
    scroll:SetPoint("TOPLEFT", 14, -134)
    scroll:SetPoint("BOTTOMRIGHT", -30, 10)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(COLUMNS * (SIZE + GAP), 1)
    scroll:SetScrollChild(content)

    local function Button(i)
        local button = buttons[i]
        if button then return button end
        -- A plain slot in the bags' art: ItemButtonTemplate is missing on
        -- Forever, and ContainerFrameItemButtonTemplate is secure. Decorate
        -- colours the quality border and adds the junk coin and item level.
        button = ScarletUI:CreateIconButton(content, SIZE, "ScarletUIBankSlot" .. i)
        button.IconBorder = button:CreateTexture(nil, "OVERLAY")
        button.IconBorder:SetAllPoints()
        button.IconBorder:SetTexture("Interface\\Common\\WhiteIconFrame")
        button.Count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
        button.Count:SetPoint("BOTTOMRIGHT", -5, 2)
        button.junkCoin = button:CreateTexture(nil, "OVERLAY")
        button.junkCoin:SetSize(14, 14)
        button.junkCoin:SetPoint("TOPLEFT", 1, -1)
        button.junkCoin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
        -- Blizzard's bags mark set items with a small Equipment Manager icon.
        button.setMark = button:CreateTexture(nil, "OVERLAY")
        button.setMark:SetSize(14, 14)
        button.setMark:SetPoint("BOTTOMLEFT", 2, 2)
        if button.setMark.SetAtlas then button.setMark:SetAtlas("bags-icon-equipmentmanager") end
        button:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            -- One line per saved character holding the item (the same set the
            -- hook's Total counts), instead of the hook's, so it shows even
            -- with that setting off.
            viewerTip = true
            GameTooltip:SetHyperlink(self.link)
            viewerTip = nil
            local db = ScarletUI.db
            local characters = BankCache.Characters(db.global.bankCache, db.keys.realm, db.keys.char, db.global.characterCache, true)
            AddLines(GameTooltip, BankCache.ItemLines(characters, ItemID(self.link), db.keys.realm, time()))
            if self.sets then
                GameTooltip:AddLine("Set: " .. table.concat(self.sets, ", "), TOOLTIP_COLOR.r, TOOLTIP_COLOR.g, TOOLTIP_COLOR.b)
            end
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)
        -- Shift-click links the item in chat, as from the bags.
        button:SetScript("OnClick", function(self)
            if HandleModifiedItemClick then HandleModifiedItemClick(self.link) end
        end)
        buttons[i] = button
        return button
    end

    -- An equipped bag: its icon and slot count, the bag's tooltip, shift-click
    -- to link it; the backpack names itself, an empty slot shows the slot art.
    local bagButtons = {}
    local function BagButton(i)
        local button = bagButtons[i]
        if button then return button end
        button = ScarletUI:CreateIconButton(content, SIZE, "ScarletUIBankBag" .. i)
        button.Count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
        button.Count:SetPoint("BOTTOMRIGHT", -5, 2)
        button:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if self.link then
                GameTooltip:SetHyperlink(self.link)
            else
                GameTooltip:AddLine(self.backpack and (BACKPACK_TOOLTIP or "Backpack") or "Empty bag slot")
                if self.backpack then GameTooltip:AddLine(("%d slots"):format(self.size), 1, 1, 1) end
            end
            GameTooltip:Show()
        end)
        button:SetScript("OnClick", function(self)
            if self.link and HandleModifiedItemClick then HandleModifiedItemClick(self.link) end
        end)
        bagButtons[i] = button
        return button
    end

    local headers = {}
    local function Header(i)
        headers[i] = headers[i] or content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        return headers[i]
    end

    local DOT = "  \194\183  " -- a middle dot between parts
    local function Grey(text) return "|cff888888" .. text .. "|r" end
    local function Seen(c, now)
        if c.key == ScarletUI.db.keys.char then return "Online" end
        return "Last seen " .. BankCache.Age(c.info.time, now)
    end
    -- "Rested 45% (+12% since logout, resting)", or only "Rested 45%" when
    -- `short`; nil at max level or unknown.
    local function Rested(c, now, short)
        local percent, gained = BankCache.Rested(c.info, now, c.key == ScarletUI.db.keys.char)
        if not percent then return end
        local text = ("Rested %d%%"):format(math.floor(percent + 0.5))
        if gained >= 0.5 and not short then
            text = text .. (" (+%d%% since logout, %s)"):format(math.floor(gained + 0.5), c.info.resting and "resting" or "outside")
        end
        return text
    end
    -- A character's Bags and Bank groups. `notes` keeps empty ones, with a line
    -- saying why; without it only groups with items are added. Older saves lack
    -- fields: characters saved before the summary existed have only a bank, and
    -- saves from before 1.13.4 have no `equipped` bags.
    local function AddGroups(groups, c, now, notes)
        local bags, bank = c.info and c.info.bags, c.entry
        local bagItems, bankItems = bags and bags.items or {}, bank and bank.items or {}
        if notes or #bagItems > 0 then
            groups[#groups + 1] = { header = "Bags", items = bagItems, equipped = c.info and c.info.equipped,
                note = not bags and "Bags not saved yet. Log in on this character." or #bagItems == 0 and "The bags were empty." or nil }
        end
        if notes or #bankItems > 0 then
            groups[#groups + 1] = { header = "Bank" .. (bank and bank.time and ("  " .. Grey("Updated " .. BankCache.Age(bank.time, now))) or ""),
                items = bankItems, equipped = bank and bank.equipped,
                note = not bank and "No bank saved yet. Open your bank to save it." or #bankItems == 0 and "This bank was empty." or nil }
        end
    end

    -- The choice is saved: "All characters" or a character key; a character
    -- that is gone falls back to the first (the current one). Every realm is
    -- listed, this one first, under realm titles when there are several.
    function viewer:Refresh()
        local db = ScarletUI.db
        local settings = db.global.bankCacheModule
        local characters = BankCache.Characters(db.global.bankCache, db.keys.realm, db.keys.char, db.global.characterCache, true)
        local realms = 0
        for i, c in ipairs(characters) do
            if i == 1 or c.realm ~= characters[i - 1].realm then realms = realms + 1 end
        end
        -- A realm choice ("realm:Name", offered only with several realms) shows
        -- that realm's characters as All mode does; a realm that is gone falls back.
        local realmChoice = realms > 1 and type(settings.viewerChoice) == "string" and settings.viewerChoice:match("^realm:(.*)$")
        local visible = characters
        if realmChoice then
            visible = {}
            for _, c in ipairs(characters) do
                if tostring(c.realm) == realmChoice then visible[#visible + 1] = c end
            end
            if #visible == 0 then realmChoice, visible = nil, characters end
        end
        listed = visible
        local character
        for _, c in ipairs(characters) do
            if c.key == settings.viewerChoice then character = c end
        end
        character = character or characters[1]
        selected = #characters > 0 and (settings.viewerChoice == ALL and ALL or realmChoice and "realm:" .. realmChoice or character.key) or nil
        allMode = settings.viewerChoice == ALL or realmChoice and true or false
        local function Pick(key)
            return function() return key == selected end, function()
                settings.viewerChoice = key
                viewer:Refresh()
            end
        end
        local function Name(c) return BankCache.Named(c.label, c.info and c.info.faction or c.entry and c.entry.faction) end
        local function RealmTitle(realm)
            return tostring(realm) .. "  " .. BankCache.Money(BankCache.AccountMoney(characters, realm))
        end
        -- Calls `realmTitle(realm)` before each realm's characters when there are several.
        local function EachCharacter(fn, realmTitle, list)
            list = list or visible
            for i, c in ipairs(list) do
                if realms > 1 and (i == 1 or c.realm ~= list[i - 1].realm) then realmTitle(c.realm) end
                fn(c)
            end
        end
        dropdown:SetupMenu(function(_, root)
            root:CreateRadio("All characters", Pick(ALL))
            EachCharacter(function(c)
                local level = c.info and c.info.level and ("  " .. Grey(c.info.level)) or ""
                root:CreateRadio(Name(c) .. level, Pick(c.key))
            end, function(realm) root:CreateRadio(RealmTitle(realm), Pick("realm:" .. tostring(realm))) end, characters)
        end)
        account:SetText(#characters > 0 and ("Account: " .. BankCache.Money(BankCache.AccountMoney(characters))) or "")
        -- Groups of slots under headers. All mode heads each character's with
        -- its name, level, money and last seen, and each realm's with its money.
        local groups, now = {}, time()
        if allMode then
            EachCharacter(function(c)
                local text = Name(c)
                if c.info then
                    local rested = Rested(c, now, true)
                    text = text .. "  " .. Grey("Level " .. tostring(c.info.level)) .. (rested and ("  " .. Grey(rested)) or "")
                        .. "  " .. BankCache.Money(c.info.money)
                        .. "  " .. Grey(Seen(c, now))
                end
                groups[#groups + 1] = { header = text, items = {}, rank = 2 }
                AddGroups(groups, c, now, false)
            end, function(realm) groups[#groups + 1] = { header = RealmTitle(realm), items = {}, rank = 1 } end)
        elseif character then
            AddGroups(groups, character, now, true)
        end
        local summary = not allMode and character and character.info
        if summary then
            local class = summary.className or summary.class or ""
            local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[summary.class]
            if color then class = ("|cff%02x%02x%02x%s|r"):format(color.r * 255, color.g * 255, color.b * 255, class) end
            local parts = { ("Level %s %s"):format(tostring(summary.level), class) }
            if summary.zone then parts[#parts + 1] = summary.zone end
            parts[#parts + 1] = Seen(character, now)
            info:SetText(table.concat(parts, DOT))
            local rested = Rested(character, now)
            info2:SetText("Gold " .. BankCache.Money(summary.money) .. (rested and (DOT .. rested) or ""))
        else
            info:SetText("")
            info2:SetText("")
        end
        allGroups, savedCount = groups, #characters
        Layout()
    end
    -- Lays out the groups the search matches, packed with no gaps; headings and
    -- sections with no match are left out.
    function Layout()
        local groups, unknown = BankCache.Filter(allGroups, query)
        waiting = unknown or false
        empty:SetText(savedCount == 0 and "Nothing saved yet." or #groups == 0 and "No matches" or "")
        local n, y, h = 0, 4, 0
        shown = {}
        local function Line(text)
            h = h + 1
            local header = Header(h)
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", 4, -y)
            -- A line too long for the grid wraps instead of running past it.
            header:SetWidth(COLUMNS * (SIZE + GAP) - 8)
            header:SetJustifyH("LEFT")
            header:SetText(text)
            header:Show()
            y = y + math.max(20, header:GetStringHeight() + 8)
        end
        local b = 0
        for _, group in ipairs(groups) do
            Line(group.header)
            if group.note then Line(Grey(group.note)) end
            -- The equipped bags, a row above the items.
            local equipped = group.equipped or {}
            for k, bag in ipairs(equipped) do
                b = b + 1
                local button = BagButton(b)
                button.link, button.size, button.backpack = bag.link or false, bag.size or 0, bag.icon ~= nil and not bag.link
                button.texture:SetTexture(bag.icon or "Interface\\PaperDoll\\UI-PaperDoll-Slot-Bag")
                button.Count:SetText(button.size > 0 and button.size or "")
                button:ClearAllPoints()
                button:SetPoint("TOPLEFT", ((k - 1) % COLUMNS) * (SIZE + GAP) + 4, -(y + math.floor((k - 1) / COLUMNS) * (SIZE + GAP)))
                button:Show()
            end
            y = y + math.ceil(#equipped / COLUMNS) * (SIZE + GAP) + (#equipped > 0 and 6 or 0)
            for k, item in ipairs(group.items) do
                n = n + 1
                local button = Button(n)
                button.link, button.sets = item.link, item.sets or false
                button.texture:SetTexture(item.icon or 134400) -- question mark
                button.Count:SetText((item.count or 1) > 1 and item.count or "")
                button:ClearAllPoints()
                button:SetPoint("TOPLEFT", ((k - 1) % COLUMNS) * (SIZE + GAP) + 4, -(y + math.floor((k - 1) / COLUMNS) * (SIZE + GAP)))
                button:SetAlpha(1)
                button:Show()
                waiting = BankCache.Decorate(button, item.link) or waiting
                button.setMark:SetShown(item.sets ~= nil)
                shown[n] = item
            end
            y = y + math.ceil(#group.items / COLUMNS) * (SIZE + GAP) + (#group.items > 0 and 6 or 0)
        end
        for i = n + 1, #buttons do buttons[i]:Hide() end
        for i = b + 1, #bagButtons do bagButtons[i]:Hide() end
        for i = h + 1, #headers do headers[i]:Hide() end
        content:SetHeight(y + 4)
    end
    viewer:SetScript("OnShow", function(self)
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
        HookBags()
        if not moved then Anchor() end
        ScarletUI.db.global.bankCacheModule.viewerChoice = nil -- every opening starts on the current character
        self:Refresh()
    end)
    -- Closing by any route (X, Escape unfocused) starts the next opening unfiltered.
    viewer:SetScript("OnHide", function() search:SetText("") end)
    viewer:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    local queued
    viewer:SetScript("OnEvent", function(self)
        if not (waiting and self:IsShown()) or queued then return end
        queued = true
        C_Timer.After(0.1, function() -- item data arrives in bursts
            queued = false
            Layout()
        end)
    end)
end

-- `show` forces it open or closed; nil toggles.
function ScarletUI:ToggleBankViewer(show)
    if not viewer then BuildViewer() end
    if show == nil then show = not viewer:IsShown() end
    viewer:SetShown(show)
    if show then viewer:Raise() end
end

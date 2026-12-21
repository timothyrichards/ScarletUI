-- What's new (/sui whatsnew). After an update, the first login or /reload shows
-- what changed since the version this account last saw (db.global.whatsNewSeen,
-- no AceDB default), newest first, once per account: a moment after the
-- loading screen, and out of combat. Only versions in NOTES count, so a
-- release without an entry shows nothing. A fresh install gets the welcome
-- window instead and only records the version; an older install still
-- answering the CVar popup waits for a later login. db.global.whatsNew turns
-- the automatic window off; /sui whatsnew and the button in /sui open it
-- anyway, with every entry. Plain frames only, built like the welcome window.

-- One entry per release a player would notice, newest first: a few short
-- lines written for players. tools/release.py warns when the version it
-- releases has none. An entry about a setting names its settings page
-- (`page`, an option group path, as in SURPRISES) and gets a button that opens
-- it, beside its first line; a line about another setting can be
-- `{ "text", page = path }` instead. Where this client lacks the page the line
-- shows without a button, so the text names the setting, not /sui.
local NOTES = {
    { version = "1.60.1", lines = {
        "The consumable reminder bar now shows Flask first, then Weapon, Food and Elixir.",
    } },
    { version = "1.60.0", page = "generalSettings.interface.talents", lines = {
        "Talent build guide: the Talent Build list beside the talent window now shows every step left in your build, not just the next eight. It grows with the list up to the talent window's height, then scrolls with the mouse wheel. It opens at the top, with the next talent to learn highlighted.",
    } },
    { version = "1.59.0", lines = {
        "Craft Profit: the Level route has a Cheap / Fast switch beside Target. Cheap is the route you know, the lowest cost per skill point. Fast takes the fewest crafts: orange and yellow recipes first, green only where nothing better is left, even when its materials cost more.",
        "The footer shows both routes' crafts and cost, so you can see what Fast costs and how many crafts it saves. The steps, shopping list and Next action follow the one you pick, saved per character.",
    } },
    { version = "1.58.0", lines = {
        "Craft Profit: click a recipe step in the Level route to open your profession window at that recipe, ready to craft. Its tooltip says when it can't open: not learned yet, or in combat.",
        "When the next step is a craft and the profession window is closed, Next action now opens it at that recipe. The next click crafts.",
    } },
    { version = "1.57.1", lines = {
        "Craft Profit: the Level route quietly skips recipes whose materials nobody sells, and no longer asks you to scan or price more. When it can't go further it simply ends at its last step.",
    } },
    { version = "1.57.0", lines = {
        "Craft Profit: with Auctionator loaded, a new list button beside Next action turns the Level route's shopping list into an Auctionator shopping list named \"Scarlet UI: <profession>\". Each item to buy is an exact search with how many to buy and the route's price as the most to pay.",
        "Auctionator's lists are shared by all your characters, so another one can do the buying. Click it again to replace the list.",
    } },
    { version = "1.56.0", lines = {
        "Craft Profit: the Level route now counts every material in your bags and bank as free, up to the amount you hold, even ones with an auction price. It prefers recipes that use what you already bought, and the shopping list buys only what you are short.",
        "When a trainer visit swaps estimated (~) recipe skills for exact ones and that changes the route, a note under the route says so.",
    } },
    { version = "1.55.2", lines = {
        "Craft Profit: Next action now crafts the route's first step when your profession window is open and the materials are in your bags. Before, it wrongly said you couldn't craft it.",
        "With a trainer open too, Next action no longer gets stuck on a later recipe's skill requirement, and its reason is always about the step you're on.",
    } },
    { version = "1.55.1", lines = {
        "Booty Bay Broker support was removed. Craft Profit and the item tooltip prices now read prices from Auctionator only.",
        "Craft Profit: a profession you learn now joins the profession menu right away, no reload needed. It shows as not scanned until you open its window.",
    } },
    { version = "1.55.0", page = "generalSettings.interface.combat", lines = {
        "Hunter Dead Zone now shows where your enemy target stands on the ranged swing timer: blue Melee, red Dead zone, or green Ranged. The red Dead zone, which never showed before, now appears between melee and Auto Shot range.",
    } },
    { version = "1.54.2", lines = {
        "Talents: the Respec label beside the Primary and Secondary tabs is gone. The game only reveals the reset price inside a class trainer's reset dialog, so the label could almost never show it.",
    } },
    { version = "1.54.1", lines = {
        "Craft Profit: at your rank's skill cap, the Level route now starts with training the next rank (named, like Train Expert Engineering), and each Learn step sits right before the first craft that uses it, so the list reads in the order you do it.",
        "The rank's training fee shows an estimate (~) instead of fee ? until a trainer lists it.",
    } },
    { version = "1.54.0", lines = {
        "Craft Profit: the Level route no longer stops at your rank's skill cap. Set a Target above it and the route adds a step to train the next rank at your trainer, then keeps planning recipes, crafts and costs up to the Target.",
        "The training fee shows once a trainer has listed that rank. Until then it's estimated from another profession's rank (marked ~), or shows fee ?.",
    } },
    { version = "1.53.1", lines = {
        "Craft Profit: a profession you unlearn now leaves the profession menu right away, no reload needed. If it was the one shown, the tab switches to a profession you still have.",
    } },
    { version = "1.53.0", lines = {
        "Craft Profit: the Level route has a Next action button at the bottom right. Each click does the next step for where you are: learns the next recipe at your trainer, finds and buys the next material at the auction house (never more than you need, never above the route's price), or crafts the next step at the profession window.",
        "Elsewhere it's greyed out, and its tooltip tells you where to go next.",
    } },
    { version = "1.52.0", page = "generalSettings.shortcuts", lines = {
        "New option, Y/N for Yes/No Dialogs (off by default): press Y for a game popup's first button (Yes, Accept, Okay) and N for its second (No, Cancel, Decline).",
        "Small Y and N labels show under the buttons while it works. The keys do nothing while you type, in combat, or in a popup with its own text or gold box.",
    } },
    { version = "1.51.0", lines = {
        "Craft Profit: on Forever, the Level route now includes trainer recipes you haven't learned without a trainer visit first.",
        "Until you visit, their skill and training fee are estimates, marked with ~ (fee ? when no fee is known yet). A trainer visit replaces them with the real ones.",
    } },
    { version = "1.50.5", page = "remindersSettings", lines = {
        "Reminders: low buff reminders for short buffs now wait until a quarter of the buff is left instead of half. The 10-minute default for Low Buff Minutes is unchanged.",
    } },
    { version = "1.50.4", lines = {
        "Raid frames: someone joining or leaving, or a party becoming a raid, no longer stutters the game. The frames now update in short steps over a few frames, players who moved first.",
    } },
    { version = "1.50.3", lines = {
        "Tooltips: Craftsman's Writs now show the reputation they give since the December 8 hotfix: 175 for Journeyman, 225 for Expert and 300 for Artisan.",
    } },
    { version = "1.50.2", lines = {
        "Swapping gear or equipping a gear set no longer stutters the game. Your saved character info and the item levels on your gear and bags now update once per change, in short steps over a few frames.",
    } },
    { version = "1.50.1", lines = {
        "Tooltips: a supply crate or Craftsman's Writ whose item prices are still loading now redraws once when they arrive, instead of flickering through several redraws.",
    } },
    { version = "1.50.0", lines = {
        "Craft Profit: on Forever, the Level route now knows exactly where each recipe turns yellow and grey, taken from the game's own data, so its craft counts and recipe picks are no longer guesses.",
        "A recipe added in a later patch still gets an estimate from the colours you've seen until the add-on's data is updated.",
    } },
    { version = "1.49.4", lines = {
        "Tooltips: hovering supply crates and Craftsman's Writs no longer stutters the game. Their costs are now worked out once per item and reused until prices change.",
    } },
    { version = "1.49.3", lines = {
        "Settings window: in search results, each group now has one Open button at the right end of its header. To go straight to a single setting, click its name.",
    } },
    { version = "1.49.2", page = "generalSettings.itemLevel", lines = {
        "Enchants: on Forever, the character and inspect windows now show a necklace's enchant, and No enchant in red when it has none, like your other enchantable gear.",
    } },
    { version = "1.49.1", lines = {
        "Settings window: the Open buttons in search results now look like the window's other buttons and line up in one column. Hover one to see which page and tab it opens.",
        "Craft Profit: reading a profession's recipes no longer stutters the game. It now takes a few short steps over several frames instead of one long one.",
    } },
    { version = "1.49.0", lines = {
        "Settings window: search results now say which page and tab each setting is on, with an Open button that takes you there. The page list shows how many matches each page has.",
        "A setting you have changed from its default has a small gold dot in front of its name, and settings saved per character say \"Per character\".",
        "Each page has a Defaults button that puts that page's settings back to their defaults, after asking.",
        "A setting that needs a reload no longer opens a popup. A Reload Now bar appears at the bottom of the settings window instead, so you can finish what you are doing and reload once.",
    } },
    { version = "1.48.0", page = "remindersSettings", lines = {
        "Reminders: food, weapon, flask and elixir icons now come back out of combat when the buff is still up but running low, so you can refresh it before the next pull. A low one shows its time left in gold at the top of the icon.",
        "It's 10 minutes by default (a short buff only counts as low for its last half). Change it, or set it to 0 to turn it off, with Low Buff Minutes on the Reminders page.",
    } },
    { version = "1.47.4", lines = {
        "Raid frames: leaving combat in a raid no longer causes a brief hitch. The frames now catch up over a few frames instead of all at once.",
    } },
    { version = "1.47.3", lines = {
        "Craft Profit opens without a hitch, even for a big profession, and no longer redraws itself over and over while items load. It updates when something changes: a scan, a craft, your bags, or leaving the auction house.",
    } },
    { version = "1.47.1", lines = {
        "Craft Profit does its heavy work in smaller pieces, so the Level route and profession scans should no longer cause a brief hitch.",
    } },
    { version = "1.46.2", lines = {
        "Craft Profit: the Level route no longer warns about recipes whose materials nobody sells, such as raid drops. It still uses them when you already hold enough, and only asks for an auction house scan when a material that had a price has none now.",
        "Craft Profit: the Count auction sales box is gone. The Level route always counts what you craft as sold to a vendor.",
    } },
    { version = "1.46.1", lines = {
        "Craft Profit: the Level route's notes are short lines instead of a wall of text. Hover one for the detail, such as which unpriced materials hold the most recipes back.",
    } },
    { version = "1.46.0", page = "generalSettings.addonList", lines = {
        "AddOn List: a new panel beside the game's AddOn List shows how much CPU each of your add-ons uses, heaviest first, so you no longer have to hover them one by one. It shows the same Current, Average and Peak figures as the list's own tooltips and updates every second.",
        "Click a column name to sort by it. Add-ons using nothing are counted at the bottom. Turn it off with CPU by AddOn on the Layout page.",
    } },
    { version = "1.45.0", lines = {
        "Craft Profit: a new Level route button plans the cheapest way to level the shown profession. Type a target skill and it lists which recipes to craft over which skill levels, about how many crafts each takes, and what each step costs.",
        "The route can include recipes you haven't learned yet, counting what learning them costs: a trainer's fee or a merchant's price once you've visited them, otherwise the recipe's auction price, with how old that price is. Visit your trainer with Unavailable ticked so it sees every recipe.",
        "A shopping list shows the materials to buy, less what you already have in your bags and bank. What you craft is counted as sold to a vendor; tick Count auction sales to use auction prices instead. Right-click a recipe to leave it out, for example when its price looks wrong.",
    } },
    { version = "1.44.1", lines = {
        "Craft Profit: a craft's Value no longer jumps when one auction house scan finds only overpriced listings. It now uses the usual price from your last few days of scans, or today's price when that is lower.",
        "Craft Profit: when an item's price today is three times its usual price or more, its Value is orange with a \"!\" in front. Hover the row to see today's price and the usual one.",
    } },
    { version = "1.44.0", lines = {
        "Craft Profit: a new Return column shows the profit for each copper a craft costs, so the cheapest crafts that earn the most stand out.",
        "Craft Profit: click a column name to sort the list by it, and click it again to reverse the order. An arrow shows which column sorts. Your choice is remembered.",
    } },
    { version = "1.43.3", lines = {
        "Craft Profit: the profession you pick in its dropdown stays picked. Crafting, a skill-up or a bag change no longer switches it back to the profession the window has open.",
    } },
    { version = "1.43.2", lines = {
        "Craft Profit: the top of its page in the Professions window has more room: the profession dropdown, scan time and Show all sit centred in the header, and the column names no longer touch the line under it.",
    } },
    { version = "1.43.1", lines = {
        "Craft Profit: on its page in the Professions window, the profession dropdown no longer sits under the round portrait in the top left corner.",
    } },
    { version = "1.43.0", lines = {
        "Settings are regrouped by what they change, under three headers: On Screen (Action Bars, Chat, Combat, Gimmicks, Leveling, Minimap, Nameplates, Party & Raid, Reminders, Tooltips), Items & Professions (Bags & Bank, Character & Gear, Professions), and Setup (Game Settings, Layout, Scarlet UI). Each game version lists only the pages it has. Your settings are kept.",
        "Each feature's own switch now heads its options, which sit indented under it, and a page's name turns grey while everything on it is off. The Enable switch at the top of each page is gone, except on Reminders: anything one had turned off stays off until you turn it back on with its own switch.",
    } },
    { version = "1.42.3", lines = {
        "Shorter tooltips and option descriptions.",
    } },
    { version = "1.42.2", lines = {
        "Gear sets: each set in the Equipment Manager now has its own two small buttons while the bank is open, beside the set's name: the bag takes that set's items out of the bank, the coins put the ones in your bags away. No need to select the set first, and clicking them never equips it.",
        "Hover a button to see how many items it will move. A dimmed button has nothing to move.",
    } },
    { version = "1.42.1", lines = {
        "Gear sets: the To Bags and To Bank buttons are now inside the Equipment Manager, at the bottom of the gear set list, where other add-ons can't cover them. They show while the bank is open.",
    } },
    { version = "1.42.0", lines = {
        "Gear sets: with the bank open, the Equipment Manager on your character window gets To Bags and To Bank buttons under it. Select a set and press To Bags to take all of its items out of the bank, or To Bank to put the ones in your bags away. Gear you are wearing stays on.",
        "If there isn't room for everything, what fits is moved and chat says how many items were left behind. Hover a button to see how many items it will move.",
    } },
    { version = "1.41.0", page = "remindersSettings", lines = {
        "Reminder bar: flasks now have their own Flask icon beside the Elixir icon, so you can drink a flask and an elixir without picking from one list. Turn each off on its own with Flasks and Elixirs on the Reminders page.",
        "On Burning Crusade and later, where a flask replaces your elixirs, the bar asks for one or the other, never both: the flask first, and no flask while an elixir is active.",
    } },
    { version = "1.40.1", page = "remindersSettings", lines = {
        "Reminder bar: the new Bar Anchor setting on the Reminders page picks which end of the bar stays put as icons come and go. Left keeps the Buffs/Camp switch at the left and the icons grow to the right, Right keeps it at the right and they grow to the left, and Center works as before. The bar doesn't move when you change it.",
    } },
    { version = "1.40.0", page = "generalSettings.interface.talents", lines = {
        "Talent build guide: the Talent Build popup now also takes a build copied as plain text from Wowhead's Forever talent calculator. Talents are found by their names, so the text must be in your game's language. Lines it can't match are listed, and the rest is saved. Links still work. Press Save to save: Enter now starts a new line.",
    } },
    { version = "1.39.3", lines = {
        "Talent build guide: Save now closes the link popup once your build is saved. If the link can't be used, the popup stays open with the reason so you can fix it.",
    } },
    { version = "1.39.2", lines = {
        "Raid frames (WoW Forever): fixed party frames sometimes not showing at all after joining a party or a group change in combat. If it ever happens again, the frames now try to bring themselves back once combat ends.",
        "The raid frames' warning about missing frames no longer shows when you are alone in a group, and it now names your group type and size.",
    } },
    { version = "1.39.1", lines = {
        "Talent build guide: the dark background of the steps list and the link popup no longer pokes out past their gold border.",
    } },
    { version = "1.39.0", page = "remindersSettings", lines = {
        "Warlocks: two new icons on the reminder bar cast your highest rank of Create Healthstone and Create Soulstone while you carry no Healthstone or Soulstone, and hide once you have one. They only show while you have a Soul Shard to make it with. Turn them off with Healthstone and Soulstone on the Reminders page.",
    } },
    { version = "1.38.2", page = "generalSettings.interface.talents", lines = {
        "Talent build guide: quieter talent window. The level and rank numbers on the talents are gone. The next one to learn glows gold (one for each unspent point), the next three steps get a small numbered dot (1, 2, 3, as in the list), and the other build talents only a thin dim border, so you can tell your next step without reading the list.",
        "The list beside the window now numbers the steps in order instead of guessing levels, and says \"now\" only when you have an unspent point for that talent.",
    } },
    { version = "1.38.1", lines = {
        "Talent build guide: Warlock links from Wowhead's Forever talent calculator are no longer refused as not matching your talent trees. When a link really doesn't match, the message now names the tree and what's wrong.",
    } },
    { version = "1.38.0", page = "generalSettings.interface.talents", lines = {
        "Talent build guide: paste a link from Wowhead's Forever talent calculator into the new Talent Build button on the talent window. The talents the build wants are highlighted, the next one to learn stands out, and a list beside the window shows the levels to come. Each specialization tab keeps its own build. Turn it off with Talent Build Guide on the Character & Gear page.",
    } },
    { version = "1.37.2", page = "generalSettings.interface.leveling", lines = {
        "The rested XP reminder window now lists every character with rested XP to use instead of stopping at five. A long list scrolls. Turn it off with Rested XP Reminder on the Leveling page.",
    } },
    { version = "1.37.1", page = "generalSettings.interface.leveling", lines = {
        "The rested XP reminder at login is now a small window instead of a chat message. Drag it out of the way, or close it with the X or Escape. Turn it off with Rested XP Reminder on the Leveling page.",
    } },
    { version = "1.37.0", page = "generalSettings.interface.leveling", lines = {
        "When you log in, Scarlet UI shows a small window listing your other characters below the level cap with at least half a level of rested XP, most rested first, so you know who to play. Turn it off with Rested XP Reminder on the Leveling page.",
    } },
    { version = "1.36.0", page = "remindersSettings", lines = {
        "Mages: two new icons on the reminder bar cast your highest rank of Conjure Food and Conjure Water while your bags hold fewer stacks than you want, and hide once you have enough. Set how many stacks with Conjured Food Stacks (1 by default) and Conjured Water Stacks (3 by default) on the Reminders page; 0 turns one off. Only food and water from your current rank count.",
    } },
    { version = "1.35.8", page = "bankCacheSettings", lines = {
        "Characters: the rested XP shown for offline characters now counts the Well Rested legacy talent, which fills rested XP faster and raises its cap. Log in once on each character so its rank is saved.",
    } },
    { version = "1.35.7", lines = {
        "Fixed a Lua error (ItemLevel.lua) when inspecting some players, where the item level and enchant text now stay blank instead of erroring.",
    } },
    { version = "1.35.6", page = "chatModuleSettings", lines = {
        "Fixed chat errors in dungeons and raids (HistoryKeeper.lua) that stopped channel messages from showing.",
        "Manage Chat now asks for a reload after it opens a new Loot, Trade or LFG tab; the tab fills in after the reload.",
    } },
    { version = "1.35.5", page = "bagModuleSettings.highlightSettings", lines = {
        "Highlight Cheapest Item no longer outlines soulbound items with a Use effect that aren't used up, such as a sleeping bag. Gray junk is still outlined.",
    } },
    { version = "1.35.4", lines = {
        "Better LFG: the Exclude classes filter has an All option at the top that ticks or clears every class at once.",
    } },
    { version = "1.35.2", page = "bagModuleSettings.highlightSettings", lines = {
        "Highlight Cheapest Item no longer outlines spell reagents such as Runes of Teleportation, Symbols of Kings, candles and Soul Shards.",
    } },
    { version = "1.35.0", page = "remindersSettings", lines = {
        "New elixir reminder: while your bags hold an elixir or flask whose buff you don't have, an icon shows on the reminder bar. Right-click it to drink; it then shows the next one, and hides once they are all active. A second flask is never offered while one is up. Switch it off with Elixirs and Flasks on the Reminders page.",
    } },
    { version = "1.34.1", lines = {
        "Notes in this window about a setting now have a button that opens it.",
    } },
    { version = "1.33.0", page = "remindersSettings", lines = {
        "New SUI Bandage macro, next to the potion macros: it uses the best bandage in your bags that your First Aid skill allows, on yourself. Battleground bandages count only inside their battleground. Turn it on with Bandage Macro on the Reminders page.",
    } },
    { version = "1.32.0", page = "generalSettings.shortcuts", lines = {
        "This window. After an update Scarlet UI lists what changed, once per account. The What's New button in the settings brings it back, and the box below turns it off.",
    } },
}

-- Shown above the notes the first time an account sees the window (every
-- install from before it) and whenever it is opened by hand: things Scarlet UI
-- does unasked that a player might blame on another add-on. Each row shows
-- only while its feature is on, and only where this client has its settings
-- page (`page`, an option group path); its button opens that page.
local SURPRISES = {
    {
        page = "generalSettings.interface.combat",
        on = function(self, db)
            return self.UpdateSwingOnlyBars and (db.swingMainHandOnlyWhileSwinging
                or db.swingOffHandOnlyWhileSwinging or db.swingRangedOnlyWhileSwinging)
        end,
        text = "Swing timer bars are hidden between swings. Untick the Only While Swinging boxes to keep them showing.",
    },
    {
        page = "generalSettings.interface.combat",
        on = function(self, db) return self.hunterDeadZoneOverlay and db.hunterDeadZone end,
        text = "The ranged swing timer shows where your enemy target stands: blue \"Melee\", red \"Dead zone\" (too far for melee, too close for Auto Shot) or green \"Ranged\". Untick Hunter Dead Zone.",
    },
    {
        page = "CVarModuleSettings",
        on = function(_, db) return db.CVarModule.enabled end,
        text = "Game settings such as the raid frame options, mouseover casting and threat display are copied to your other characters. Turn off Enable CVar Overrides to give each its own again.",
    },
    {
        page = "generalSettings.tracking",
        on = function(_, db) return db.trackingModule.alwaysOn[2580] or db.trackingModule.alwaysOn[2383] end,
        text = "Find Minerals and Find Herbs are turned on at login, and a character with both swaps between them every few seconds. Untick Always Find Minerals or Always Find Herbs.",
    },
    {
        page = "fishingSettings",
        on = function(_, db) return db.fishingModule.enabled and (db.fishingModule.key or "") ~= "" end,
        text = function(_, db)
            return "With a fishing pole in your main hand, " .. (GetBindingText and GetBindingText(db.fishingModule.key) or db.fishingModule.key)
                .. " casts Fishing and hooks the bobber" .. (db.fishingModule.autoLure and ", applying a lure first" or "")
                .. ". Turn off Fishing Mode, or pick another key."
        end,
    },
    {
        page = "betterLFGSettings",
        on = function(_, db) return db.betterLFG and db.betterLFG.enabled end,
        text = "The Looking for Group list is sorted so players and groups that fit your missing roles come first, with filters above it. Turn off Better LFG for Blizzard's list.",
    },
    {
        page = "actionBarTogglesSettings",
        on = function(_, db) return db.actionBarToggles.enabled end,
        text = "Which extra action bars are shown is shared: turning on a bar on one character turns it on for all. Turn off Share Across Characters, or untick a bar.",
    },
    {
        page = "chatModuleSettings",
        on = function(_, db) return db.chatModule.enabled end,
        text = function(_, db)
            return "Chat gets Loot and Trade tabs, every tab's font is kept at size " .. db.chatModule.fontSize
                .. ", and names are colored by class. Turn off Manage Chat to stop it."
        end,
    },
    {
        page = "nameplatesModuleSettings",
        on = function(_, db) return db.nameplatesModule and db.nameplatesModule.enabled end,
        text = function(self)
            return "Enemy nameplates are colored by who holds aggro and show your threat as a number"
                .. (self.retail and "" or ", with class colors and buff and debuff icons") .. ". Turn off Nameplates."
        end,
    },
    {
        page = "bagModuleSettings.highlightSettings",
        on = function(_, db) return db.highlightCheapestItem end,
        text = "The least valuable item in your bags gets an outline, as the one to sell when they fill up. Untick Highlight Cheapest Item.",
    },
}

local ICON = "Interface\\Icons\\INV_Misc_Note_01"
local WIDTH, MAX_BODY = 520, 400
local BUTTON_HEIGHT, TEXT_TOP = 22, 4 -- a link row's button, and its text's offset
local frame, intro, scroll, body, optOut
local pools = { header = {}, line = {}, link = {} }
local waitForCombat

-- "1.2.10" -> 1, 2, 10; nil when it isn't one.
local function Parts(version)
    local a, b, c = tostring(version):match("^(%d+)%.(%d+)%.(%d+)")
    if a then return tonumber(a), tonumber(b), tonumber(c) end
end

-- Whether version `a` is newer than `b`; nothing is older than any version.
local function Newer(a, b)
    if b == nil then return true end
    local a1, a2, a3 = Parts(a)
    local b1, b2, b3 = Parts(b)
    if not (a1 and b1) then return false end
    if a1 ~= b1 then return a1 > b1 end
    if a2 ~= b2 then return a2 > b2 end
    return a3 > b3
end

local function Value(v, db)
    if type(v) == "function" then return v(ScarletUI, db) end
    return v
end

-- What to show: the surprises (all, or none) and the NOTES entries newer than
-- `seen` up to `current` (every entry when `all`).
local function Content(seen, current, all)
    local db, surprises, notes = ScarletUI.db.global, {}, {}
    if all or seen == nil then
        for _, row in ipairs(SURPRISES) do
            local name = row.on(ScarletUI, db) and ScarletUI:SettingsLinkName(row.page)
            if name then surprises[#surprises + 1] = { text = Value(row.text, db), page = row.page, button = name } end
        end
    end
    for _, entry in ipairs(NOTES) do
        if all or (Newer(entry.version, seen) and not Newer(entry.version, current)) then notes[#notes + 1] = entry end
    end
    return surprises, notes
end

local function Text(parent, font, width)
    local text = parent:CreateFontString(nil, "ARTWORK", font)
    text:SetJustifyH("LEFT")
    text:SetWidth(width)
    return text
end

local MAKE = {
    header = function() return Text(body, "GameFontNormal", WIDTH - 72) end,
    line = function() return Text(body, "GameFontHighlight", WIDTH - 86) end,
    link = function()
        local row = CreateFrame("Frame", nil, body)
        row.label = Text(row, "GameFontHighlight", WIDTH - 224)
        row.label:SetPoint("TOPLEFT", 0, -TEXT_TOP)
        row.rest = Text(row, "GameFontHighlight", WIDTH - 72) -- what doesn't fit beside the button
        row.button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        row.button:SetSize(140, BUTTON_HEIGHT)
        row.button:SetPoint("TOPRIGHT", 0, 0)
        row.button:SetScript("OnClick", function()
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            ScarletUI:OpenSettingsPage(row.page)
        end)
        return row
    end,
}

-- The next unused region of a kind, placed at `y` in the scroll child.
local used
local function Next(kind, y, x)
    used[kind] = used[kind] + 1
    local pool = pools[kind]
    local region = pool[used[kind]] or MAKE[kind]()
    pool[used[kind]] = region
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", x or 0, -y)
    region:Show()
    return region
end

-- Shows `text` as one paragraph in `narrow` (the label beside the button) and
-- `wide` (under it, the row's full width): `narrow` takes as many whole words
-- as fit on the lines beside the button, `wide` the rest, a line's spacing
-- below. Text that fits beside the button stays in `narrow`. Measured with the
-- font string itself, so it follows the client's font. Returns the height.
local function Wrap(narrow, wide, text)
    local spacing = narrow:GetSpacing() or 0
    narrow:SetText("X")
    local step = narrow:GetStringHeight() + spacing
    -- A line starting above the button's bottom edge is beside it.
    local beside = math.max(1, math.ceil((BUTTON_HEIGHT - TEXT_TOP) / step))
    narrow:SetText(text)
    local words = {} -- where each word starts and ends
    for first, last in text:gmatch("()%S+()") do words[#words + 1] = { first, last } end
    if narrow:GetNumLines() <= beside or #words < 2 then
        wide:Hide()
        return narrow:GetStringHeight()
    end
    -- The most words that fit: the first always counts, all of them don't.
    local fit, over = 1, #words
    while over - fit > 1 do
        local mid = math.floor((fit + over) / 2)
        narrow:SetText(text:sub(1, words[mid][2] - 1))
        if narrow:GetNumLines() <= beside then fit = mid else over = mid end
    end
    narrow:SetText(text:sub(1, words[fit][2] - 1))
    local top = narrow:GetStringHeight() + spacing
    wide:SetText(text:sub(words[fit + 1][1]))
    wide:ClearAllPoints()
    wide:SetPoint("TOPLEFT", narrow, "TOPLEFT", 0, -top)
    wide:Show()
    return top + wide:GetStringHeight()
end

-- A text with a button opening `page`, at `y`; returns its height.
local function Link(y, x, text, page, button)
    local row = Next("link", y, x)
    row.page = page
    row.label:SetWidth(WIDTH - 224 - (x or 0)) -- a 12px gap to the button, indented or not
    row.rest:SetWidth(WIDTH - 72 - (x or 0))
    row.button:SetText(button)
    local height = math.max(26, TEXT_TOP + Wrap(row.label, row.rest, text)) + 10
    row:SetSize(WIDTH - 72 - (x or 0), height)
    return height
end

local function Render(surprises, notes, auto)
    used = { header = 0, line = 0, link = 0 }
    intro:SetText(auto and "Scarlet UI was updated. Here is what changed since you last saw this window."
        or "What changed in recent versions of Scarlet UI, and what it does that you may not know about.")
    local y = 0
    if #surprises > 0 then
        Next("header", y):SetText("Things Scarlet UI does that you may not know about")
        y = y + 22
        for _, s in ipairs(surprises) do
            y = y + Link(y, nil, s.text, s.page, s.button)
        end
        y = y + 8
    end
    for _, entry in ipairs(notes) do
        Next("header", y):SetText("Version " .. entry.version)
        y = y + 22
        for i, text in ipairs(entry.lines) do
            local page = type(text) == "table" and text.page or i == 1 and entry.page
            text = "- " .. (type(text) == "table" and text[1] or text)
            local name = page and ScarletUI:SettingsLinkName(page)
            if name then
                y = y + Link(y, 12, text, page, name) - 4
            else
                local line = Next("line", y, 12)
                line:SetText(text)
                y = y + line:GetStringHeight() + 6
            end
        end
        y = y + 8
    end
    for kind, pool in pairs(pools) do
        for i = used[kind] + 1, #pool do pool[i]:Hide() end
    end
    body:SetHeight(math.max(y, 1))
    local view = math.min(math.max(y, 40), MAX_BODY)
    frame:SetHeight(70 + view + 50)
    scroll:SetVerticalScroll(0)
    optOut:SetChecked(not ScarletUI.db.global.whatsNew)
end

local function Build()
    frame = CreateFrame("Frame", "ScarletUIWhatsNew", UIParent, "PortraitFrameTemplate")
    frame:SetWidth(WIDTH)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()
    tinsert(UISpecialFrames, "ScarletUIWhatsNew") -- Escape closes it
    -- The template's X calls HideUIPanel, which refuses addon code in combat.
    if frame.CloseButton then frame.CloseButton:SetScript("OnClick", function() frame:Hide() end) end
    local title = "What's New in Scarlet UI"
    if frame.SetTitle then frame:SetTitle(title) else frame.TitleText:SetText(title) end
    if frame.SetPortraitToAsset then frame:SetPortraitToAsset(ICON) else SetPortraitToTexture(frame.portrait, ICON) end

    intro = Text(frame, "GameFontHighlight", WIDTH - 92)
    intro:SetPoint("TOPLEFT", 72, -34)

    scroll, body = ScarletUI.CreateScroller(frame)
    scroll:SetPoint("TOPLEFT", 20, -70)
    scroll:SetPoint("BOTTOMRIGHT", -40, 50) -- room for the scroll bar
    body:SetWidth(WIDTH - 60)

    optOut = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    optOut:SetSize(26, 26)
    optOut:SetPoint("BOTTOMLEFT", 16, 12)
    optOut:SetScript("OnClick", function(self)
        local off = self:GetChecked() and true or false
        PlaySound(off and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
        ScarletUI.db.global.whatsNew = not off
        LibStub("AceConfigRegistry-3.0"):NotifyChange("ScarletUI")
    end)
    local label = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    label:SetPoint("LEFT", optOut, "RIGHT", 2, 0)
    label:SetText("Don't show What's new after updates")

    local close = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    close:SetSize(110, 22)
    close:SetPoint("BOTTOMRIGHT", -16, 14)
    close:SetText("Close")
    close:SetScript("OnClick", function() frame:Hide() end)

    frame:SetScript("OnShow", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN) end)
    frame:SetScript("OnHide", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end)
end

local function Open(surprises, notes, auto)
    if not frame then Build() end
    Render(surprises, notes, auto)
    frame:Show()
    frame:Raise()
end

-- On demand (/sui whatsnew, the /sui button): everything, opt-out or not.
function ScarletUI:ShowWhatsNew()
    Open(Content(nil, nil, true))
end

-- After the loading screen: show what is new once, record the version as seen.
function ScarletUI:CheckWhatsNew()
    local db = self.db.global
    local current = self.AddOnVersion()
    if not Parts(current) then return end
    -- A fresh install has the welcome window; it starts counting from here.
    if db.welcome == "pending" then
        db.whatsNewSeen = current
        return
    end
    if not db.whatsNew or db.CVarModule.onboarding ~= "done" then return end
    local seen = db.whatsNewSeen
    if seen ~= nil and not Newer(current, seen) then return end
    if self:InCombat() then
        waitForCombat = true
        return
    end
    db.whatsNewSeen = current
    local surprises, notes = Content(seen, current)
    if #notes > 0 then Open(surprises, notes, true) end
end

function ScarletUI:SetupWhatsNew()
    if self.whatsNewEventsRegistered then return end
    self.whatsNewEventsRegistered = true
    self:RegisterEventHandler("PLAYER_ENTERING_WORLD", function()
        C_Timer.After(2, function() ScarletUI:CheckWhatsNew() end)
    end)
    self:RegisterEventHandler("PLAYER_REGEN_ENABLED", function()
        if waitForCombat then
            waitForCombat = nil
            ScarletUI:CheckWhatsNew()
        end
    end)
end

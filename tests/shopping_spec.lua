-- Run from the repository root: luajit tests/shopping_spec.lua
-- The objective tracker's lines and the merchant's Reagents tab, with the whole addon loaded: what they show
-- follows the client's prices, bags and merchant through the plan.
local Client = dofile("tests/client.lua")
local equal = Client.equal
local function noop() end

local BANDAGE, HEAVY, SILK = 1, 2, 3
local BOOK = 5000
local FIRST_AID = 129

-- First Aid in miniature: a known bandage, a better one to train at 40, and Journeyman from 50. A fresh copy for
-- each client, so a spec that changes one leaves the next as it was.
local function Fixture()
	return {
		Thresholds = { [BANDAGE] = { 1, 30, 45, 60 }, [HEAVY] = { 40, 50, 75, 100 } },
		RecipeData = {
			[BANDAGE] = { skillLine = FIRST_AID, reagents = { { itemID = SILK, quantity = 1 } } },
			[HEAVY] = { skillLine = FIRST_AID, reagents = { { itemID = SILK, quantity = 2 } } },
		},
		TrainerFees = { [HEAVY] = { 100, 40 } },
		TrainerRanks = { [FIRST_AID] = { { 150, 500, 50, 0 } } },
		ItemSellPrices = {},
		GatheredBy = {},
		VendorPrices = {},
		ProfessionTrainers = {},
	}
end

-- Count writes to Auctionator, including an identical replacement of a list.
local function AuctionatorLists(client)
	local api = client.G.Auctionator.API.v1
	client.listWrites = 0
	local create = api.CreateShoppingList
	api.CreateShoppingList = function(caller, name, searches)
		client.listWrites = client.listWrites + 1
		create(caller, name, searches)
	end
end

local c = Client.load({
	saved = { routeTargets = { [FIRST_AID] = 80 }, trackedProfessions = { [FIRST_AID] = true } },
	data = Fixture(),
})
AuctionatorLists(c)
local ns = c.ns
ns.SetCollectMode("gather")
local module = c.G.SkillUpForeverObjectiveTracker
equal(c.host.IsAttached(module), false, "the section waits for the world to load")
c.EnterWorld()
c.Advance(0)
equal(c.host.IsAttached(module), true, "then joins the shared host")
-- ForeverCore's own quest section attaches to the shared host too; this is about the addon's module keeping one place.
local attached = 0
for _, tracked in ipairs(c.tracker) do
	if tracked == module then
		attached = attached + 1
	end
end
equal(attached, 1, "and keeps its place through native initialization")

c.level = 20
c.spells[HEAVY] = "Heavy Linen Bandage"
c.items[SILK] = { name = "Linen Cloth" }
c.known[BANDAGE] = true
c.auction[SILK] = 10
c.professions = { { name = "First Aid", rank = 40, max = 75, id = 129 } }

-- Heavy Linen Bandage is certain at 40 where the bandage's falling chance already costs more a
-- point, so the plan trains it at once: the tracker leads with the page's first training step.
local lines = c.Tracker()[1].lines
local walked = ns.PlanRoute(ns.RouteProfessions()[129]).steps
equal(walked[1].training and walked[1].training.recipeID, HEAVY, "the route page trains the recipe first")
equal(walked[3].rank and walked[3].rank.name, "Journeyman", "and the rank after")
equal(lines[1].key, "Train", "the tracker leads with training")
equal(lines[1].text, "Train Heavy Linen Bandage at 40 |cff808080(+1 more to train)|r", "the same training")
equal(lines[2].key, SILK, "then the reagent still missing")

ns.db.showTracker = false
ns.Changed("settings")
equal(#c.Tracker(), 0, "hiding the tracker removes every profession block")
equal(ns.db.trackedProfessions[129], true, "hiding keeps the profession tracked")
equal(ns.db.routeTargets[129], 80, "hiding keeps the profession target")
ns.db.showTracker = true
ns.Changed("settings")
equal(#c.Tracker(), 1, "showing restores the tracked profession")

-- Reagents in the bank count as held until the bags and bank are split (#1243): then only the bags do.
c.bank[SILK], c.bags[SILK] = 3, 1
ns.Changed("bags")
local function SilkLine()
	for _, line in ipairs(c.Tracker()[1].lines) do
		if line.key == SILK then
			return line.text
		end
	end
end
local combined = SilkLine()
equal(combined:match("^(%d+)/"), "4", "the tracker counts the bags and bank together")
ns.db.combineBank = false
ns.Changed("settings")
equal(SilkLine():match("^(%d+)/"), "1", "split, it counts only the bags")
ns.db.combineBank = true
c.bank[SILK], c.bags[SILK] = nil, nil
ns.Changed("settings")

-- A rank no trainer teaches comes from a book (#121): the tracker's line points at a vendor, not a trainer.
local trainerRanks = ns.TrainerRanks[129]
ns.TrainerRanks[129], ns.RankBooks[129] = {}, { { 150, BOOK, 500, 50, 0 } }
c.known[HEAVY] = true
c.professions[1].rank = 74
c.items[BOOK] = { name = "Journeyman's Handbook" }
ns.Changed("fees")
lines = c.Tracker()[1].lines
equal(lines[1].key, "Train", "the book leads")
equal(lines[1].text, "Buy and read Journeyman's Handbook at 50", "bought and read")
ns.TrainerRanks[129], ns.RankBooks[129] = {}, nil

-- Journeyman from a quest instead: hovering the tracker's line names the quest giver.
local hovered = {}
local nearestForRank, addNearest = ns.NearestForRank, ns.AddNearest
ns.NearestForRank = function()
	return 77, "Quest giver"
end
ns.AddNearest = function()
	hovered[#hovered + 1] = "nearest"
end
ns.RankQuests = { [129] = { { 150, 9001, 50, 0, "A" }, { 150, 9002, 50, 0, "H" } } }
ns.Changed("fees")
lines = c.Tracker()[1].lines
equal(lines[1].text, "Complete the Journeyman quest at 50", "the quest leads")
lines[1].frame.scripts.OnEnter(lines[1].frame)
equal(table.concat(hovered, " "), "nearest", "its tooltip names the giver")
ns.RankQuests, hovered = nil, {}
ns.RankBooks[129] = { { 150, BOOK, 500, 50, 0 } }
ns.Changed("fees")
lines = c.Tracker()[1].lines
lines[1].frame.scripts.OnEnter(lines[1].frame)
equal(table.concat(hovered, " "), "nearest", "a book's line names its seller")
ns.NearestForRank, ns.AddNearest = nearestForRank, addNearest
ns.TrainerRanks[129], ns.RankBooks[129] = trainerRanks, nil
c.known[HEAVY] = nil
c.professions[1].rank = 40
ns.Changed("fees")

-- Auctionator loses the only price there was: the scan reaches the tracker, which redraws to say why
-- nothing can be crafted, not that the reagents are in hand.
local redraws = module.dirty or 0
c.auction[SILK] = nil
c.AuctionatorScan()
equal(module.dirty, redraws + 1, "a price change redraws the tracker once")
lines = c.Tracker()[1].lines
equal(#lines, 1, "one line")
equal(lines[1].key, "Blocked", "a blocked route says so")
equal(
	lines[1].text,
	"Auctionator hasn't seen these reagents yet: scan the auction house with it to price them.",
	"with the route page's reason"
)
c.auction[SILK] = 10
c.AuctionatorScan()

-- The Reagents tab lists whole stacks and directs purchases to the Merchant tab.
local function Needed()
	return ns.TrackedNeeds()[1].items[1].need
end
c.bags[SILK] = Needed() - 7
c.money = 10000
c.items[SILK].icon = 1234
c.merchant = { { itemID = SILK, name = "Linen Cloth", price = 100, stackCount = 5 } }
c.Fire("MERCHANT_SHOW")
c.Advance(0)
local tab = rawget(c.G, "SkillUpForeverMerchantTab")
local page = rawget(c.G, "SkillUpForeverMerchantPage")
equal(tab ~= nil, true, "the merchant window has a Reagents tab")
equal(tab.parent, c.G.MerchantFrame, "a Reagents tab belongs to the merchant window")
equal(tab.text, "Reagents", "named for the reagents")
equal(tab.template, "PanelTabButtonTemplate", "in the template the merchant's own tabs inherit")
-- It sits in the merchant's row exactly as its own tabs do: after Buyback, at the same gap.
local tabAnchor = tab.points[1]
equal(tabAnchor[1], "LEFT", "the Reagents tab follows the stock tabs")
equal(tabAnchor[2], c.G.MerchantFrameTab2, "after Buyback")
equal(tabAnchor[3], "RIGHT", "from its right edge")
equal(tabAnchor[4], -16, "at the stock tabs' own gap")
equal(tabAnchor[5], 0, "on the same line")
equal(tab.shown, true, "a known merchant stack shows the tab")
equal(page.shown, false, "its page waits for the tab")
-- A wider merchant layout can create extra stock slots after the Reagents tab has been built.
c.G.MerchantFrame:SetSize(660, 444)
for index = 13, 20 do
	c.G.CreateFrame("Frame", "MerchantItem" .. index, c.G.MerchantFrame)
end
tab.scripts.OnClick(tab)
equal(page.shown, true, "selecting the tab shows the page")
equal(tab.selected, true, "with the template's selected tab art")
equal(tab.Left.shown, false, "the unselected left piece goes")
equal(tab.LeftActive.shown, true, "and the active one shows")
for index = 1, 20 do
	equal(c.G["MerchantItem" .. index].alpha, 0, "stock slot " .. index .. " makes way")
end
local pageLeft, pageRight = page.points[2], page.points[1]
equal(pageLeft[2], c.G.MerchantFrame, "the page starts at the merchant frame")
equal(pageLeft[3], "TOPLEFT", "the page starts at its left edge")
equal(pageRight[2], c.G.MerchantFrame, "the page ends at the merchant frame")
equal(pageRight[3], "BOTTOMRIGHT", "the page ends at its right edge")
for index, edge in ipairs({ "TOPLEFT", "TOPRIGHT" }) do
	local point = page.Items[index].frame.points[1]
	equal(point[1], edge, "the column anchors by its outer edge")
	equal(point[2], page, "the column follows the page")
	equal(point[3], edge, "the column follows the corresponding page edge")
end
equal(c.G.MerchantPageText.alpha, 0, "the page row makes way")
equal(c.G.MerchantBuyBackItem.alpha ~= 0, true, "the buyback cell stays in sight, as it stays clickable")
equal(c.G.MerchantFrameTab1.alpha, 0, "the stock tab it came from reads unselected")
local cover = rawget(c.G, "SkillUpForeverMerchantTabCover")
equal(cover.shown, true, "and an unselected copy covers it")
equal(cover.template, "PanelTabButtonTemplate", "the cover is in the merchant's own tab template")
equal(cover.width, c.G.MerchantFrameTab1:GetWidth(), "the cover is the width of the tab it covers")
equal(cover.height, c.G.MerchantFrameTab1:GetHeight(), "and its height")
local cell = page.Items[1]
equal(cell.frame.shown, true, "the first reagent fills a merchant item cell")
equal(cell.name:GetText(), "Linen Cloth", "with its name")
equal(cell.price:GetText(), "200c", "and the cost of whole stacks")
equal(cell.icon, cell.button.icon, "and its icon, from the template's own icon region")
equal(cell.icon.texture, 1234, "with the item's texture")
local hint
for _, child in ipairs(page.children) do
	if child:GetText() == "Buy these items on the Merchant tab." then
		hint = child
		break
	end
end
equal(hint ~= nil, true, "the page says where to buy")
equal(hint.points[2][3], "BOTTOMLEFT", "the hint spans the page from the left")
equal(hint.points[1][3], "BOTTOMRIGHT", "the hint spans the page to the right")
equal(hint.scripts.OnClick, nil, "the hint offers no purchase action")
equal(cell.button.scripts.OnClick, nil, "the reagent cells offer no purchase action")
equal(rawget(c.G, "SkillUpForeverMerchantBuyAll"), nil, "the redundant Buy all control is gone")
c.bags[SILK] = c.bags[SILK] + 5
c.Fire("BAG_UPDATE_DELAYED")
c.Advance(0)
equal(cell.button.Count:GetText(), "5", "the shown quantity follows purchases")
equal(cell.price:GetText(), "100c", "the shown price follows the remaining quantity")
c.bags[SILK] = c.bags[SILK] - 5
c.Fire("BAG_UPDATE_DELAYED")
c.Advance(0)
equal(cell.button.Count:GetText(), "10", "the full quantity is back")
equal(cell.price:GetText(), "200c", "the full stack price is back")
-- Merchant and Buyback work as before: selecting either one hides the page and puts the window back.
c.ClickTab(2)
equal(page.shown, false, "Buyback hides the addon page")
equal(cover.shown, false, "the cover goes with it")
equal(tab.Left.shown, true, "the Reagents tab returns to its unselected art")
equal(tab.LeftActive.shown, false, "with the active piece hidden")
for index = 1, 20 do
	equal(c.G["MerchantItem" .. index].alpha, 1, "stock slot " .. index .. " returns")
end
equal(c.G.MerchantPageText.alpha, 1, "with their page row")
equal(c.G.MerchantFrameTab1.alpha, 1, "and the stock tab comes back")
tab.scripts.OnClick(tab)
equal(c.G.MerchantFrameTab2.alpha, 0, "the selected Buyback tab is the one covered")
cover.scripts.OnClick()
equal(page.shown, false, "the cover returns to Buyback")
equal(c.G.MerchantFrameTab2.alpha, 1, "and uncovers it")
-- Switching tabs keeps the window as it was and reuses the page, so its place in the list is kept.
tab.scripts.OnClick(tab)
c.ClickTab(1)
tab.scripts.OnClick(tab)
equal(rawget(c.G, "SkillUpForeverMerchantPage"), page, "the page is kept across tabs")
equal(c.G.MerchantFrame.width, 660, "switching tabs keeps the window width")
equal(c.G.MerchantFrame.height, 444, "and its height")
-- The player can do without the tab, and its page goes with it.
c.SetSetting("merchantButton", false)
equal(tab.shown, false, "the setting hides the tab")
equal(page.shown, false, "and closes its page")
equal(c.G.MerchantItem1.alpha, 1, "putting the merchant's cells back")
c.SetSetting("merchantButton", true)
c.Advance(0)
equal(tab.shown, true, "and brings it back")
equal(page.shown, false, "with the page still closed")
tab.scripts.OnClick(tab)
equal(#c.purchased, 0, "the addon never calls the protected merchant buy function")
c.bags[SILK] = Needed()
c.Fire("BAG_UPDATE_DELAYED")
c.Advance(0)
equal(tab.shown, false, "the tab hides when the bags cover the tracked need")
equal(page.shown, false, "the vendor page returns when there is nothing to buy")
equal(c.G.MerchantItem20.alpha, 1, "the extra stock slots return too")
c.bags[SILK] = Needed() - 7
c.Fire("BAG_UPDATE_DELAYED")
c.Advance(0)
equal(tab.shown, true, "the tab returns when there is something to buy")
for _, invalid in ipairs({ false, 0, -1 }) do
	c.merchant[1].stackCount = invalid or nil
	c.purchased = {}
	c.Fire("MERCHANT_UPDATE")
	c.Advance(0)
	equal(tab.shown, false, "unknown or invalid stack hides the tab")
	tab.scripts.OnClick(tab)
	equal(page.shown, false, "and cannot open its page")
	equal(#c.purchased, 0, "unknown or invalid stack cannot invent units")
end
c.merchant = nil
c.Fire("MERCHANT_CLOSED")
equal(tab.shown, false, "the tab goes with the merchant")
equal(#c.chat, 0, "and none of it says anything in chat")

-- The Auctionator list of what the tracked route still buys is kept up to date on its own: written
-- once, left alone while the need is the same, and emptied when the bags cover it.
local firstAidName = ns.AuctionListName("First Aid")
equal(firstAidName, "SkillUp: First Aid (Tester Surname-6941)", "the list starts with the profession")
equal(ns.AuctionatorAutoscan(), nil, "an unread option says nothing")
c.auctionAutoscan = false
equal(ns.AuctionatorAutoscan(), false, "the scan-on-open option reads as off")
equal(c.shoppingLists[firstAidName], nil, "gather mode writes no Auctionator list")
equal(ns.KeptAuctionList(FIRST_AID, "First Aid"), nil, "and keeps none to name")
local personalList = { "Personal supplies" }
c.shoppingLists["SkillUp: First Aid"] = personalList
c.shoppingLists["SkillUp: Other-Realm: First Aid"] = personalList
c.player.name = nil
equal(ns.AuctionListName("First Aid"), nil, "an unknown character has no shared fallback list")
ns.SetCollectMode("auction")
equal(c.shoppingLists[firstAidName], nil, "no list is written before identity is ready")
c.player.name = "Tester"
ns.SetCollectMode("auction")
local list = c.shoppingLists[firstAidName]
equal(type(list), "table", "buying keeps an Auctionator list")
equal(ns.KeptAuctionList(FIRST_AID, "First Aid"), firstAidName, "the kept list is the one written")
ns.db.trackedProfessions[FIRST_AID] = false
equal(ns.KeptAuctionList(FIRST_AID, "First Aid"), nil, "an untracked route keeps no list (#860)")
ns.db.trackedProfessions[FIRST_AID] = true
equal(c.shoppingLists["SkillUp: First Aid"], personalList, "the old generic list remains untouched")
equal(c.shoppingLists["SkillUp: Other-Realm: First Aid"], personalList, "another character's list remains untouched")
local realm = c.player.realm
c.player.realm = "OtherRealm"
equal(ns.AuctionListName("First Aid"), "SkillUp: First Aid (Tester-OtherRealm)", "realms have separate list names")
c.player.realm = realm
equal(#list, 1, "with the route's one auction reagent")
equal(list[1], "Linen Clothx" .. (Needed() - ns.Have(SILK)), "and what the route still needs")
c.Fire("BAG_UPDATE_DELAYED")
equal(c.shoppingLists[firstAidName], list, "an unchanged need does not rewrite the list")
local listName = ns.AuctionListName("First Aid")
c.SetSetting("auctionSearch", false)
c.bags[SILK] = 1
c.Fire("BAG_UPDATE_DELAYED")
equal(
	c.shoppingLists[listName][1],
	"Linen Clothx" .. (Needed() - ns.Have(SILK)),
	"hidden Search still updates the list"
)
equal(ns.KeptAuctionList(FIRST_AID, "First Aid"), listName, "hidden Search still names the kept list")
c.G.Auctionator.API.v1.DeleteShoppingList = function(_, name)
	c.shoppingLists[name] = nil
end
c.SetSetting("auctionShoppingLists", false)
equal(c.shoppingLists[listName], nil, "opting out removes this character's list")
equal(c.shoppingLists["SkillUp: First Aid"], personalList, "opting out preserves the generic list")
equal(c.shoppingLists["SkillUp: Other-Realm: First Aid"], personalList, "opting out preserves another character's list")
equal(ns.KeptAuctionList(FIRST_AID, "First Aid"), nil, "the removed list is no longer named")
c.SetSetting("auctionShoppingLists", true)
c.SetSetting("auctionSearch", true)
c.bags[SILK] = Needed()
c.Fire("BAG_UPDATE_DELAYED")
equal(#c.shoppingLists[firstAidName], 0, "a covered need empties the list")
local originalList = c.shoppingLists[firstAidName]
c.bags[SILK] = 0
c.player.name = "Alt"
ns.SetCollectMode("auction")
equal(
	type(c.shoppingLists["SkillUp: First Aid (Alt Surname-6941)"]),
	"table",
	"another character gets its own route list"
)
equal(c.shoppingLists[firstAidName], originalList, "another character cannot rewrite the first list")
c.player.name = "Tester"

-- The key saved records use, which is also the name lists had before the profession came first (#1213).
local FIRST_AID_KEY = "SkillUp: Tester Surname-6941: First Aid"

-- A client tracking First Aid with its one reagent still to buy, for Auctionator's list cases (#714).
local function AuctionClient(saved, past, options)
	local load = {
		saved = saved or { routeTargets = { [FIRST_AID] = 80 }, trackedProfessions = { [FIRST_AID] = true } },
		data = Fixture(),
		past = past,
	}
	for key, value in pairs(options or {}) do
		load[key] = value
	end
	local client = Client.load(load)
	client.level = 20
	client.spells[HEAVY] = "Heavy Linen Bandage"
	client.items[SILK] = { name = "Linen Cloth" }
	client.known[BANDAGE] = true
	client.auction[SILK] = 10
	client.professions = { { name = "First Aid", rank = 40, max = 75, id = FIRST_AID } }
	AuctionatorLists(client)
	return client
end

-- A reload can have a player's list under the old generated name, even when an old
-- SkillUp version recorded a demand signature for that name.
local collision = AuctionClient()
local collisionKey = FIRST_AID_KEY
local collisionName = collision.ns.AuctionListName("First Aid")
collision.ns.db.auctionListSignatures = { [collisionKey] = "3x5" }
local playerSearches = { "Personal supplies" }
collision.shoppingLists[collisionKey] = playerSearches
collision.EnterWorld()
collision.Advance(0)
equal(collision.shoppingLists[collisionKey], playerSearches, "reload preserves an unowned list at the old name")
local ownedName = collision.ns.KeptAuctionList(FIRST_AID, "First Aid")
equal(ownedName, collisionName, "the route still gets a list, under the new name")
local craftingName = collision.ns.AuctionListName("crafting")
collision.shoppingLists[craftingName] = playerSearches
collision.G.Auctionator.API.v1.DeleteShoppingList = function(_, name)
	collision.shoppingLists[name] = nil
end
collision.SetSetting("auctionShoppingLists", false)
equal(collision.shoppingLists[ownedName], nil, "opting out removes the list SkillUp created")
equal(collision.shoppingLists[collisionKey], playerSearches, "opting out preserves the player's list at the old name")
equal(collision.shoppingLists[craftingName], playerSearches, "opting out preserves the player's crafting-named list")

-- An update from before #1067: the old record is only the demand SkillUp last wrote. A list that still holds exactly
-- those searches is SkillUp's own, so it is brought up to date in place rather than left behind next to a "(2)".
local legacy = AuctionClient()
local legacyKey = FIRST_AID_KEY
local legacyName = legacy.ns.AuctionListName("First Aid")
legacy.ns.db.auctionListSignatures = { [legacyKey] = SILK .. "x5" }
legacy.shoppingLists[legacyKey] = { "Linen Clothx5" }
legacy.EnterWorld()
legacy.Advance(0)
equal(legacy.shoppingLists[legacyKey], nil, "an older SkillUp's list leaves its old name")
equal(legacy.shoppingLists[legacyName .. " (2)"], nil, "and gets no second copy")
equal(legacy.ns.KeptAuctionList(FIRST_AID, "First Aid"), legacyName, "the route keeps its list under the new name")
equal(
	legacy.shoppingLists[legacyName][1],
	"Linen Clothx" .. legacy.ns.TrackedNeeds()[1].items[1].need,
	"and that list now holds what the route still needs"
)
equal(type(legacy.ns.db.auctionListSignatures[legacyKey]), "table", "the old record is replaced by an owned one")
equal(legacy.ns.db.auctionListSignatures[legacyKey].name, legacyName, "saved with the new visible name")

-- The same old record with a list the player has since changed: the list is theirs and stays as it is.
local edited = AuctionClient()
local editedKey = FIRST_AID_KEY
local editedName = edited.ns.AuctionListName("First Aid")
edited.ns.db.auctionListSignatures = { [editedKey] = SILK .. "x5" }
edited.shoppingLists[editedKey] = { "Linen Clothx5", "Personal supplies" }
edited.EnterWorld()
edited.Advance(0)
equal(#edited.shoppingLists[editedKey], 2, "a list changed since the old record is left alone")
equal(edited.ns.KeptAuctionList(FIRST_AID, "First Aid"), editedName, "and the route writes its own at the new name")

-- An owned table record under an old "(2)" name is renamed to the new name, with no further copy.
local shifted = AuctionClient()
local shiftedKey = FIRST_AID_KEY
local shiftedName = shifted.ns.AuctionListName("First Aid")
local shiftedOld = shiftedKey .. " (2)"
local shiftedSearches = { "Linen Clothx5" }
shifted.ns.db.auctionListSignatures = {
	[shiftedKey] = { name = shiftedOld, searches = shiftedSearches, signature = "old" },
}
shifted.shoppingLists[shiftedOld] = { unpack(shiftedSearches) }
shifted.EnterWorld()
shifted.Advance(0)
equal(shifted.shoppingLists[shiftedOld], nil, "an owned old (2) list is renamed")
equal(type(shifted.shoppingLists[shiftedName]), "table", "to the new name")
equal(shifted.shoppingLists[shiftedName .. " (2)"], nil, "with no further copy")
equal(shifted.ns.KeptAuctionList(FIRST_AID, "First Aid"), shiftedName, "and the route names the renamed list")

-- An owned table record under the old name is renamed in place; the next unchanged sync writes nothing.
local renamed = AuctionClient()
local renamedKey = FIRST_AID_KEY
local renamedName = renamed.ns.AuctionListName("First Aid")
local renamedNeed = renamed.ns.TrackedNeeds()[1].items[1].need
local renamedSearches = { "Linen Clothx" .. renamedNeed }
renamed.ns.db.auctionListSignatures = {
	[renamedKey] = { name = renamedKey, searches = renamedSearches, signature = SILK .. "x" .. renamedNeed },
}
renamed.shoppingLists[renamedKey] = { unpack(renamedSearches) }
renamed.EnterWorld()
renamed.Advance(0)
equal(renamed.shoppingLists[renamedKey], nil, "the old name is gone")
equal(renamed.shoppingLists[renamedName][1], renamedSearches[1], "the list is renamed in place")
equal(renamed.shoppingLists[renamedName .. " (2)"], nil, "with only one list")
equal(renamed.ns.KeptAuctionList(FIRST_AID, "First Aid"), renamedName, "the route names the renamed list")
equal(renamed.ns.db.auctionListSignatures[renamedKey].name, renamedName, "and the record saves the new name")
renamed.Fire("BAG_UPDATE_DELAYED")
renamed.Advance(0)
equal(renamed.listWrites, 0, "the next sync after a rename writes nothing")

-- Without Auctionator's list manager, or when its rename fails, the old name keeps being updated, with no copy.
local function RenameBlocked(options)
	local client = AuctionClient(nil, nil, options)
	local key = FIRST_AID_KEY
	local name = client.ns.AuctionListName("First Aid")
	local old = { "Personal supplies" }
	client.ns.db.auctionListSignatures = { [key] = { name = key, searches = old, signature = "old" } }
	client.shoppingLists[key] = { unpack(old) }
	local need = client.ns.TrackedNeeds()[1].items[1].need
	client.EnterWorld()
	client.Advance(0)
	return client, key, name, "Linen Clothx" .. need
end

local noManager, noManagerKey, noManagerName, noManagerSearch = RenameBlocked({ auctionatorListManager = false })
equal(noManager.shoppingLists[noManagerKey][1], noManagerSearch, "without a list manager the old name is updated")
equal(noManager.shoppingLists[noManagerName], nil, "and no new name is written")
equal(noManager.shoppingLists[noManagerName .. " (2)"], nil, "and no copy is made")
equal(noManager.ns.KeptAuctionList(FIRST_AID, "First Aid"), noManagerKey, "the route names the old list")

local renameFailed = RenameBlocked({ auctionatorRenameFails = true })
equal(renameFailed.shoppingLists[noManagerKey][1], noManagerSearch, "a failed rename keeps updating the old name")
equal(renameFailed.shoppingLists[noManagerName], nil, "and writes no new name")
equal(renameFailed.shoppingLists[noManagerName .. " (2)"], nil, "and makes no copy")
equal(renameFailed.ns.KeptAuctionList(FIRST_AID, "First Aid"), noManagerKey, "the route names the old list")

-- When the read after a rename fails, where the list is stays unknown, so nothing is written at either name.
local unread = AuctionClient()
unread.ns.db.auctionListSignatures = {
	[FIRST_AID_KEY] = { name = FIRST_AID_KEY, searches = { "Linen Clothx5" }, signature = "old" },
}
unread.shoppingLists[FIRST_AID_KEY] = { "Linen Clothx5" }
local unreadName = unread.ns.AuctionListName("First Aid")
local unreadApi = unread.G.Auctionator.API.v1
local readItems = unreadApi.GetShoppingListItems
unreadApi.GetShoppingListItems = function(caller, name)
	if name == unreadName and unread.shoppingLists[name] then
		error("Auctionator is busy")
	end
	return readItems(caller, name)
end
unread.EnterWorld()
unread.Advance(0)
equal(unread.listWrites, 0, "an unread rename writes no second list")
equal(unread.shoppingLists[FIRST_AID_KEY], nil, "and does not bring the old name back")

-- A taken new name sends SkillUp's list to its first free "(2)" name and leaves the taken list untouched.
local taken = AuctionClient()
local takenKey = FIRST_AID_KEY
local takenName = taken.ns.AuctionListName("First Aid")
taken.ns.db.auctionListSignatures = {
	[takenKey] = { name = takenKey, searches = { "Linen Clothx5" }, signature = "old" },
}
taken.shoppingLists[takenKey] = { "Linen Clothx5" }
taken.shoppingLists[takenName] = playerSearches
taken.EnterWorld()
taken.Advance(0)
equal(taken.shoppingLists[takenName], playerSearches, "a taken new name is untouched")
equal(type(taken.shoppingLists[takenName .. " (2)"]), "table", "the route takes the first free new name")
equal(taken.shoppingLists[takenKey], nil, "and leaves its old name")
equal(taken.ns.KeptAuctionList(FIRST_AID, "First Aid"), takenName .. " (2)", "the route names that copy")

-- The crafting list from a direct search is renamed the same way.
local crafting = AuctionClient()
local craftingKey = "SkillUp: Tester Surname-6941: crafting"
local craftingVisible = crafting.ns.AuctionListName("crafting")
crafting.ns.db.auctionListSignatures = {
	[craftingKey] = { name = craftingKey, searches = { "Linen Clothx1" }, signature = "old" },
}
crafting.shoppingLists[craftingKey] = { "Linen Clothx1" }
crafting.ns.WriteOwnedAuctionList("crafting", { "Linen Clothx1" }, "old")
equal(crafting.shoppingLists[craftingKey], nil, "the old crafting name is gone")
equal(crafting.shoppingLists[craftingVisible][1], "Linen Clothx1", "and the crafting list is renamed in place")

-- A legacy demand holding an item the route no longer needs waits for its name, then updates the list in place.
local OLD_ITEM = 99
local lateLegacy = AuctionClient()
local lateLegacyKey = FIRST_AID_KEY
local lateLegacyName = lateLegacy.ns.AuctionListName("First Aid")
lateLegacy.ns.db.auctionListSignatures = { [lateLegacyKey] = OLD_ITEM .. "x5" }
lateLegacy.shoppingLists[lateLegacyKey] = { "Wool Clothx5" }
lateLegacy.EnterWorld()
lateLegacy.Advance(0)
equal(lateLegacy.listWrites, 0, "the sync waits for a legacy item's name before touching the list")
equal(lateLegacy.shoppingLists[lateLegacyName .. " (2)"], nil, "no second list is written while waiting")
lateLegacy.items[OLD_ITEM] = { name = "Wool Cloth" }
lateLegacy.LoadItemData(OLD_ITEM)
equal(lateLegacy.shoppingLists[lateLegacyKey], nil, "a late legacy name renames the old list")
equal(lateLegacy.shoppingLists[lateLegacyName .. " (2)"], nil, "and makes no copy")
equal(
	lateLegacy.shoppingLists[lateLegacyName][1],
	"Linen Clothx" .. lateLegacy.ns.TrackedNeeds()[1].items[1].need,
	"with the route's current need"
)
equal(type(lateLegacy.ns.db.auctionListSignatures[lateLegacyKey]), "table", "and upgrades the legacy record")

-- When the route now needs nothing, an untouched legacy list is emptied in place and a player-edited one stays.
local emptyLegacy = AuctionClient()
local emptyLegacyKey = FIRST_AID_KEY
local emptyLegacyName = emptyLegacy.ns.AuctionListName("First Aid")
emptyLegacy.bags[SILK] = emptyLegacy.ns.TrackedNeeds()[1].items[1].need
emptyLegacy.ns.db.auctionListSignatures = { [emptyLegacyKey] = OLD_ITEM .. "x5" }
emptyLegacy.shoppingLists[emptyLegacyKey] = { "Wool Clothx5" }
emptyLegacy.EnterWorld()
emptyLegacy.Advance(0)
equal(emptyLegacy.listWrites, 0, "emptying a legacy list also waits for its item name")
emptyLegacy.items[OLD_ITEM] = { name = "Wool Cloth" }
emptyLegacy.LoadItemData(OLD_ITEM)
equal(emptyLegacy.listWrites, 1, "the untouched legacy list is emptied once")
equal(#emptyLegacy.shoppingLists[emptyLegacyName], 0, "leaving no searches in place")
equal(emptyLegacy.shoppingLists[emptyLegacyKey], nil, "under the new name")
equal(emptyLegacy.shoppingLists[emptyLegacyName .. " (2)"], nil, "and creating no second list")
equal(type(emptyLegacy.ns.db.auctionListSignatures[emptyLegacyKey]), "table", "with an owned record saved")

local emptyEdited = AuctionClient()
local emptyEditedKey = FIRST_AID_KEY
emptyEdited.bags[SILK] = emptyEdited.ns.TrackedNeeds()[1].items[1].need
emptyEdited.items[OLD_ITEM] = { name = "Wool Cloth" }
emptyEdited.ns.db.auctionListSignatures = { [emptyEditedKey] = OLD_ITEM .. "x5" }
local keptEdited = { "Wool Clothx5", "Personal supplies" }
emptyEdited.shoppingLists[emptyEditedKey] = keptEdited
emptyEdited.EnterWorld()
emptyEdited.Advance(0)
equal(emptyEdited.listWrites, 0, "a player-edited legacy list is not touched when the route needs nothing")
equal(emptyEdited.shoppingLists[emptyEditedKey], keptEdited, "leaving the player's searches as they are")
equal(emptyEdited.shoppingLists[emptyEdited.ns.AuctionListName("First Aid")], nil, "and making no copy")

-- An empty legacy string owns an empty list; a malformed record is rejected and leaves the list alone.
local blankLegacy = AuctionClient()
local blankKey = FIRST_AID_KEY
local blankName = blankLegacy.ns.AuctionListName("First Aid")
blankLegacy.ns.db.auctionListSignatures = { [blankKey] = "" }
blankLegacy.shoppingLists[blankKey] = {}
blankLegacy.EnterWorld()
blankLegacy.Advance(0)
equal(blankLegacy.shoppingLists[blankName .. " (2)"], nil, "an empty legacy demand owns an empty list")
equal(blankLegacy.shoppingLists[blankKey], nil, "which moves to the new name")
equal(
	blankLegacy.shoppingLists[blankName][1],
	"Linen Clothx" .. blankLegacy.ns.TrackedNeeds()[1].items[1].need,
	"and fills it in place once the route needs reagents"
)

local malformed = AuctionClient()
local malformedKey = FIRST_AID_KEY
local malformedName = malformed.ns.AuctionListName("First Aid")
malformed.ns.db.auctionListSignatures = { [malformedKey] = SILK .. "x5,extra" }
local malformedList = { "Linen Clothx5" }
malformed.shoppingLists[malformedKey] = malformedList
malformed.EnterWorld()
malformed.Advance(0)
equal(malformed.shoppingLists[malformedKey], malformedList, "a malformed legacy record does not claim the list")
equal(malformed.ns.KeptAuctionList(FIRST_AID, "First Aid"), malformedName, "and writes a separate new list")

-- #714: a legacy list the player deleted stays deleted while the route's need matches the old record.
local deletedLegacy = AuctionClient()
local deletedLegacyKey = FIRST_AID_KEY
local deletedLegacyName = deletedLegacy.ns.AuctionListName("First Aid")
local legacyNeed = deletedLegacy.ns.TrackedNeeds()[1].items[1].need
deletedLegacy.ns.db.auctionListSignatures = { [deletedLegacyKey] = SILK .. "x" .. legacyNeed }
deletedLegacy.EnterWorld()
deletedLegacy.Advance(0)
equal(deletedLegacy.listWrites, 0, "a deleted legacy list is not recreated while the need is unchanged")
equal(deletedLegacy.shoppingLists[deletedLegacyKey], nil, "so it stays deleted")
equal(deletedLegacy.ns.db.auctionListSignatures[deletedLegacyKey], SILK .. "x" .. legacyNeed, "keeping the old record")
deletedLegacy.bags[SILK] = 1
deletedLegacy.Fire("BAG_UPDATE_DELAYED")
deletedLegacy.Advance(0)
equal(deletedLegacy.listWrites, 1, "and is created once the route's need changes")
equal(deletedLegacy.shoppingLists[deletedLegacyName][1], "Linen Clothx" .. (legacyNeed - 1), "with the updated need")

-- A legacy demand naming an item that no longer exists raises no error and leaves the list at that name alone.
local REMOVED_ITEM = 999999
local nonexistent = AuctionClient()
local nonexistentKey = FIRST_AID_KEY
local nonexistentName = nonexistent.ns.AuctionListName("First Aid")
nonexistent.missingItems[REMOVED_ITEM] = true
nonexistent.ns.db.auctionListSignatures = { [nonexistentKey] = REMOVED_ITEM .. "x5" }
local oldList = { "Removed Reagentx5" }
nonexistent.shoppingLists[nonexistentKey] = oldList
nonexistent.EnterWorld()
nonexistent.Advance(0)
equal(#nonexistent.errors, 0, "a nonexistent legacy item raises no error")
equal(nonexistent.shoppingLists[nonexistentKey], oldList, "and leaves the existing list alone")
equal(nonexistent.ns.KeptAuctionList(FIRST_AID, "First Aid"), nonexistentName, "writing the route's own list")

-- If a legacy item's name never loads (the container fires on a failed load too), ownership stays unknown:
-- write nothing, create no "(2)" and keep the old record for a later sync.
local failedLegacy = AuctionClient()
local failedLegacyKey = FIRST_AID_KEY
local failedLegacyName = failedLegacy.ns.AuctionListName("First Aid")
failedLegacy.ns.db.auctionListSignatures = { [failedLegacyKey] = OLD_ITEM .. "x5" }
local pendingList = { "Wool Clothx5" }
failedLegacy.shoppingLists[failedLegacyKey] = pendingList
failedLegacy.EnterWorld()
failedLegacy.Advance(0)
failedLegacy.LoadItemData(OLD_ITEM)
equal(failedLegacy.listWrites, 0, "a failed legacy item load writes no list")
equal(failedLegacy.shoppingLists[failedLegacyKey], pendingList, "leaving the existing list untouched")
equal(failedLegacy.shoppingLists[failedLegacyName .. " (2)"], nil, "and creating no (2) copy")
equal(failedLegacy.ns.db.auctionListSignatures[failedLegacyKey], OLD_ITEM .. "x5", "keeping the old record")

-- A host that lays out on invalidation can already see the first tracked route's list.
local newlyTracked = AuctionClient({ routeTargets = { [FIRST_AID] = 80 } })
newlyTracked.EnterWorld()
newlyTracked.Advance(0)
local tracker = newlyTracked.G.SkillUpForeverObjectiveTracker
local markDirty = tracker.MarkDirty
local listAtLayout
tracker.MarkDirty = function(self)
	listAtLayout = newlyTracked.ns.KeptAuctionList(FIRST_AID, "First Aid")
	markDirty(self)
end
newlyTracked.ns.SetTracked(FIRST_AID, true)
equal(listAtLayout, newlyTracked.ns.AuctionListName("First Aid"), "the first tracker invalidation sees the list")

-- Start with ownership recorded by a real sync, then relaunch with its saved variables and list.
local firstRun = AuctionClient()
local firstName = firstRun.ns.AuctionListName("First Aid")
local firstKey = FIRST_AID_KEY
firstRun.EnterWorld()
firstRun.Advance(0)
equal(firstRun.listWrites, 1, "the first visit writes the list the route needs")
local written = firstRun.ns.db.auctionListSignatures[firstKey]
equal(type(written), "table", "and records the list it created")
local firstList = firstRun.shoppingLists[firstName]

local function ReloadOwnedList(searches)
	local client = AuctionClient({
		routeTargets = { [FIRST_AID] = 80 },
		trackedProfessions = { [FIRST_AID] = true },
		auctionListSignatures = { [firstKey] = written },
	})
	client.shoppingLists[firstName] = searches
	return client
end

-- #714: a matching owned list stays in place on reload without moving the Shopping tab.
local matched = ReloadOwnedList(firstList)
matched.EnterWorld()
matched.Advance(0)
equal(matched.listWrites, 0, "a list that already holds the route's need is not written again")
equal(matched.shoppingLists[firstName], firstList, "and is left as it is")

-- If the saved name is reused by the player, its contents belong to the player.
local reused = ReloadOwnedList(playerSearches)
reused.EnterWorld()
reused.Advance(0)
equal(reused.shoppingLists[firstName], playerSearches, "reload leaves a reused name alone")
equal(reused.ns.KeptAuctionList(FIRST_AID, "First Aid") == firstName, false, "the route no longer points to it")

-- #714: a route with nothing left to buy never creates a list, and one that is there is emptied once.
local covered = AuctionClient()
local coveredName = covered.ns.AuctionListName("First Aid")
covered.bags[SILK] = covered.ns.TrackedNeeds()[1].items[1].need
covered.EnterWorld()
covered.Advance(0)
equal(covered.listWrites, 0, "a route with nothing left to buy asks Auctionator for no list")
equal(covered.shoppingLists[coveredName], nil, "and none is made")
equal(covered.ns.KeptAuctionList(FIRST_AID, "First Aid"), nil, "so no page names one (#860)")

local emptied = ReloadOwnedList(firstList)
local emptiedName = firstName
emptied.bags[SILK] = emptied.ns.TrackedNeeds()[1].items[1].need
emptied.EnterWorld()
emptied.Advance(0)
equal(emptied.listWrites, 1, "a list that is there is emptied")
equal(#emptied.shoppingLists[emptiedName], 0, "leaving no searches")
equal(emptied.ns.KeptAuctionList(FIRST_AID, "First Aid"), emptiedName, "an emptied list is still there to name")
emptied.Fire("BAG_UPDATE_DELAYED")
emptied.Advance(0)
equal(emptied.listWrites, 1, "and only once")

-- cjber/forever-core#980: a bundled ForeverCore runs the files after the world entry and the saved variables have
-- loaded. The login's list sync still runs, though the client will not call back for either event again.
local late = AuctionClient(nil, { "VARIABLES_LOADED", "PLAYER_ENTERING_WORLD" })
late.Advance(0)
equal(late.listWrites, 1, "files run after the loading events still write the route's list")
equal(#late.shoppingLists[late.ns.AuctionListName("First Aid")], 1, "holding the route's one reagent")

-- #714: a list the player deleted stays deleted across a login while the route's need has not moved, and comes
-- back once it does.
local deletedName = firstName
local reloaded = ReloadOwnedList(nil)
reloaded.EnterWorld()
reloaded.Advance(0)
equal(reloaded.listWrites, 0, "a deleted list is not recreated while the need is unchanged")
equal(reloaded.shoppingLists[deletedName], nil, "so it stays deleted")
equal(reloaded.ns.KeptAuctionList(FIRST_AID, "First Aid"), nil, "and no page names it")
reloaded.bags[SILK] = reloaded.ns.TrackedNeeds()[1].items[1].need - 1
reloaded.Fire("BAG_UPDATE_DELAYED")
reloaded.Advance(0)
equal(reloaded.listWrites, 1, "and comes back once the route needs something else")
equal(
	reloaded.shoppingLists[deletedName] and reloaded.shoppingLists[deletedName][1],
	"Linen Clothx1",
	"with the new need"
)

-- A direct recipe search can run independently of list maintenance.
ns.db.auctionShoppingLists = false
c.bags[SILK] = 0
c.G.AuctionHouseFrame = {
	IsShown = function()
		return true
	end,
}
equal(ns.SearchReagents(HEAVY, 1), "auctionator", "a direct search works with list maintenance off")
c.G.AuctionHouseFrame = nil

-- The section hangs on the shared host, never on Blizzard's tracker manager: a client without the manager
-- still gets it once the world loads.
local bare = Client.load({ trackerManager = false })
bare.EnterWorld()
bare.Advance(0)
equal(bare.host.IsAttached(bare.G.SkillUpForeverObjectiveTracker), true, "the section needs no tracker manager")
equal(#bare.chat, 0, "and says nothing about a missing tracker")

-- #557: three training stops. The count says they are stops to train, and hovering the line lists the two
-- that follow the first, each with the skill level TrainingSteps gave it.
c.spells[BANDAGE] = "Linen Bandage"
local trainingPlan = {
	profession = { name = "First Aid", skillLine = 129, capped = false },
	target = 150,
	steps = {
		{ training = { recipeID = BANDAGE, fee = 0, usedAt = 20, reqSkill = 20, cap = 21 } },
		{ training = { recipeID = HEAVY, fee = 0, usedAt = 60, reqSkill = 60, cap = 61 } },
		{ rank = { name = "Journeyman", cap = 150, reqSkill = 50, level = 0, fee = 500 } },
	},
	crafts = {},
	ranks = {},
	unpriced = 0,
}
local realTrackedNeeds, realNearestTrainer, realNearestRecipeTrainer, realNearestForRank, realAddNearest =
	ns.TrackedNeeds, ns.NearestTrainer, ns.NearestRecipeTrainer, ns.NearestForRank, ns.AddNearest
ns.TrackedNeeds = function()
	return { { plan = trainingPlan, items = {} } }
end
ns.NearestTrainer = function()
	return 77
end
ns.NearestRecipeTrainer = function()
	return 77, true
end
ns.NearestForRank = function()
	return 77, "Nearest trainer"
end
ns.AddNearest = noop
local trainingLines = c.Tracker()[1].lines
local firstText = "Train Linen Bandage at 20"
local secondText = "Train Heavy Linen Bandage at 60"
local thirdText = "Train Journeyman at 50"
equal(trainingLines[1].key, "Train", "the training line leads")
equal(
	trainingLines[1].text,
	firstText .. string.format(" |cff808080(%s)|r", string.format(ns.L["+%d more to train"], 2)),
	"the suffix counts the other training stops"
)
local tooltipLines = {}
c.G.GameTooltip_SetTitle = function(_, text)
	tooltipLines[#tooltipLines + 1] = text
end
c.G.GameTooltip_AddBlankLineToTooltip = noop
c.G.GameTooltip_AddNormalLine = function(_, text)
	tooltipLines[#tooltipLines + 1] = text
end
trainingLines[1].frame.scripts.OnEnter(trainingLines[1].frame)
local joined = table.concat(tooltipLines, "\n")
equal(joined:find(firstText, 1, true) ~= nil, true, "the tooltip titles the first stop")
equal(joined:find(ns.L["Also train"], 1, true) ~= nil, true, "under the training heading")
equal(joined:find(secondText, 1, true) ~= nil, true, "and lists the second training stop")
equal(joined:find(thirdText, 1, true) ~= nil, true, "and the third")
ns.TrackedNeeds, ns.NearestTrainer, ns.NearestRecipeTrainer, ns.NearestForRank, ns.AddNearest =
	realTrackedNeeds, realNearestTrainer, realNearestRecipeTrainer, realNearestForRank, realAddNearest

Client.report("shopping_spec")

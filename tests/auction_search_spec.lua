-- Run from the repository root: luajit tests/auction_search_spec.lua
-- The Professions window's recipe reagent search (#142) and route price refresh (#561) at the auction house.
local Client = dofile("tests/client.lua")
local equal = Client.equal

local BANDAGE, HEAVY, LINEN, THREAD, SALT = 1, 2, 3, 4, 5
local function Load(options)
	local c = Client.load({
		auctionator = options.auctionator,
		tsm = options.tsm,
		saved = options.saved or { routeTargets = { [129] = 60 }, trackedProfessions = { [129] = true } },
		data = {
			Thresholds = { [BANDAGE] = { 1, 30, 45, 60 }, [HEAVY] = { 40, 50, 75, 100 } },
			RecipeData = {
				[BANDAGE] = { skillLine = 129, reagents = { { itemID = LINEN, quantity = 1 } } },
				[HEAVY] = {
					skillLine = 129,
					reagents = {
						{ itemID = LINEN, quantity = 2 },
						{ itemID = THREAD, quantity = 1 },
						{ itemID = SALT, quantity = 1 },
					},
				},
			},
			TrainerFees = {},
			TrainerRanks = {},
			ItemSellPrices = {},
			GatheredBy = {},
			-- Salt is a vendor's: it is never searched for at the auction house.
			VendorPrices = { [SALT] = 5 },
			ProfessionTrainers = {},
		},
	})
	c.items[LINEN] = { name = "Linen Cloth" }
	c.items[THREAD] = { name = "Coarse Thread" }
	c.items[SALT] = { name = "Salt" }
	local open = true
	c.G.AuctionHouseFrame = {
		IsShown = function()
			return open
		end,
		SetSearchText = function(self, text)
			self.searched[#self.searched + 1] = text
			return self.buyTab
		end,
		searched = {},
		buyTab = true,
	}
	function c.CloseAuctionHouse()
		open = false
	end
	c.known[BANDAGE] = true
	c.auction[LINEN] = 10
	c.professions = { { name = "First Aid", rank = 1, max = 75, id = 129 } }
	return c
end

local c = Load({})
local ns = c.ns
ns.SetCollectMode("gather")
-- The route crafts the bandage to 60, so that is the count offered for it; a recipe it doesn't craft gets one.
local planned = 0
for _, craft in ipairs(ns.PlanRoute(ns.RouteProfessions()[129]).crafts) do
	planned = planned + (craft.recipeID == BANDAGE and craft.crafts or 0)
end
equal(planned > 1, true, "the route crafts the bandage several times")
equal(ns.PlannedCrafts(BANDAGE), math.ceil(planned), "the count offered is what the route plans")
equal(ns.PlannedCrafts(HEAVY), 1, "a recipe the route doesn't craft starts at one")

-- Reagents for the count, less what the bags and bank hold; a reagent you have enough of is left out.
c.bags[LINEN] = 5
local short, elsewhere = ns.ReagentShortfall(HEAVY, 4)
equal(#short, 2, "both auction reagents are short for four, and the vendor's salt is left out")
equal(elsewhere, 1, "the salt is counted as short elsewhere")
equal(short[1].itemID == LINEN and short[1].count, 3, "eight linen, less the five you hold")
equal(short[2].itemID == THREAD and short[2].count, 4, "four thread")
-- A material this character gathers is left out while it gathers; with Buy reagents on and nothing pricing it,
-- it is an auction price unknown so the route keeps it (#162), and it is still searched for (#559).
ns.GatheredBy[THREAD] = 186
c.professions[2] = { name = "Mining", rank = 1, max = 75, id = 186 }
c.Fire("SKILL_LINES_CHANGED")
ns.Changed("prices")
equal(#ns.ReagentShortfall(HEAVY, 4), 1, "thread this character gathers is not searched")
ns.SetCollectMode("auction")
equal(ns.PriceSource(THREAD), "auction", "with Buy reagents on and no price, it is still bought there")
equal(ns.Price(THREAD).unknown, true, "as a price unknown")
equal(#ns.ReagentShortfall(HEAVY, 4), 2, "but searched for")
ns.SetCollectMode("gather")
ns.GatheredBy[THREAD], c.professions[2] = nil, nil
c.Fire("SKILL_LINES_CHANGED")
ns.Changed("prices")
c.bags[THREAD] = 10
equal(#ns.ReagentShortfall(HEAVY, 4), 1, "thread you already hold is not searched")

-- With Auctionator: one list of exact names with quantities, searched at once.
local personalList = { "Personal supplies" }
c.shoppingLists["SkillUp: crafting"] = personalList
local temporaryName = "SkillUp Forever (temporary)"
c.shoppingLists[temporaryName] = personalList
c.player.name = nil
equal((ns.SearchReagents(HEAVY, 4)), "auctionator", "an unknown character can still search without saving a list")
equal(#c.auctionSearches, 1, "the search needs no persistent list")
equal(c.shoppingLists[temporaryName], personalList, "search preserves a player's list at the temporary name")
local temporarySearchName = "SkillUp Forever 2 (temporary)"
equal(c.shoppingLists[temporarySearchName][1], "Linen Clothx3", "Auctionator searches under a free temporary name")
equal(c.shoppingLists["SkillUp: crafting"], personalList, "an unknown character cannot replace the old list")
c.auctionSearches = {}
c.player.name = "Tester"
local preferredCraftingName = ns.AuctionListName("crafting")
c.shoppingLists[preferredCraftingName] = personalList
local how = ns.SearchReagents(HEAVY, 4)
equal(how, "auctionator", "Auctionator does the search")
equal(c.shoppingLists["SkillUp: crafting"], personalList, "the old crafting list remains untouched")
equal(c.shoppingLists[preferredCraftingName], personalList, "search preserves the player's crafting-named list")
local ownedCraftingName = assert(ns.OwnedAuctionListName("crafting"))
equal(c.shoppingLists[ownedCraftingName][1], "Linen Clothx3", "the list asks for what is missing")
equal(#c.shoppingLists[ownedCraftingName], 1, "and nothing you have")
equal(c.auctionSearches[1] and c.auctionSearches[1][1], "Linen Clothx3", "and is searched with its quantities")
equal(c.shoppingLists[temporarySearchName], c.auctionSearches[1], "the next search reuses the owned temporary list")
c.bags[LINEN] = 8
equal((ns.SearchReagents(HEAVY, 4)), "elsewhere", "with only the vendor's salt short, nothing is searched")
c.bags[SALT] = 10
equal((ns.SearchReagents(HEAVY, 4)), "none", "nothing is searched when the bags hold enough")
equal(#c.auctionSearches, 1, "so Auctionator is not asked again")
equal(ns.db.auctionSearch, true, "the search is on by default")
c.bags[LINEN], c.bags[SALT] = 0, 0
c.CloseAuctionHouse()
equal((ns.SearchReagents(HEAVY, 4)), "unfilled", "a closed auction house cannot start the search")
equal(#c.auctionSearches, 1, "Auctionator is not asked once the auction house has closed")

-- The temporary search survives a reload even when its preferred name belongs to the player.
local reloaded = Load({ saved = ns.db })
reloaded.shoppingLists[temporaryName] = personalList
reloaded.shoppingLists[temporarySearchName] = c.shoppingLists[temporarySearchName]
equal((reloaded.ns.SearchReagents(BANDAGE, 2)), "auctionator", "a new session can search again")
equal(reloaded.shoppingLists[temporaryName], personalList, "reload still preserves the player's list")
equal(reloaded.shoppingLists[temporarySearchName][1], "Linen Clothx2", "reload replaces the owned list")
equal(reloaded.shoppingLists["SkillUp Forever 3 (temporary)"], nil, "reload creates no additional temporary list")

local delayed = Load({})
delayed.ns.db.auctionShoppingLists = false
local delayedAPI = delayed.G.Auctionator.API.v1
local runSearch = delayedAPI.MultiSearchAdvanced
local finishSearch
delayedAPI.MultiSearchAdvanced = function(caller, requests)
	finishSearch = function()
		runSearch(caller, requests)
	end
end
equal((delayed.ns.SearchReagents(BANDAGE, 1)), "auctionator", "Auctionator accepted the search")
equal(delayed.shoppingLists[temporaryName], nil, "Auctionator has yet to create its list")
finishSearch()
delayed.ns.SearchReagents(BANDAGE, 2)
finishSearch()
equal(delayed.shoppingLists[temporaryName][1], "Linen Clothx2", "a delayed list is still recognized and reused")
equal(delayed.shoppingLists[temporarySearchName], nil, "delayed creation needs no extra list")

local exact = Load({})
local exactAPI = exact.G.Auctionator.API.v1
exactAPI.MultiSearchAdvanced = nil
exactAPI.MultiSearchExact = function(caller, names)
	exact.shoppingLists[caller .. " (temporary)"] = { '"' .. names[1] .. '"' }
end
equal((exact.ns.SearchReagents(BANDAGE, 1)), "auctionator", "the exact-name API still submits a search")
exact.ns.SearchReagents(BANDAGE, 2)
equal(exact.shoppingLists[temporaryName][1], '"Linen Cloth"', "exact-name ownership matches Auctionator's format")
equal(exact.shoppingLists[temporarySearchName], nil, "exact-name searches reuse the list")

local unreadable = Load({})
unreadable.G.Auctionator.API.v1.GetShoppingListItems = function()
	error("Shopping lists unavailable")
end
equal((unreadable.ns.SearchReagents(BANDAGE, 1)), "game", "an unreadable list falls back to the game's search")
equal(#unreadable.auctionSearches, 0, "no Auctionator search was submitted")
equal(unreadable.G.AuctionHouseFrame.searched[1], "Linen Cloth", "the fallback fills the game's search box")

-- Without Auctionator: the game's own search box gets the next missing reagent on each click, and nothing more.
c = Load({ auctionator = false })
ns = c.ns
local searched = c.G.AuctionHouseFrame.searched
local first, item = ns.SearchReagents(HEAVY, 2)
equal(first, "game", "the game's search box is used")
equal(searched[1], "Linen Cloth", "with the first missing reagent's name")
equal(item and item.count, 4, "and how many are still needed")
local _, second = ns.SearchReagents(HEAVY, 2)
equal(searched[2], "Coarse Thread", "the next click moves to the next reagent")
equal(second and second.count, 2, "with its own count")
ns.SearchReagents(HEAVY, 2)
equal(searched[3], "Linen Cloth", "and wraps around")
ns.SearchReagents(HEAVY, 3)
equal(searched[4], "Linen Cloth", "a new count starts from the first reagent")
-- Off the Buy tab the game declines the text: the round stays on that reagent and says why.
c.G.AuctionHouseFrame.buyTab = false
equal((ns.SearchReagents(HEAVY, 3)), "unfilled", "a declined search box is reported")
c.G.AuctionHouseFrame.buyTab = true
ns.SearchReagents(HEAVY, 3)
equal(searched[6], "Coarse Thread", "and the next click retries the same reagent")
-- Buying a reagent changes what is short, so the round starts again from the first one still missing.
c.bags[LINEN] = 6
ns.SearchReagents(HEAVY, 3)
equal(searched[7], "Coarse Thread", "linen bought, thread is now first")
-- A reagent whose name the client hasn't loaded yet is asked for, and the click says so rather than blaming the tab.
c.items[THREAD] = nil
equal((ns.SearchReagents(HEAVY, 3)), "loading", "an unloaded name is still loading")
equal(#searched, 7, "and the box is left alone")
c.items[THREAD] = { name = "Coarse Thread" }
c.CloseAuctionHouse()
equal((ns.SearchReagents(HEAVY, 3)), "unfilled", "nothing is written while the auction house is closed")
equal(#searched, 7, "so the box is left alone")

local function AttachBar(client)
	local page = client.G.CreateFrame("Frame")
	page.SchematicForm = {
		GetRecipeInfo = function()
			return { recipeID = BANDAGE }
		end,
	}
	client.G.ProfessionsFrame = { CraftingPage = page }
	client.ns.AttachAuctionSearch()
	return assert(page:GetChildren())
end

-- Opening the auction house leaves Auctionator alone even when a tracked route needs prices.
c = Load({})
ns = c.ns
ns.SetCollectMode("auction")
c.auction[LINEN] = nil
local api = c.G.Auctionator.API.v1
api.MultiSearchExact = function(_, names)
	c.auctionSearches[#c.auctionSearches + 1] = names
end
local house = c.G.AuctionHouseFrame
house.shown = false
function house:IsShown()
	return self.shown
end
local bar = AttachBar(c)
local search = assert(bar.Search)
c.Advance(0)
local createList = api.CreateShoppingList
local listWrites = 0
api.CreateShoppingList = function(...)
	listWrites = listWrites + 1
	createList(...)
end
equal(bar:IsShown(), false, "the Search button is hidden before opening the auction house")
c.Fire("AUCTION_HOUSE_SHOW")
house.shown = true
c.Advance(0)
equal(#c.auctionSearches, 0, "opening the auction house does not search the unpriced tracked route")
equal(listWrites, 0, "opening the auction house does not write a shopping list")
equal(bar:IsShown(), true, "the Search button is available at the auction house")
bar.Count:SetText("2")
search.scripts.OnClick(search)
equal(#c.auctionSearches, 1, "clicking Search starts exactly one Auctionator search")
equal(c.auctionSearches[1][1], "Linen Clothx2", "the button searches for the selected craft count")
equal(
	c.shoppingLists["SkillUp: Tester Surname-6941: crafting"][1],
	"Linen Clothx2",
	"the button saves the crafting list"
)
-- Turning off persistent lists still lets the button run a search.
local craftingList = ns.AuctionListName("crafting")
api.DeleteShoppingList = function(_, name)
	c.shoppingLists[name] = nil
end
c.shoppingLists["My own list"] = { "Linen Cloth" }
-- Assign the saved setting so this regression reaches the old writer as well.
ns.db.auctionShoppingLists = false
ns.Changed("settings")
c.Advance(0)
local writesBefore = listWrites
search.scripts.OnClick(search)
equal(listWrites, writesBefore, "search with lists disabled makes no persistent write")
equal(#c.auctionSearches, 2, "search with lists disabled still runs Auctionator")
equal(c.shoppingLists[craftingList], nil, "disabling lists removes the old crafting list")
equal(c.shoppingLists["My own list"][1], "Linen Cloth", "disabling lists preserves player lists")

c.Fire("AUCTION_HOUSE_CLOSED")
house.shown = false
c.Advance(0)
equal(bar:IsShown(), false, "closing the auction house hides the Search button")

-- Price route refreshes stale purchases and discovers prices for recipes the planner had to leave out.
c = Load({})
ns = c.ns
c.known[HEAVY] = true
c.professions[1].rank = 40
ns.RecipeData[BANDAGE].reagents[2] = { itemID = SALT, quantity = 1 }
c.auction[SALT] = 4
c.auctionAge = { [LINEN] = 2, [SALT] = 0 }
ns.SetCollectMode("auction")
ns.db.craftValue = "none"
local profession = ns.RouteProfessions()[129]
local before = ns.PlanRoute(profession)
equal(before.crafts[1].recipeID, BANDAGE, "the route can only use the lighter bandage before pricing")
equal(ns.UnpricedReagents(before)[1], THREAD, "the heavier bandage is missing a thread quote")
bar = AttachBar(c)
c.Advance(0)
local priceRoute = assert(bar.PriceRoute)
equal(#c.auctionSearches, 0, "attaching Price route never submits a search")
equal(priceRoute:IsEnabled(), true, "Auctionator enables Price route")

local priceListName = "SkillUp Forever Route Prices (temporary)"
local routeList = ns.AuctionListName(profession.name)
c.shoppingLists[routeList] = personalList
c.shoppingLists[priceListName] = personalList
c.shoppingLists[temporaryName] = personalList
api = c.G.Auctionator.API.v1
createList = api.CreateShoppingList
listWrites = 0
api.CreateShoppingList = function(...)
	listWrites = listWrites + 1
	createList(...)
end
for _, scan in ipairs({
	{ c.G.AuctionatorFullScanFrame, "inProgress" },
	{ c.G.AuctionatorIncrementalScanFrame, "doingFullScan" },
	{ c.G.AuctionatorShoppingFrame, "searchRunning" },
}) do
	local frame, state = scan[1], scan[2]
	frame[state] = true
	priceRoute.scripts.OnClick(priceRoute)
	equal(#c.auctionSearches, 0, "Price route waits while Auctionator is busy: " .. state)
	frame[state] = false
end

local events = c.G.Auctionator.FullScan.Events
c.AuctionatorScanEvent(events.ScanStart)
priceRoute.scripts.OnClick(priceRoute)
equal(#c.auctionSearches, 0, "Auctionator can still be filing prices after the full scan flag is cleared")
c.AuctionatorScanEvent(events.ScanComplete)

local thread = c.items[THREAD]
c.items[THREAD] = nil
priceRoute.scripts.OnClick(priceRoute)
equal(c.requested[THREAD], true, "the click requests an uncached reagent name")
equal(#c.auctionSearches, 0, "the click does not submit a partial search")
c.items[THREAD] = thread
c.Fire("ITEM_DATA_LOAD_RESULT", THREAD, true)
c.Advance(0)
equal(#c.auctionSearches, 0, "loading the name does not submit a search without a click")
writesBefore = listWrites
priceRoute.scripts.OnClick(priceRoute)
equal(#c.auctionSearches, 1, "one Price route click submits one search")
equal(listWrites, writesBefore, "the click does not write a persistent shopping list")
local terms = c.auctionSearches[1]
equal(#terms, 2, "only stale linen and unpriced thread are searched")
equal(terms[1]:match("^Linen Clothx") ~= nil, true, "the click searches for stale linen")
equal(terms[2]:match("^Coarse Threadx") ~= nil, true, "the click searches for unpriced thread")
equal(c.shoppingLists[routeList], personalList, "the route list is preserved")
equal(c.shoppingLists[priceListName], personalList, "the player's list at the preferred name is preserved")
equal(c.shoppingLists[temporaryName], personalList, "the recipe search's temporary list is preserved")
equal(c.shoppingLists["SkillUp Forever Route Prices 2 (temporary)"], terms, "only the free temporary list is used")
equal(ns.PlanRoute(profession), before, "submitting the search keeps the current plan until prices arrive")

c.auction[THREAD], c.auctionAge[THREAD] = 1, 0
c.AuctionatorScan()
c.Advance(0)
equal(listWrites, writesBefore, "the first quote does not change a persistent list")
c.AuctionatorScan()
c.Advance(0)
equal(listWrites, writesBefore, "an empty browse result still leaves persistent lists alone")
c.auction[LINEN], c.auctionAge[LINEN] = 8, 0
c.AuctionatorScan()
c.Advance(0)
local after = ns.PlanRoute(profession)
equal(after.crafts[1].recipeID, HEAVY, "the route takes the newly priced recipe when prices arrive")
equal(#ns.UnpricedReagents(after), 0, "the replan uses the reported live prices")
equal(listWrites, writesBefore, "replanning on the search results leaves persistent lists alone")
equal(#c.auctionSearches, 1, "arriving prices do not start another search")

c = Load({})
c.bags[LINEN] = 1000
c.auctionAge = 2
c.ns.SetCollectMode("auction")
bar = AttachBar(c)
bar.PriceRoute.scripts.OnClick(bar.PriceRoute)
equal(#c.auctionSearches, 1, "a stale route price is searched even when the reagent is in the bags")

c = Load({ auctionator = false })
bar = AttachBar(c)
c.Advance(0)
equal(bar.PriceRoute:IsEnabled(), false, "Price route is disabled without Auctionator")

-- Saved TSM realm prices are auction purchases, including before this character visits the auction house.
for _, auctionator in ipairs({ false, true }) do
	c = Load({ auctionator = auctionator, tsm = { [LINEN] = 500 } })
	ns = c.ns
	c.SetSetting("priceSource", "tsm")
	equal(ns.PriceSource(LINEN), "tsm", "the preferred saved TSM quote supplies the price")
	local missing = ns.ReagentShortfall(BANDAGE, 2)
	equal(#missing, 1, "TSM-priced reagents remain searchable")
	equal(missing[1] and missing[1].count, 2, "TSM search retains the requested quantity")
	local method = ns.SearchReagents(BANDAGE, 2)
	equal(method, auctionator and "auctionator" or "game", "the available search provider handles TSM prices")
	if auctionator then
		equal(
			c.auctionSearches[1] and c.auctionSearches[1][1],
			"Linen Clothx2",
			"Auctionator searches the TSM-priced quantity"
		)
	else
		equal(c.G.AuctionHouseFrame.searched[1], "Linen Cloth", "the native search accepts the TSM-priced reagent")
	end
end

Client.report("auction_search_spec")

-- Run from the repository root: luajit tests/api_prices_spec.lua
-- Public API for feeding live AH observations and triggering replans (#1158).
local Client = dofile("tests/client.lua")
local equal = Client.equal

local SILK, MAGEWEAVE, LEATHER, HEAVY_LEATHER = 4306, 4338, 2319, 4234
local SHIRT_A, SHIRT_B, GLOVES_A, GLOVES_B = 101, 102, 201, 202

local c = Client.load({
	boot = false,
	saved = {
		routeTargets = { [197] = 60, [165] = 60 },
		trackedProfessions = { [197] = true, [165] = true },
	},
	data = {
		Thresholds = {
			[SHIRT_A] = { 40, 70, 80, 90 },
			[SHIRT_B] = { 40, 70, 80, 90 },
			[GLOVES_A] = { 40, 70, 80, 90 },
			[GLOVES_B] = { 40, 70, 80, 90 },
		},
		RecipeData = {
			[SHIRT_A] = { skillLine = 197, reagents = { { itemID = SILK, quantity = 1 } } },
			[SHIRT_B] = { skillLine = 197, reagents = { { itemID = MAGEWEAVE, quantity = 1 } } },
			[GLOVES_A] = { skillLine = 165, reagents = { { itemID = LEATHER, quantity = 1 } } },
			[GLOVES_B] = { skillLine = 165, reagents = { { itemID = HEAVY_LEATHER, quantity = 1 } } },
		},
		TrainerFees = {},
		TrainerRanks = {},
		RankBooks = {},
		ProfessionTrainers = {},
		ItemSellPrices = {},
		GatheredBy = {},
		LootedFrom = {},
		VendorPrices = {},
		ScrollDrops = {},
		WorldDrops = {},
	},
})

local ns = c.ns
local API = c.G.SkillUpForever.API

equal(API.minor, 19, "API minor 19 publishes ObservePrices and Replan")

-- Before saved variables load, valid calls return loading and invalid calls still return invalid.
local beforeObs, beforeObsReason = API.ObservePrices("BargainBasement", { [SILK] = 100 })
equal(beforeObs, nil, "ObservePrices waits for saved variables")
equal(beforeObsReason, "loading", "ObservePrices reports loading before boot")
local beforeReplan, beforeReplanReason = API.Replan()
equal(beforeReplan, nil, "Replan waits for saved variables")
equal(beforeReplanReason, "loading", "Replan reports loading before boot")

local badEarly, badEarlyReason = API.ObservePrices("", { [SILK] = 100 })
equal(badEarly, nil, "empty callerID is rejected even before load")
equal(badEarlyReason, "invalid", "with invalid reason")
local badEarlyReplan, badEarlyReplanReason = API.Replan(0)
equal(badEarlyReplan, nil, "non-positive skillLineID is rejected even before load")
equal(badEarlyReplanReason, "invalid", "with invalid reason")

c.spells = {
	[SHIRT_A] = "Silk Shirt",
	[SHIRT_B] = "Mageweave Shirt",
	[GLOVES_A] = "Leather Gloves",
	[GLOVES_B] = "Heavy Gloves",
}
c.known = { [SHIRT_A] = true, [SHIRT_B] = true, [GLOVES_A] = true, [GLOVES_B] = true }
c.items = {
	[SILK] = { name = "Silk Cloth" },
	[MAGEWEAVE] = { name = "Mageweave Cloth" },
	[LEATHER] = { name = "Medium Leather" },
	[HEAVY_LEATHER] = { name = "Heavy Leather" },
}
c.auction = { [SILK] = 100, [MAGEWEAVE] = 500, [LEATHER] = 100, [HEAVY_LEATHER] = 500 }
c.auctionAge = 5
c.professions = {
	{ name = "Tailoring", icon = 1, rank = 50, max = 75, id = 197 },
	{ name = "Leatherworking", icon = 2, rank = 50, max = 75, id = 165 },
}
c.Boot()

-- Input validation: callerID, prices table, keys and values, and skillLineID.
local badCallers = { nil, "", "   ", 123, true, {} }
for _, caller in ipairs(badCallers) do
	local ok, reason = API.ObservePrices(caller, { [SILK] = 100 })
	equal(ok, nil, "bad callerID is rejected: " .. tostring(caller))
	equal(reason, "invalid", "bad callerID returns invalid")
end

local badTables = { nil, "prices", 42, true }
for _, prices in ipairs(badTables) do
	local ok, reason = API.ObservePrices("BargainBasement", prices)
	equal(ok, nil, "non-table prices is rejected: " .. tostring(prices))
	equal(reason, "invalid", "non-table prices returns invalid")
end

local nan = 0 / 0
local badEntries = {
	{ [0] = 100 },
	{ [-5] = 100 },
	{ [1.5] = 100 },
	{ [math.huge] = 100 },
	{ ["4306"] = 100 },
	{ [SILK] = -1 },
	{ [SILK] = nan },
	{ [SILK] = math.huge },
	{ [SILK] = -math.huge },
	{ [SILK] = "100" },
	{ [SILK] = false },
	{ [SILK] = {} },
}
for index, bad in ipairs(badEntries) do
	local ok, reason = API.ObservePrices("BargainBasement", bad)
	equal(ok, nil, "bad prices entry rejected #" .. index)
	equal(reason, "invalid", "bad prices entry returns invalid #" .. index)
end

-- Atomic rejection: a batch containing one bad entry records none of its valid entries.
local atomicOk, atomicReason = API.ObservePrices("BargainBasement", { [SILK] = 42, [MAGEWEAVE] = -10 })
equal(atomicOk, nil, "mixed valid and invalid batch is rejected")
equal(atomicReason, "invalid", "mixed batch returns invalid")
equal(ns.Price(SILK).copper, 100, "atomic rejection leaves valid items in the batch unrecorded")
equal(ns.Price(SILK).source, "auctionator", "Auctionator quote stays intact after rejected batch")

-- Bad skillLineID arguments to Replan.
for _, bad in ipairs({ 0, -1, 1.5, nan, math.huge, "197", false, {} }) do
	local ok, reason = API.Replan(bad)
	equal(ok, nil, "bad Replan skillLineID rejected: " .. tostring(bad))
	equal(reason, "invalid", "bad Replan skillLineID returns invalid")
end

-- Secret values are rejected cleanly by validation.
local realSecret = c.G.issecretvalue
c.G.issecretvalue = function(v)
	return v == "secret-caller" or v == 999999
end
local secCaller, secCallerReason = API.ObservePrices("secret-caller", { [SILK] = 50 })
equal(secCaller, nil, "secret callerID is rejected")
equal(secCallerReason, "invalid", "secret callerID returns invalid")
local secPrice, secPriceReason = API.ObservePrices("BargainBasement", { [SILK] = 999999 })
equal(secPrice, nil, "secret price is rejected")
equal(secPriceReason, "invalid", "secret price returns invalid")
local secSkill, secSkillReason = API.Replan(999999)
equal(secSkill, nil, "secret skillLineID is rejected")
equal(secSkillReason, "invalid", "secret skillLineID returns invalid")
c.G.issecretvalue = realSecret

-- Initial plans commit to SHIRT_A (SILK = 100) and GLOVES_A (LEATHER = 100).
local function PlannedRecipe(skillLineID)
	for _, entry in ipairs(API.Professions()) do
		if entry.skillLineID == skillLineID then
			return entry.recipes[1] and entry.recipes[1].spellID
		end
	end
end

equal(PlannedRecipe(197), SHIRT_A, "Tailoring initially plans Silk Shirt")
equal(PlannedRecipe(165), GLOVES_A, "Leatherworking initially plans Leather Gloves")

local initialShop = API.ShoppingList(197)
equal(initialShop[1].items[1].price, 100, "ShoppingList starts with Auctionator price")
equal(initialShop[1].items[1].priceAge, 5, "ShoppingList starts with stale 5-day Auctionator age")

-- Subscribe notifications for ObservePrices and Replan.
local heard = {}
local unsub = API.Subscribe(function(changes)
	heard[#heard + 1] = changes
end)

-- Empty table is accepted without triggering a price change.
equal(API.ObservePrices("BargainBasement", {}), true, "empty table is accepted")
c.Advance(0)
equal(#heard, 0, "empty table fires no Subscribe notification")

-- Observing live prices overrides stale Auctionator quotes with days = 0 and notifies subscribers.
equal(API.ObservePrices("BargainBasement", { [SILK] = 80 }), true, "live observation is accepted")
local observedPrice = ns.Price(SILK)
equal(observedPrice.copper, 80, "Price returns observed live copper")
equal(observedPrice.source, "auction", "observed price uses auction source")
equal(observedPrice.days, 0, "observed price has age 0")
equal(ns.StaleAuctionPrice(observedPrice), false, "observed price is fresh, not stale")
equal(ns.db.observedPrices, nil, "observed prices are session-only and never stored in SavedVariables")

-- Observed prices show a live auction source label in tooltips, never "price unknown".
equal(ns.PriceSourceText(observedPrice), "Auction house, today", "observed price renders live auction source text")
equal(
	ns.PriceSourceText({ copper = 0, source = "auction", unknown = true }),
	"price unknown",
	"unpriced auction item still renders price unknown"
)

local updatedShop = API.ShoppingList(197)
equal(updatedShop[1].items[1].price, 80, "ShoppingList uses observed live price")
equal(updatedShop[1].items[1].priceAge, 0, "ShoppingList reports priceAge 0 for observed price")
equal(updatedShop[1].items[1].source, "auction", "ShoppingList keeps item in auction bucket")

equal(#heard, 0, "Subscribe waits for the next frame")
c.Advance(0)
equal(#heard, 1, "Subscribe fires once after price change")
equal(heard[1].shopping, true, "Subscribe marks shopping changed")
equal(heard[1].professions, true, "Subscribe marks professions changed")

-- Repeating the exact same observed price is a no-op (returns true, fires no Subscribe notification).
equal(API.ObservePrices("BargainBasement", { [SILK] = 80 }), true, "unchanged observation still returns true")
c.Advance(0)
equal(#heard, 1, "unchanged price does not notify subscribers or trigger spurious invalidation")

-- Observing a zero copper price is valid and accepted.
equal(API.ObservePrices("BargainBasement", { [SILK] = 0 }), true, "zero copper price is valid")
equal(ns.Price(SILK).copper, 0, "zero copper price reads back")
c.Advance(0)
equal(#heard, 2, "changing to zero copper notifies subscribers")

-- Now make SHIRT_B and GLOVES_B much cheaper via ObservePrices.
-- Followed routes stay committed on SHIRT_A and GLOVES_A until Replan is called.
equal(
	API.ObservePrices("BargainBasement", { [SILK] = 900, [MAGEWEAVE] = 20, [LEATHER] = 900, [HEAVY_LEATHER] = 20 }),
	true,
	"updated market prices accepted"
)
c.Advance(0)
equal(#heard, 3, "market update notifies subscribers")
equal(PlannedRecipe(197), SHIRT_A, "followed Tailoring route stays until Replan")
equal(PlannedRecipe(165), GLOVES_A, "followed Leatherworking route stays until Replan")

-- Single-profession Replan(197) replans Tailoring only and leaves Leatherworking's followed route intact.
equal(API.Replan(197), true, "Replan(197) is accepted")
c.Advance(0)
equal(#heard, 4, "Replan(197) notifies subscribers")
equal(PlannedRecipe(197), SHIRT_B, "Replan(197) switches Tailoring to cheaper Mageweave Shirt")
equal(PlannedRecipe(165), GLOVES_A, "Replan(197) leaves Leatherworking's followed route intact")

-- Global Replan() replans all professions, switching Leatherworking too.
equal(API.Replan(), true, "Replan() with nil is accepted")
c.Advance(0)
equal(#heard, 5, "Replan() notifies subscribers")
equal(PlannedRecipe(197), SHIRT_B, "Tailoring stays on Mageweave Shirt")
equal(PlannedRecipe(165), GLOVES_B, "Replan() switches Leatherworking to cheaper Heavy Gloves")

-- Replan(197) outside an Auctionator route search does not permanently defer kept Auctionator shopping lists.
equal(ns.DeferKeptAuctionLists(), false, "DeferKeptAuctionLists is false after API.Replan")

unsub()
print("api_prices_spec: ok")

local Client = dofile("tests/client.lua")
local equal = Client.equal

local TAILORING, ENCHANTING = 197, 333
local VEST, VEST_ITEM = 18408, 14042
local OTHER, OTHER_ITEM = 2, 200
local CLOTH, THREAD = 11, 12
local region, calls = {}, {}

local c = Client.load({
	boot = false,
	tsm = {},
	data = {
		Thresholds = { [VEST] = { 1, 50, 50, 50 }, [OTHER] = { 1, 50, 50, 50 } },
		VendorPrices = { [CLOTH] = 1000, [THREAD] = 700 },
		GatheredBy = {},
		TrainerFees = {},
		RecipeData = {
			[VEST] = {
				skillLine = TAILORING,
				reagents = { { itemID = CLOTH, quantity = 1 } },
				output = { itemID = VEST_ITEM, quantity = 1 },
			},
			[OTHER] = {
				skillLine = TAILORING,
				reagents = { { itemID = THREAD, quantity = 1 } },
				output = { itemID = OTHER_ITEM, quantity = 1 },
			},
		},
	},
	saved = { routeTargets = { [TAILORING] = 8 } },
})
local ns = c.ns
c.professions = { { name = "Tailoring", rank = 1, max = 75, id = TAILORING } }
c.items[VEST_ITEM] = { name = "Cindercloth Vest", sell = 80, quality = 2, classID = 4, bind = 2 }
c.items[OTHER_ITEM] = { sell = 0, quality = 1, classID = 0, bind = 0 }
c.auction[VEST_ITEM] = 1030
c.known[VEST], c.known[OTHER] = true, true
c.Boot()

c.G.TSM_API.GetCustomPriceValue = function(source, itemString)
	calls[source] = (calls[source] or 0) + 1
	local id = tonumber(itemString:match("^i:(%d+)$"))
	local row = region[id] or {}
	return row[source]
end

local RATE, DAILY = "DBRegionSaleRate * 1000 + 1", "DBRegionSoldPerDay * 1000 + 1"
local vest = { [RATE] = 111, [DAILY] = 1801, DBRegionSaleAvg = 38000, ["DBNumAuctions + 1"] = 2, Destroy = 215 }
region[VEST_ITEM] = vest
equal(ns.db.marketLiquidity, true, "existing SavedVariables get the enabled default")
equal(ns.db.minRegionSaleRate, 30, "sale rate slider stores a whole percent")
ns.db.craftValue = "sale"
local quote = ns.Market.Quote(VEST)
local result = ns.Market.Allocate(quote, 22, {})
equal(quote.cap, 0, "Cindercloth Vest at 11% fails the 30% threshold")
equal(result.auction, 0, "none of the 22 Cindercloth Vests gets optimistic auction revenue")
equal(result.vendor, 22, "a cheap vendor return keeps the recipe usable")
equal(result.total, 1760, "only the vendor payout counts without Enchanting")
equal(ns.MarketData(VEST_ITEM, true).details.auctions, 1, "the listings snapshot is informational")
equal(ns.MarketData(VEST_ITEM).rate, 0.11, "TSM fractional rate survives the custom-price rounding")
equal(ns.MarketData(VEST_ITEM).daily, 1.8, "TSM fractional daily sold survives rounding")
equal(calls[RATE], 1, "each item's market snapshot is queried once")
equal(ns.Model.Chance(ns.Model.Get(VEST), 50), 0, "a grey recipe cannot advance the route")

c.professions[2] = { name = "Enchanting", rank = 300, max = 300, id = ENCHANTING }
ns.Changed("prices")
quote = ns.Market.Quote(VEST)
result = ns.Market.Allocate(quote, 22, {})
equal(result.disenchant, 22, "the enchanter can choose the higher material return")
equal(result.total, 22 * 215 * 0.95, "enchanting materials take the commission once")
vest.Destroy = 50
ns.Changed("replan")
equal(ns.Market.Allocate(ns.Market.Quote(VEST), 22, {}).vendor, 22, "Replan reads fresh TSM quotes")
region[OTHER_ITEM] = { Destroy = 10000 }
equal(ns.Market.Quote(OTHER).disenchant, nil, "TSM Destroy for a non-gear item is never treated as disenchant")

vest[RATE], vest[DAILY] = 701, 20001
ns.Changed("prices")
quote = ns.Market.Quote(VEST)
equal(quote.cap, 12, "20 daily at a 20% share for three days yields 12 units")
local offered = {}
equal(ns.Market.Allocate(quote, 8, offered).auction, 8, "the first step spends eight units of demand")
result = ns.Market.Allocate(quote, 22, offered)
equal(result.auction, 4, "the second step shares the same item limit")
equal(result.vendor, 18, "18 units above the route cap use the vendor fallback")
equal(result.auctionRevenue, 4 * vest.DBRegionSaleAvg, "the reported average gets no second cut")
local split = ns.PlanMoney({ crafts = { { recipeID = VEST, crafts = 8 }, { recipeID = VEST, crafts = 22 } } })
equal(split.market.auction, 12 * vest.DBRegionSaleAvg, "the real route total uses the shared item cap")
equal(split.market.vendor, 18 * 80, "the real route total reconciles the fallback")

vest[DAILY] = 1
ns.db.minRegionDailySold = 0
ns.db.limitMarketBatch = false
ns.Changed("prices")
equal(ns.MarketData(VEST_ITEM).daily, 0, "real zero sales remain distinguishable")
equal(ns.Market.Quote(VEST).cap, 0, "zero demand rules out auction credit even when the cap is off")
vest[DAILY] = nil
ns.Changed("prices")
equal(ns.MarketData(VEST_ITEM).daily, nil, "missing volume remains unknown")
equal(ns.Market.Quote(VEST).cap, 0, "missing sales data defaults to no auction credit")
ns.db.ignoreUnknownSales = false
equal(ns.Market.Quote(VEST).cap, nil, "the user can explicitly allow resale with missing data")
ns.db.ignoreUnknownSales = true
c.G.TSM_API = nil
ns.Changed("prices")
equal(ns.Market.Allocate(ns.Market.Quote(VEST), 1, {}).vendor, 1, "vendor fallback works with TSM disabled")
equal(ns.Model.CostPerSkillUp(20, 0), nil, "zero chance cannot divide the cost")

-- A valuable quote wins while demand remains, then a different recipe costs less.
c.G.TSM_API = {
	GetCustomPriceValue = function(source, itemString)
		if itemString == "i:" .. VEST_ITEM then
			if source == RATE then
				return 801
			elseif source == DAILY then
				return 10001
			end
		end
	end,
}
ns.db.craftValue = "auction"
ns.db.limitMarketBatch = true
ns.db.marketShare = 10
ns.Changed("settings")
local plan = ns.PlanRoute(ns.RouteProfessions()[TAILORING])
equal(plan.crafts[1].recipeID, VEST, "the liquid product wins while it can sell")
equal(plan.crafts[1].crafts, 3, "the auction premium is used for only three units")
equal(plan.crafts[2].recipeID, OTHER, "the cheaper recipe takes over once the premium runs out")
equal(plan.crafts[1].realization.auctionRevenue, 3 * (1030 * 0.95), "gross Auctionator quotes take the cut once")
assert(plan.completion >= ns.Model.ROUTE_CONFIDENCE, "the original confidence budget still applies")

ns.db.marketLiquidity = false
ns.Changed("settings")
equal(ns.Market.Quote(VEST), nil, "the original algorithm needs no market quote")
plan = ns.PlanRoute(ns.RouteProfessions()[TAILORING])
equal(#plan.crafts, 1, "the original algorithm uses the same resale value for each craft")
equal(plan.crafts[1].recipeID, VEST, "legacy auction pricing remains in force when disabled")

-- The first step's product goes directly into the next step.
local intermediate = Client.load({
	boot = false,
	data = {
		Thresholds = { [VEST] = { 1, 2, 2, 2 }, [OTHER] = { 2, 3, 3, 3 } },
		VendorPrices = { [CLOTH] = 1000 },
		GatheredBy = {},
		TrainerFees = {},
		RecipeData = {
			[VEST] = {
				skillLine = TAILORING,
				reagents = { { itemID = CLOTH, quantity = 1 } },
				output = { itemID = VEST_ITEM, quantity = 1 },
			},
			[OTHER] = {
				skillLine = TAILORING,
				reagents = { { itemID = VEST_ITEM, quantity = 1 } },
				output = { itemID = OTHER_ITEM, quantity = 1 },
			},
		},
	},
	saved = { routeTargets = { [TAILORING] = 3 } },
})
intermediate.professions = c.professions
intermediate.items[VEST_ITEM] = { sell = 800 }
intermediate.items[OTHER_ITEM] = { sell = 200 }
intermediate.known[VEST], intermediate.known[OTHER] = true, true
intermediate.Boot()
local route = intermediate.ns.PlanRoute(intermediate.ns.RouteProfessions()[TAILORING])
equal(#route.crafts, 2, "the planner picks both required crafts")
equal(route.crafts[1].realization.total, 0, "the consumed output is never sold")
equal(#route.crafts[2].raw, 0, "no duplicate materials are bought to make the intermediate")
local money = intermediate.ns.PlanMoney(route)
equal(money.buy, 1000, "only the first craft's inputs are bought")
equal(money.sells, 200, "only the finished output yields revenue")

print("market_spec: passed")

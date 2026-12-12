-- Run from the repository root: luajit tests/replan_held_spec.lua
-- #1127: a replan keeps using materials already bought and held, rather than swapping to recipes that need a new
-- shopping trip, unless the other route buys less even with those holdings counted.
local Client = dofile("tests/client.lua")
local equal = Client.equal

local LEATHERWORKING = 165
local HELD_RECIPE, MARKET_RECIPE = 9101, 9102
local HELD_REAGENT, MARKET_REAGENT = 9201, 9202

local function Load()
	local c = Client.load({
		auctionator = false,
		saved = { routeTargets = { [LEATHERWORKING] = 250 }, craftValue = "none" },
		data = {
			Thresholds = {
				[HELD_RECIPE] = { 225, 250, 275, 300 },
				[MARKET_RECIPE] = { 225, 250, 275, 300 },
			},
			RecipeData = {
				[HELD_RECIPE] = { skillLine = LEATHERWORKING, reagents = { { itemID = HELD_REAGENT, quantity = 1 } } },
				[MARKET_RECIPE] = {
					skillLine = LEATHERWORKING,
					reagents = { { itemID = MARKET_REAGENT, quantity = 1 } },
				},
			},
			TrainerFees = {},
			TrainerRanks = {},
			RankBooks = {},
			RankQuests = {},
			ItemSellPrices = {},
			GatheredBy = {},
			ProfessionTrainers = {},
			VendorPrices = {},
		},
	})
	c.professions = { { name = "Leatherworking", id = LEATHERWORKING, rank = 4, max = 300 } }
	c.known[HELD_RECIPE], c.known[MARKET_RECIPE] = true, true
	c.items[HELD_REAGENT] = { sell = 1 }
	c.items[MARKET_REAGENT] = { sell = 1 }
	-- Buying the held recipe's reagent is cheaper at first, so the route starts on it.
	c.ns.db.vendor[HELD_REAGENT] = 10
	c.ns.db.vendor[MARKET_REAGENT] = 20
	c.ns.Changed("prices")
	return c
end

local function Profession()
	return {
		skillLine = LEATHERWORKING,
		name = "Leatherworking",
		base = 225,
		modifier = 0,
		skill = 225,
		max = 300,
		capped = false,
	}
end

local function Crafts(plan)
	local ids = {}
	for index, craft in ipairs(plan.crafts) do
		ids[index] = craft.recipeID
	end
	return table.concat(ids, " ")
end

local function CraftCounts(plan)
	local parts = {}
	for index, craft in ipairs(plan.crafts) do
		parts[index] = craft.recipeID .. "x" .. craft.crafts
	end
	return table.concat(parts, " ")
end

local function Needs(ns, plan)
	local byItem = {}
	for _, item in ipairs(ns.RouteReagents(plan)) do
		byItem[item.itemID] = item.need
	end
	return byItem
end

local c = Load()
local ns = c.ns
local profession = Profession()
local started = ns.PlanRoute(profession)
equal(Crafts(started), tostring(HELD_RECIPE), "the route starts on the cheaper held recipe")

-- The player buys the route's list, which the bags now hold.
for _, item in ipairs(ns.RouteReagents(started)) do
	c.bags[item.itemID] = (c.bags[item.itemID] or 0) + item.need
end
c.Fire("BAG_UPDATE_DELAYED")
c.Advance(0)

-- A market scan makes the other recipe look cheaper per craft before the bags are counted: its reagent stays low,
-- while the held one's replacement price rose.
ns.db.vendor[HELD_REAGENT] = 100
c.items[HELD_REAGENT].sell = 100
ns.db.vendor[MARKET_REAGENT] = 60
ns.Changed("prices")
ns.Changed("replan")
equal(Crafts(ns.PlanRoute(profession)), tostring(HELD_RECIPE), "a replan keeps the recipes the bought materials fit")

-- With too few of them held to cover the route, the other recipe buys less: the route spends the held copies and
-- then switches, so a cheaper route still wins after counting holdings.
c.bags[HELD_REAGENT] = 5
c.Fire("BAG_UPDATE_DELAYED")
c.Advance(0)
ns.Changed("replan")
local replanned = ns.PlanRoute(profession)
equal(replanned.crafts[1].recipeID, HELD_RECIPE, "the five held copies still go first")
equal(replanned.crafts[#replanned.crafts].recipeID, MARKET_RECIPE, "the cheaper route takes over once they run out")

-- #1157: a replan while the player is still inside the shopping batch's target keeps that target. The rolling
-- default moves on only once the batch is reached, so the replan asks for no reagents the player is not already
-- shopping for.
do
	local ROLLING = 166
	local RECIPE, OTHER = 7101, 7102
	local REAGENT, OTHER_REAGENT = 7201, 7202
	local r = Client.load({
		auctionator = false,
		saved = { craftValue = "none" },
		data = {
			Thresholds = { [RECIPE] = { 1, 50, 200, 400 }, [OTHER] = { 1, 50, 200, 400 } },
			RecipeData = {
				[RECIPE] = { skillLine = ROLLING, reagents = { { itemID = REAGENT, quantity = 1 } } },
				[OTHER] = { skillLine = ROLLING, reagents = { { itemID = OTHER_REAGENT, quantity = 1 } } },
			},
			TrainerFees = {},
			TrainerRanks = {},
			RankBooks = {},
			RankQuests = {},
			ItemSellPrices = {},
			GatheredBy = {},
			ProfessionTrainers = {},
			VendorPrices = {},
		},
	})
	local rns = r.ns
	r.professions = { { name = "Engineering", id = ROLLING, rank = 4, max = 300 } }
	r.known[RECIPE], r.known[OTHER] = true, true
	r.items[REAGENT], r.items[OTHER_REAGENT] = { sell = 1 }, { sell = 1 }
	rns.db.vendor[REAGENT], rns.db.vendor[OTHER_REAGENT] = 10, 20
	rns.Changed("prices")
	local function Rolling(base)
		return {
			skillLine = ROLLING,
			name = "Engineering",
			base = base,
			modifier = 0,
			skill = base,
			max = 300,
			capped = false,
		}
	end
	local first = rns.PlanRoute(Rolling(225))
	equal(first.target, 250, "the rolling target starts one batch ahead")
	local followed = rns.PlanRoute(Rolling(235))
	equal(followed.target, 250, "leveling inside the batch keeps its target")
	rns.Changed("replan")
	local replannedRolling = rns.PlanRoute(Rolling(235))
	equal(replannedRolling.target, 250, "a replan inside the batch keeps its target")
	equal(CraftCounts(replannedRolling), CraftCounts(followed), "and asks for the crafts already planned")
	local before, after = Needs(rns, followed), Needs(rns, replannedRolling)
	equal(after[REAGENT], before[REAGENT], "so the shopping list is the one already bought")
	equal(after[OTHER_REAGENT], nil, "with no new reagent recipe bought")
end

-- #1157: the shopping list buys the raw inputs of a sub-craft, not the intermediate it makes. A replan whose
-- market turned against that sub-craft must still use the raw inputs in the bags instead of switching to a recipe
-- that needs a new shopping trip.
do
	local RAW = 167
	local PARENT, MARKET, MAKER = 7301, 7302, 7303
	local BOLT, SILK, NEW_REAGENT = 7401, 7402, 7403
	local r = Client.load({
		auctionator = false,
		saved = { routeTargets = { [RAW] = 250 }, craftValue = "none" },
		data = {
			Thresholds = {
				[PARENT] = { 200, 250, 275, 300 },
				[MARKET] = { 200, 250, 275, 300 },
				[MAKER] = { 1, 40, 60, 80 },
			},
			RecipeData = {
				[PARENT] = { skillLine = RAW, reagents = { { itemID = BOLT, quantity = 1 } } },
				[MARKET] = { skillLine = RAW, reagents = { { itemID = NEW_REAGENT, quantity = 1 } } },
				[MAKER] = {
					skillLine = RAW,
					reagents = { { itemID = SILK, quantity = 1 } },
					output = { itemID = BOLT, quantity = 1 },
				},
			},
			TrainerFees = {},
			TrainerRanks = {},
			RankBooks = {},
			RankQuests = {},
			ItemSellPrices = {},
			GatheredBy = {},
			ProfessionTrainers = {},
			VendorPrices = {},
		},
	})
	local rns = r.ns
	r.professions = { { name = "Tailoring", id = RAW, rank = 4, max = 300 } }
	r.known[PARENT], r.known[MARKET], r.known[MAKER] = true, true, true
	r.items[BOLT], r.items[SILK], r.items[NEW_REAGENT] = { sell = 1 }, { sell = 1 }, { sell = 1 }
	rns.db.vendor[SILK], rns.db.vendor[NEW_REAGENT] = 10, 20
	rns.Changed("prices")
	local function Raw(base)
		return {
			skillLine = RAW,
			name = "Tailoring",
			base = base,
			modifier = 0,
			skill = base,
			max = 300,
			capped = false,
		}
	end
	local startedRaw = rns.PlanRoute(Raw(225))
	equal(CraftCounts(startedRaw), PARENT .. "x" .. startedRaw.crafts[1].crafts, "the route makes its own intermediate")
	local bought = Needs(rns, startedRaw)
	for itemID, need in pairs(bought) do
		r.bags[itemID] = need
	end
	r.Fire("BAG_UPDATE_DELAYED")
	r.Advance(0)
	-- The intermediate turns expensive at market while the raw input rises: the other recipe now looks cheaper
	-- before the bags are read.
	rns.db.vendor[SILK] = 100
	r.items[SILK].sell = 100
	rns.db.vendor[BOLT] = 200
	r.items[BOLT].sell = 200
	rns.Changed("prices")
	rns.Changed("replan")
	local replannedRaw = rns.PlanRoute(Raw(225))
	equal(Crafts(replannedRaw), tostring(PARENT), "a replan keeps making the intermediate from the bought raw inputs")
	local after = Needs(rns, replannedRaw)
	equal(after[SILK], bought[SILK], "and the raw inputs already bought stay the whole shopping list")
	equal(after[NEW_REAGENT], nil, "with no new market reagent to buy")
end

-- #1157: a held pool lasts as long as the average crafts a leg takes, not the 95% count of one skill point. With the
-- exact budget the first plan bought, a replan must not drain the pool early and switch recipes mid-leg.
do
	local LEG = 168
	local LEG_RECIPE, LEG_MARKET = 7501, 7502
	local LEG_REAGENT, NEW_REAGENT = 7601, 7602
	local r = Client.load({
		auctionator = false,
		saved = { routeTargets = { [LEG] = 225 }, craftValue = "none" },
		data = {
			Thresholds = {
				[LEG_RECIPE] = { 180, 200, 215, 230 },
				[LEG_MARKET] = { 180, 200, 215, 230 },
			},
			RecipeData = {
				[LEG_RECIPE] = { skillLine = LEG, reagents = { { itemID = LEG_REAGENT, quantity = 1 } } },
				[LEG_MARKET] = { skillLine = LEG, reagents = { { itemID = NEW_REAGENT, quantity = 1 } } },
			},
			TrainerFees = {},
			TrainerRanks = {},
			RankBooks = {},
			RankQuests = {},
			ItemSellPrices = {},
			GatheredBy = {},
			ProfessionTrainers = {},
			VendorPrices = {},
		},
	})
	local rns = r.ns
	r.professions = { { name = "Blacksmithing", id = LEG, rank = 4, max = 300 } }
	r.known[LEG_RECIPE], r.known[LEG_MARKET] = true, true
	r.items[LEG_REAGENT], r.items[NEW_REAGENT] = { sell = 1 }, { sell = 1 }
	rns.db.vendor[LEG_REAGENT], rns.db.vendor[NEW_REAGENT] = 10, 20
	rns.Changed("prices")
	local function Leg()
		return {
			skillLine = LEG,
			name = "Blacksmithing",
			base = 220,
			modifier = 0,
			skill = 220,
			max = 300,
			capped = false,
		}
	end
	local startedLeg = rns.PlanRoute(Leg())
	equal(startedLeg.crafts[1].recipeID, LEG_RECIPE, "the yellow leg starts on the cheaper held recipe")
	local budget = startedLeg.crafts[1].crafts
	r.bags[LEG_REAGENT] = budget
	r.Fire("BAG_UPDATE_DELAYED")
	r.Advance(0)
	rns.db.vendor[LEG_REAGENT] = 100
	r.items[LEG_REAGENT].sell = 100
	rns.Changed("prices")
	rns.Changed("replan")
	local replannedLeg = rns.PlanRoute(Leg())
	equal(Crafts(replannedLeg), tostring(LEG_RECIPE), "a replan keeps the held recipe for the whole yellow leg")
	equal(CraftCounts(replannedLeg), LEG_RECIPE .. "x" .. budget, "with the budget the bought copies cover")
end

-- #1157: sub-craft pool draining keeps whole-batch surplus in bags across skill points, both on yellow legs with
-- fractional expected crafts and on multi-output sub-crafts (quantity = 2), and inspects depth-2 sub-crafts.
do
	local SUB = 169
	local MAKER, PARENT, MARKET = 7701, 7702, 7703
	local RAW, BOLT, OTHER = 7801, 7802, 7803
	local r = Client.load({
		auctionator = false,
		saved = { routeTargets = { [SUB] = 220 }, craftValue = "none" },
		data = {
			Thresholds = {
				[MAKER] = { 100, 120, 130, 140 },
				[PARENT] = { 180, 200, 215, 230 },
				[MARKET] = { 180, 200, 215, 230 },
			},
			RecipeData = {
				[MAKER] = {
					skillLine = SUB,
					reagents = { { itemID = RAW, quantity = 1 } },
					output = { itemID = BOLT, quantity = 1 },
				},
				[PARENT] = { skillLine = SUB, reagents = { { itemID = BOLT, quantity = 1 } } },
				[MARKET] = { skillLine = SUB, reagents = { { itemID = OTHER, quantity = 1 } } },
			},
			TrainerFees = {},
			TrainerRanks = {},
			RankBooks = {},
			RankQuests = {},
			ItemSellPrices = {},
			GatheredBy = {},
			ProfessionTrainers = {},
			VendorPrices = {},
		},
	})
	local rns = r.ns
	r.professions = { { name = "Tailoring", id = SUB, rank = 4, max = 300 } }
	r.known[MAKER], r.known[PARENT], r.known[MARKET] = true, true, true
	r.items[RAW], r.items[BOLT], r.items[OTHER] = { sell = 1 }, { sell = 1 }, { sell = 1 }
	rns.db.vendor[RAW], rns.db.vendor[BOLT], rns.db.vendor[OTHER] = 10, 50, 25
	rns.Changed("prices")
	local function Sub(skill)
		return {
			skillLine = SUB,
			name = "Tailoring",
			base = skill,
			modifier = 0,
			skill = skill,
			max = 300,
			capped = false,
		}
	end
	local first = rns.PlanRoute(Sub(205))
	equal(Crafts(first), tostring(PARENT), "yellow sub-craft leg starts on the cheaper sub-craft recipe")
	r.bags[RAW] = first.crafts[1].crafts
	r.Fire("BAG_UPDATE_DELAYED")
	r.Advance(0)
	rns.db.vendor[RAW], rns.db.vendor[BOLT] = 100, 200
	r.items[RAW].sell, r.items[BOLT].sell = 100, 200
	rns.Changed("prices")
	rns.Changed("replan")
	local yellowReplanned = rns.PlanRoute(Sub(205))
	equal(
		Crafts(yellowReplanned),
		tostring(PARENT),
		"yellow sub-craft leg keeps surplus across fractional expected crafts"
	)

	-- Multi-output sub-craft (1 RAW -> 2 BOLT) over an orange leg (190 -> 200): 5 RAW makes 10 BOLT.
	rns.db.routeTargets[SUB] = 200
	rns.RecipeData[MAKER].output.quantity = 2
	r.bags[RAW] = 5
	r.Fire("BAG_UPDATE_DELAYED")
	r.Advance(0)
	rns.Changed("prices")
	rns.Changed("replan")
	local multiReplanned = rns.PlanRoute(Sub(190))
	equal(
		Crafts(multiReplanned),
		tostring(PARENT),
		"multi-output sub-craft (quantity = 2) keeps leftover intermediate across skill points"
	)
end

Client.report("replan_held_spec")

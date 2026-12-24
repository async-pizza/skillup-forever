local Client = dofile("tests/client.lua")
local equal = Client.equal

local TAILORING = 197
local FIRST, SECOND = 9101, 9102
local CLOTH, SILK = 9201, 9202

local function Load(saved, name, skill, clothPrice, silkPrice, silkCount)
	local c = Client.load({
		boot = false,
		auctionator = false,
		saved = saved or { routeTargets = { [TAILORING] = 8 } },
		data = {
			Thresholds = { [FIRST] = { 1, 50, 50, 50 }, [SECOND] = { 1, 50, 50, 50 } },
			RecipeData = {
				[FIRST] = { skillLine = TAILORING, reagents = { { itemID = CLOTH, quantity = 1 } } },
				[SECOND] = { skillLine = TAILORING, reagents = { { itemID = SILK, quantity = 1 } } },
			},
			TrainerFees = {},
			VendorPrices = { [CLOTH] = clothPrice, [SILK] = silkPrice },
			GatheredBy = {},
		},
	})
	c.player.name = name
	c.professions = { { name = "Tailoring", id = TAILORING, rank = skill, max = 75 } }
	c.known[FIRST], c.known[SECOND] = true, true
	c.bags[SILK] = silkCount
	c.Boot()
	return c
end

local function Plan(c)
	return c.ns.PlanRoute(c.ns.RouteProfessions()[TAILORING])
end

local started = Load(nil, "Tester", 4, 500, 800)
local first = Plan(started)
equal(first.crafts[1].recipeID, FIRST, "the cheaper recipe starts the unlocked route")
started.ns.SetLockedRoute(TAILORING, first)
equal(started.ns.HasLockedRoute(TAILORING), true, "locking saves the current recipe bands")

local reopened = Load(started.ns.db, "Tester", 5, nil, 300, 3)
local saved = Plan(reopened)
equal(saved.locked, true, "the plan was restored from saved variables")
equal(saved.target, 8, "the saved target survives a login")
equal(saved.crafts[1].recipeID, FIRST, "having different materials and no price for the saved recipe keeps it")
equal(saved.crafts[1].from, 5, "restoring drops the completed points")
equal(saved.crafts[1].crafts, 3, "the remaining craft count reflects the current skill")
reopened.ns.Changed("replan")
equal(Plan(reopened).crafts[1].recipeID, FIRST, "a general replan respects the saved recipe order")

local alt = Load(started.ns.db, "Alt", 5, 800, 300, 3)
equal(alt.ns.HasLockedRoute(TAILORING), false, "another character computes its own plan")
equal(Plan(alt).crafts[1].recipeID, SECOND, "another character can follow a different recipe")

local finished = Load(started.ns.db, "Tester", 8, 800, 300, 3)
equal(#Plan(finished).crafts, 0, "a completed locked plan does not choose another batch")
equal(finished.ns.HasLockedRoute(TAILORING), true, "a completed plan can be forgotten explicitly")

local unavailable = Load(started.ns.db, "Tester", 5, 800, 300, 3)
unavailable.known[FIRST] = nil
unavailable.ns.Changed("recipes")
equal(Plan(unavailable).lockedUnavailable, true, "an unavailable recipe leaves the saved plan visible as blocked")
equal(#Plan(unavailable).crafts, 0, "a blocked locked plan does not substitute other crafts")

reopened.ns.SetLockedRoute(TAILORING)
equal(reopened.ns.HasLockedRoute(TAILORING), false, "forget clears the saved route")
equal(Plan(reopened).crafts[1].recipeID, SECOND, "forget immediately picks from the current materials and prices")

local unpriced = Load(nil, "Tester", 4, 500, nil, 2)
local usingBags = Plan(unpriced)
equal(usingBags.crafts[1].recipeID, SECOND, "the planner can use owned units without a market price")
equal(usingBags.crafts[1].crafts, 2, "the unpriced recipe uses only what is in the bags")
equal(usingBags.crafts[2].recipeID, FIRST, "the route switches once the owned units are spent")
equal(unpriced.ns.StepCost(SECOND, 2, usingBags.crafts[1]), 0, "owned inputs require no new purchase")

print("locked_route_spec: passed")

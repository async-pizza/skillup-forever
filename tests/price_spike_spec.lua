local Client = dofile("tests/client.lua")

local saved = { routeTargets = {}, trackedProfessions = {} }
local c = Client.load({ boot = false, saved = saved, auctionator = true })
local ns = c.ns
local professions = { [164] = "Blacksmithing", [197] = "Tailoring", [202] = "Engineering" }
for id, name in pairs(professions) do
	saved.routeTargets[id], saved.trackedProfessions[id] = 300, true
	c.professions[#c.professions + 1] = { name = name, id = id, rank = 1, max = 300 }
end
local merchantItems = {}
for recipeID, recipe in pairs(ns.RecipeData) do
	for _, reagent in ipairs(recipe.reagents) do
		local id = reagent.itemID
		c.auction[id] = 1000
		c.items[id] = { name = "Reagent " .. id, sell = 1 }
		if recipe.skillLine == 197 then
			merchantItems[id] = true
		end
	end
	if recipe.output then
		local id = recipe.output.itemID
		c.auction[id] = 1000
		c.items[id] = { name = "Craft " .. id, sell = 1 }
	end
	local lesson = ns.TrainerFees[recipeID]
	c.known[recipeID] = lesson ~= nil or (ns.Thresholds[recipeID] and ns.Thresholds[recipeID][1] == 1) or nil
	local scroll = ns.RecipeScrolls[recipeID]
	if recipe.skillLine == 197 and scroll then
		merchantItems[scroll[1]] = true
	end
end
c.G.OBJECTIVE_DASH_STYLE_HIDE = 0
c.Boot()
c.G.debugprofilestop = function()
	return os.clock() * 1000
end
local count = 0
local original = ns.Model.PlanWithTraining
ns.Model.PlanWithTraining = function(...)
	count = count + 1
	return original(...)
end

local function Profile(label, event, firstFrame)
	count = 0
	local peak, finished, buildsInEvent = 0, nil, nil
	for frame = 1, 1200 do
		local started = os.clock()
		if frame == 1 then
			event()
			buildsInEvent = count
		end
		c.Advance(1 / 60)
		for _, widget in ipairs(c.frames) do
			local run = widget:GetScript("OnUpdate")
			if run and widget:IsShown() then
				run(widget, 1 / 60)
			end
		end
		if frame == 1 then
			c.Tracker()
			if firstFrame then
				firstFrame()
			end
		end
		local tracked, pending = ns.TrackedNeeds()
		peak = math.max(peak, (os.clock() - started) * 1000)
		if not pending then
			finished = tracked
			break
		end
	end
	assert(finished, label .. " did not finish its routes")
	local redraw = os.clock()
	c.Advance(1 / 60)
	peak = math.max(peak, (os.clock() - redraw) * 1000)
	local plans = {}
	for _, entry in ipairs(finished) do
		local plan = entry.plan
		Client.equal(plan.target, 300, "the saved route targets 300")
		Client.equal(plan.reached, 300, "the route reaches its target")
		plans[plan.profession.skillLine] = plan
	end
	Client.equal(#finished, 3, "all three tracked routes are available")
	print(string.format("%s: %d plans (%d in event), %.2f ms peak", label, count, buildsInEvent, peak))
	return count, plans, buildsInEvent
end

local login, _, loginImmediate = Profile("login", function()
	c.Fire("PLAYER_ENTERING_WORLD")
	c.EnterWorld()
end)
local merchant, _, merchantImmediate = Profile("merchant", function()
	c.npc = { id = 1234, name = "Trader" }
	c.merchant = {}
	for itemID in pairs(merchantItems) do
		c.merchant[#c.merchant + 1] = { itemID = itemID, price = 200, stackCount = 1 }
	end
	c.Fire("MERCHANT_SHOW")
end)
local merchantTab = assert(rawget(c.G, "SkillUpForeverMerchantTab"))
local merchantPage = assert(rawget(c.G, "SkillUpForeverMerchantPage"))
merchantTab.scripts.OnClick(merchantTab)
local merchantUpdate = Profile("merchant restock with Reagents selected", function()
	for _, offer in ipairs(c.merchant) do
		offer.price = offer.price + 1
	end
	c.Fire("MERCHANT_UPDATE")
end, function()
	Client.equal(merchantPage:IsShown(), true, "refreshing prices keeps the selected Reagents page open")
end)
Client.equal(merchantUpdate <= 3, true, "restocking rebuilds each affected route at most once")
c.merchant = nil
c.Fire("MERCHANT_CLOSED")
local beforeAuction = {}
for _, entry in ipairs(ns.TrackedNeeds()) do
	beforeAuction[entry.plan.profession.skillLine] = entry.plan
end

local auction, afterAuction, auctionImmediate = Profile("auction", function()
	c.Fire("AUCTION_HOUSE_SHOW")
	for index = 1, 12 do
		c.auction[14256] = 50 + index
		c.AuctionatorScan()
	end
end)
local lastQuote = ns.Price(14256)
local hover = Profile("hover", function()
	local post = c.postCalls[c.G.Enum.TooltipDataType.Item][1]
	local tip = c.G.CreateFrame("GameTooltip")
	c.G.GameTooltip = tip
	post(tip, { id = 2589 })
end)

local repeatScan = Profile("unchanged auction observations", c.AuctionatorScan)
local ageOnly = Profile("auction observation age", function()
	c.auctionAge = 1
	c.AuctionatorScan()
end)
local explicitSearch, _, searchImmediate = Profile("explicit Tailoring price search", function()
	ns.ExpectRoutePrices({ { itemID = 14256 } }, 197)
	c.auction[14256] = 40
	c.AuctionatorScan()
	c.auction[14256] = 30
	c.AuctionatorScan()
end)
c.Fire("AUCTION_HOUSE_CLOSED")
local manual, _, manualImmediate = Profile("explicit replan", function()
	ns.Changed("replan")
end)
Profile("Questie becomes available", function()
	c.G.GetLibQuestieDB = Client.GetLibQuestieDB(Client.QuestieDB({
		items = { [765] = { vendors = { 1313 } } },
		npcs = { [1313] = { name = "Herbalism Supplier" } },
	}))
	c.Fire("ADDON_LOADED", "Questie")
end)
local vendorRead = Profile("unrelated limited vendor read", function()
	ns.LimitedReagentPrice(765)
end)
Client.equal(login, 3, "login plans the three saved routes once")
Client.equal(merchant <= 3, true, "merchant opening plans each affected route at most once")
Client.equal(auction, 1, "a Felcloth price burst reaches Tailoring only")
Client.equal(hover, 0, "hover plans nothing")
Client.equal(loginImmediate, 0, "login queues route construction")
Client.equal(merchantImmediate, 0, "merchant opening queues route construction")
Client.equal(auctionImmediate, 0, "the price callbacks queue route construction")
Client.equal(afterAuction[164], beforeAuction[164], "Blacksmithing's cached plan is kept")
Client.equal(afterAuction[202], beforeAuction[202], "Engineering's cached plan is kept")
Client.equal(afterAuction[197] ~= beforeAuction[197], true, "Tailoring receives a fresh quote")
Client.equal(lastQuote.copper, 62, "the newest quote from the burst wins")
local function Recipes(plan)
	local ids = {}
	for _, craft in ipairs(plan.crafts) do
		ids[#ids + 1] = craft.recipeID
	end
	return table.concat(ids, ",")
end
Client.equal(
	Recipes(afterAuction[197]),
	Recipes(beforeAuction[197]),
	"an ordinary scan keeps the followed recipes in order"
)
Client.equal(repeatScan, 0, "unchanged observations replan nothing")
Client.equal(ageOnly, 0, "new quote ages update the display without repricing routes")
Client.equal(explicitSearch, 1, "an explicit quote search replans only the requested route")
Client.equal(searchImmediate, 0, "the explicit search still batches its callbacks")
Client.equal(manual, 3, "an explicit replan rebuilds the followed routes")
Client.equal(manualImmediate, 0, "an explicit replan also queues route construction")
Client.equal(ns.Catalogue.Status().questie, "ready", "the vendor catalogue was available")
Client.equal(vendorRead, 0, "reading Silverleaf stock vendors does not replan any tracked route")
Client.report("price_spike_spec")

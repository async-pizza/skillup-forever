-- luacheck: read globals scenario ADDON Sim
-- #683: clicking a route step selected its recipe behind SkillUp's own page. The client's crafting page is only
-- alpha-hidden while the side tab is SkillUp's, so showing it raises no OnShow and the hand-back never runs. The
-- click now gives the window back to the client first, then finds the recipe in the client's own list.
-- #840: ns.ShowRecipe is every SkillUp way to a recipe (Route, Gear, the shopping list, the tracker menu). It never
-- calls OpenRecipe, which closes an open window on this client, and the player's own row click selects.
-- #1062 / #972: after the route click, the native bag buttons must still reach protected item use.
local guarded = dofile("tests/sim/guarded_scenario.lua")(scenario, ADDON)
local ForeverCore = dofile("tests/forever_core.lua")
local Watch = dofile("tests/sim/frame_mutation_guard.lua")

local function OpenBlacksmithing(sim, settings)
	sim.world.professions = {
		{
			skillLineID = 164,
			name = "Blacksmithing",
			skill = 30,
			max = 75,
			categories = { { id = 1, name = "Materials" } },
			recipes = {
				{ id = 2660, name = "Rough Sharpening Stone", category = 1, itemID = 2862, reagents = { { 2835, 1 } } },
				{ id = 3115, name = "Rough Weightstone", category = 1, itemID = 3239, reagents = { { 2835, 1 } } },
			},
		},
	}
	sim:loadBlizzard("Blizzard_TokenUI:Camelot/Blizzard_TokenUI")
	sim:loadBlizzard("Blizzard_UIPanels_Game:BankFrame|TradeFrame")
	sim:loadBlizzard("Blizzard_MailFrame")
	sim.G.SetCVar("combinedBags", "1")
	sim:login({ savedVariables = { SkillUpForeverDB = settings } })
	sim:event("ADDON_LOADED", "Blizzard_TokenUI")

	return sim:openProfessions(164)
end

local CheckBagUse = dofile("tests/sim/secure_flows.lua").bag

local function RoutePage(frame)
	local function Find(region)
		for _, child in ipairs({ region:GetChildren() }) do
			if child.Profession ~= nil and child.RouteList ~= nil then
				return child
			end
			local found = Find(child)
			if found then
				return found
			end
		end
	end
	local page = assert(Find(frame), "the route page exists")
	assert(page:IsShown(), "the route page covers the crafting page")
	return page
end

guarded("Leaving a route cost tooltip leaves native bag hover and right-click secure", {
	addons = ForeverCore.addons(),
}, function(sim, probe)
	local frame = OpenBlacksmithing(sim, {})
	sim:input(function()
		sim.G.ForeverCore.ProfessionTabs.Select("skillup")
	end)
	sim:tick(0.3)
	local money = RoutePage(frame).Money
	assert(money:IsVisible(), "the route cost is visible")
	local native = sim.G.GameTooltip
	sim:hover(money)
	local tooltip = assert(sim.G.SkillUpForeverTooltip, "SkillUp created its tooltip")
	assert(tooltip:IsShown() and tooltip:IsOwned(money), "the route cost tooltip opened")
	assert(not native:IsShown(), "the route did not open the native tooltip")
	sim:leave()
	assert(not tooltip:IsShown(), "leaving the route cost dismissed its tooltip")
	CheckBagUse(sim, probe)
	sim:closeProfessions()
end)

local function RouteStep(sim, probe, gamepad)
	local stopWatching = Watch(sim, ADDON)
	local G = sim.G
	local frame = OpenBlacksmithing(sim, { pinnedRecipes = { ["Syrberus Ironhide-6941"] = { [3115] = 1 } } })
	assert(frame and frame:IsShown(), "the client's Professions window is open")
	if gamepad then
		G.SpellCanTargetItem = G.SpellCanTargetItem or function()
			return false
		end
		G.SpellStopTargeting = G.SpellStopTargeting or function() end
		sim:setGamepad(true)
		local itemCount = sim.impl["C_Item.GetItemCount"]
		sim.impl["C_Item.GetItemCount"] = function(itemID, ...)
			return itemID == 2835 and 5 or itemCount(itemID, ...)
		end
	end
	local tabs = G.ForeverCore.ProfessionTabs
	assert(tabs, "ForeverCore's ProfessionTabs module is loaded")

	-- The player selects SkillUp's side tab: the client's crafting page stays shown under it, at alpha 0.
	sim:input(function()
		tabs.Select("skillup")
	end)
	sim:tick(0.3)
	assert(tabs.Selected() == "skillup", "SkillUp's page is selected")
	assert(frame.CraftingPage:IsShown(), "the client's crafting page is still shown")
	assert(frame.CraftingPage:GetAlpha() == 0, "only alpha-hidden beneath SkillUp's page")

	local routePage = RoutePage(frame)

	local targetRouteRow
	routePage.RouteList.scrollBox:ForEachFrame(function(row)
		if row.Text and row.Text:GetText() == "Pinned: Rough Weightstone" and row.click then
			targetRouteRow = row
		end
	end)
	assert(targetRouteRow, "the route has a clickable Rough Weightstone step")

	local opened = {}
	-- The Forever client's answer to OpenRecipe in an open window, recorded in game (#840).
	sim.impl["C_TradeSkillUI.OpenRecipe"] = function(recipeID)
		opened[#opened + 1] = recipeID
		sim:closeProfessions()
		sim.events.fire("OPEN_RECIPE_RESPONSE", recipeID, 164, 164)
	end
	sim:hover(targetRouteRow)
	sim:click(targetRouteRow, "LeftButton")
	sim:tick(0.5)

	CheckBagUse(sim, probe)

	assert(#opened == 0, "the client is never asked to open the recipe")
	assert(frame:IsShown(), "the Professions window stays open")
	assert(tabs.Selected() == nil, "the window is the client's again")
	assert(frame.CraftingPage:GetAlpha() == 1, "the crafting page is visible")
	assert(frame.CraftingPage:IsShown(), "and still shown")
	assert(not routePage:IsShown(), "SkillUp's page stepped aside")
	local list = frame.CraftingPage.RecipeList
	assert(list.SearchBox:GetText() == "Rough Weightstone", "the client's search finds the recipe")
	-- Showing, initialising or selecting on the client's crafting page from addon code writes the state the craft
	-- path and bag item use read (#350). The opener leaves every field of the page, its schematic and its list
	-- as the client wrote them.
	local written = {}
	for label, owner in pairs({ page = frame.CraftingPage, form = frame.CraftingPage.SchematicForm, list = list }) do
		for key, slot in pairs(sim.taint.slots[owner] or {}) do
			if slot.addon == ADDON then
				written[#written + 1] = label .. "." .. tostring(key)
			end
		end
	end
	table.sort(written)
	assert(#written == 0, "the opener wrote the client's crafting page: " .. table.concat(written, ", "))
	local target
	for _, row in ipairs(sim:recipeRows()) do
		if row.recipeInfo.recipeID == 3115 then
			target = row.frame
		end
	end
	assert(target, "the recipe's row is listed")
	sim:click(target, "LeftButton")
	sim:advance(0.3)
	local now = frame.CraftingPage.SchematicForm:GetRecipeInfo()
	assert(now and now.recipeID == 3115, "the player's click on the client's row selects it")
	local violations = stopWatching()
	assert(violations == "", violations)
	if gamepad then
		local crafted
		sim.impl["C_TradeSkillUI.CraftRecipe"] = function(recipeID)
			assert(sim.taint.current == nil, "the gamepad craft is secure")
			crafted = recipeID
		end
		probe("gamepad crafting page Create", function()
			sim:click(frame.CraftingPage.CreateButton)
		end)
		assert(crafted == 3115, "the native gamepad crafting page crafts the requested recipe")
		sim:closeProfessions()
		sim:bindingSetChange()
	end
	sim:expectNoErrors(ADDON)
end

for _, input in ipairs({ "mouse", "gamepad" }) do
	guarded("A route step returns to the crafting page securely with " .. input, {
		addons = ForeverCore.addons(),
	}, function(sim, probe)
		RouteStep(sim, probe, input == "gamepad")
	end)
end

guarded("Auction reagent search leaves bag item use secure with the auction house open", {
	addons = ForeverCore.addons(),
}, function(sim, probe)
	local stopWatching = Watch(sim, ADDON)
	local G = sim.G
	local frame = OpenBlacksmithing(sim, {})
	-- The category menu needs names from the engine before the auction house can load.
	for _, api in ipairs({ "GetItemClassInfo", "GetItemSubClassInfo", "GetItemInventorySlotInfo" }) do
		sim.impl["C_Item." .. api] = function(class, subclass)
			return ("%s %s %s"):format(api, class, tostring(subclass))
		end
	end
	sim.items[2835] = { name = "Rough Stone" }
	assert(sim:loadBlizzard("Blizzard_AuctionHouseUI"), "Blizzard's auction house loaded")
	local house = assert(G.AuctionHouseFrame)
	sim:input(function()
		house:Show()
	end)
	sim:event("AUCTION_HOUSE_SHOW")
	sim:advance(0.3)
	assert(house:IsShown() and frame:IsShown(), "the auction house and Professions are open")
	local row = assert(sim:recipeRows()[1], "the recipe list has a row")
	sim:click(row.frame, "LeftButton")
	local search
	for _, child in ipairs({ frame.CraftingPage:GetChildren() }) do
		if child.Search and child.Count and child.Search:IsVisible() then
			search = child.Search
			break
		end
	end
	sim:click(assert(search, "SkillUp's reagent search is visible"))
	assert(house.SearchBar.SearchBox:GetText() == "Rough Stone", "the native search box contains the reagent")
	CheckBagUse(sim, probe)
	assert(house:IsShown(), "bag use ran with the auction house open")
	local violations = stopWatching()
	assert(violations == "", violations)
end)

guarded("priced recipe tooltip leaves protected bag and bank actions secure", {
	addons = ForeverCore.addons(),
}, function(sim)
	-- The native formatter's default stub is empty. Give this fixture visible coin text.
	sim.impl["C_CurrencyInfo.GetCoinTextureString"] = function(copper)
		return tostring(copper) .. "c"
	end
	OpenBlacksmithing(sim, { vendor = { [2835] = 100 } })
	local G = sim.G
	sim:hoverRecipe("Rough Sharpening Stone")
	local tooltip = assert(G.SkillUpForeverTooltip, "SkillUp created its tooltip")
	local money, lines = nil, {}
	for index = 1, tooltip:NumLines() do
		local left, right = G["SkillUpForeverTooltipTextLeft" .. index], G["SkillUpForeverTooltipTextRight" .. index]
		if left then
			lines[#lines + 1] = tostring(left:GetText())
			if left:GetText() == "Reagents" and right then
				money = right:GetText()
			end
		end
	end
	assert(money == "100c", "the recipe tooltip shows its priced reagent total: " .. table.concat(lines, " | "))
	sim:leave()
	assert(not tooltip:IsShown(), "leaving the native recipe row dismissed SkillUp's tooltip")
end)

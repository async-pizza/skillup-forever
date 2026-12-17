-- Run from the repository root: luajit tests/gathering_guide_spec.lua
-- The tracker's header menu hands a route's missing gathered materials to Gathering Guide Forever's farm list
-- through its public API, and offers nothing extra when that addon is not installed (#1091).
local Client = dofile("tests/client.lua")
local equal = Client.equal

local FROM_ORE = 101
local ORE = 2770
local LABEL = "Farm gathered materials in Gathering Guide"

local c = Client.load({
	boot = false,
	saved = { valueGathered = false, gatheredValueSeen = true, routeTargets = { [164] = 20 } },
	data = {
		Thresholds = { [FROM_ORE] = { 1, 30, 45, 60 } },
		RecipeData = { [FROM_ORE] = { skillLine = 164, reagents = { { itemID = ORE, quantity = 2 } } } },
		TrainerFees = {},
		TrainerRanks = {},
		ItemSellPrices = {},
		GatheredBy = { [ORE] = 186 },
		VendorPrices = {},
		ProfessionTrainers = {},
		ScrollDrops = {},
		WorldDrops = {},
	},
})
local ns = c.ns
c.spells = { [FROM_ORE] = "Copper Chain Belt" }
c.known = { [FROM_ORE] = true }
c.items = { [ORE] = { name = "Copper Ore", sell = 5 } }
c.professions = {
	{ name = "Blacksmithing", icon = 136241, rank = 1, max = 75, id = 8164 },
	{ name = "Mining", icon = 136248, rank = 50, max = 75, id = 8186 },
}
c.Boot()
ns.SetCollectMode("gather")
c.EnterWorld()
c.Advance(0)
ns.SetTracked(164, true)
c.EnterWorld()
c.Advance(0)
c.G.Professions = {
	GetProfessionInfo = function()
		return { professionName = "Blacksmithing", professionID = 164 }
	end,
}
local module = c.G.SkillUpForeverObjectiveTracker
local block = c.Tracker()[1]

---@return table[]
local function MenuButtons()
	local root = { buttons = {} }
	function root.CreateTitle() end
	function root.CreateButton(_, text, action)
		local button = { text = text, action = action, buttons = {} }
		function button.CreateButton() end
		function button.SetScrollMode() end
		function button:SetTooltip(callback)
			self.tooltip = callback
		end
		root.buttons[#root.buttons + 1] = button
		return button
	end
	dofile("tests/tracker_menu.lua")(module, block, root)
	return root.buttons
end

---@return table?
local function FarmLine()
	for _, button in ipairs(MenuButtons()) do
		if button.text == LABEL then
			return button
		end
	end
	return nil
end

equal(FarmLine(), nil, "without Gathering Guide the menu has no hand-off line")

local farmed
c.G.GatheringGuideForever = {
	API = {
		version = 1,
		Farm = function(items)
			farmed = items
			return 1, {}
		end,
		Rank = function()
			return true
		end,
	},
}
local line = FarmLine()
equal(line ~= nil, true, "with Gathering Guide the menu offers the hand-off")
line.action()
local need = 0
for _, item in ipairs(block.items) do
	if item.itemID == ORE then
		need = need + item.need
	end
end
equal(need > 0, true, "the route needs ore")
equal(farmed and farmed["Copper Ore"], need, "the ore the route lacks goes to the farm list by its English name")

c.locale = "deDE"
equal(FarmLine(), nil, "a non-English client cannot name the items in English, so offers nothing")
c.locale = "enUS"

c.G.GatheringGuideForever = { API = { version = 2 } }
equal(FarmLine(), nil, "an API version SkillUp does not know is left alone")
c.G.GatheringGuideForever = nil

print("gathering_guide_spec: ok")

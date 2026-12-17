-- Run from the repository root: luajit tests/cooldown_route_spec.lua
-- Issue #831, reported in #1241: an Alchemy route at 225 to 275 cannot be walked if it plans repeated crafts of a
-- recipe with a cooldown, such as a transmute. The planner leaves a cooldown recipe behind every repeatable one,
-- but still plans it when nothing repeatable can gain skill, and the route page shows its cooldown.
local Client = dofile("tests/client.lua")
local equal = Client.equal

local ALCHEMY = 171
local IRON_GOLD, MITHRIL_TRUESILVER = 11479, 11480
-- Two ordinary Alchemy recipes known at 225 that together carry the route to 275.
local ELIXIR, TRANS = 11453, 11464

local function Load(known, vendor, target)
	local c = Client.load({
		auctionator = false,
		saved = { craftValue = "none", vendor = vendor },
	})
	c.level = 60
	c.professions = { { name = "Alchemy", id = ALCHEMY, rank = 225, max = 225 } }
	for recipeID in pairs(known) do
		c.known[recipeID] = true
	end
	c.spells[IRON_GOLD] = "Transmute: Iron to Gold"
	c.spells[MITHRIL_TRUESILVER] = "Transmute: Mithril to Truesilver"
	c.spells[ELIXIR] = "Elixir of Dream Vision"
	c.spells[TRANS] = "Transmute: Air to Fire"
	c.items[3575] = { name = "Iron Bar" }
	c.items[3860] = { name = "Mithril Bar" }
	c.items[3577] = { name = "Gold Bar" }
	c.items[6037] = { name = "Truesilver Bar" }
	c.ns.db.routeTargets[ALCHEMY] = target
	return c
end

local function Plan(c)
	local ns = c.ns
	return ns.PlanRoute(ns.RouteProfessions()[ALCHEMY])
end

-- The transmute bars are cheap, so before the fix the planner picked them over the expensive ordinary recipes.
local transmuteVendor = {
	[3575] = 1,
	[3860] = 1,
	[3358] = 50,
	[8831] = 50,
	[8925] = 10,
	[8838] = 50,
	[8845] = 50,
}
local route = Plan(
	Load({ [IRON_GOLD] = true, [MITHRIL_TRUESILVER] = true, [ELIXIR] = true, [TRANS] = true }, transmuteVendor, 275)
)
equal(route.reached, 275, "the repeatable recipes carry the route to the target")
local usedTransmute = false
for _, craft in ipairs(route.crafts) do
	if craft.recipeID == IRON_GOLD or craft.recipeID == MITHRIL_TRUESILVER then
		usedTransmute = true
	end
end
equal(usedTransmute, false, "a route with repeatable recipes plans no cooldown transmute")

-- With only the transmute learned it is still planned, carrying its cooldown to the step and to the route tooltip.
local c = Load({ [IRON_GOLD] = true }, { [3575] = 1 }, 235)
local ns = c.ns
local plan = Plan(c)
equal(plan.reached, 235, "the only recipe that gains skill is still planned")
local transmuteCraft
for _, craft in ipairs(plan.crafts) do
	if craft.recipeID == IRON_GOLD then
		transmuteCraft = craft
	end
end
equal(transmuteCraft ~= nil, true, "the route crafts the transmute")
equal(transmuteCraft and transmuteCraft.cooldown, 3600, "the craft step carries its cooldown in seconds")

-- Render through the route page's own RenderRoute, as first_visit_prices_spec does, without replacing any addon
-- function or upvalue.
local seen = {}
local function Find(fn, wanted)
	if seen[fn] then
		return
	end
	seen[fn] = true
	for i = 1, 100 do
		local name, value = debug.getupvalue(fn, i)
		if not name then
			break
		end
		if name == wanted then
			return value
		end
		if type(value) == "function" then
			local result = Find(value, wanted)
			if result then
				return result
			end
		end
	end
end
local RenderRoute = assert(Find(ns.AttachRoute, "RenderRoute"), "loaded RenderRoute closure")
local rows = {}
local list = setmetatable({}, {
	__index = function(_, key)
		return function(_, row)
			if key == "Add" or key == "Line" then
				rows[#rows + 1] = row
			end
		end
	end,
})
RenderRoute(list, plan)
local craftRow
for _, row in ipairs(rows) do
	if row.text and row.text:find("Craft", 1, true) then
		craftRow = row
	end
end
assert(craftRow, "real route craft row")

local doubleLines, normalLines = {}, {}
c.G.GameTooltip_AddColoredDoubleLine = function(_, left, right)
	doubleLines[#doubleLines + 1] = { left = left, right = right }
end
c.G.GameTooltip_AddNormalLine = function(_, text)
	normalLines[#normalLines + 1] = text
end
c.G.GameTooltip_AddInstructionLine = function() end
c.G.Professions = false
for _, color in pairs(ns.COLORS) do
	if not color.WrapTextInColorCode then
		color.WrapTextInColorCode = function(_, text)
			return text
		end
	end
end
local tooltip = setmetatable({}, {
	__index = function()
		return function() end
	end,
})
local function HasLine(left, right)
	for _, line in ipairs(doubleLines) do
		if line.left == left and line.right == right then
			return true
		end
	end
	return false
end
local function HasNormal(text)
	for _, line in ipairs(normalLines) do
		if line == text then
			return true
		end
	end
	return false
end

craftRow.tooltip(tooltip)
equal(HasLine(ns.L["Cooldown"], "1 hr"), true, "the tooltip names the cooldown length")
equal(HasLine(ns.L["Cooldown remaining"], "59 min"), false, "with no running cooldown no remaining line shows")
equal(HasNormal(ns.L["One craft per cooldown."]), true, "the tooltip explains that a cooldown allows one craft")

doubleLines, normalLines = {}, {}
c.cooldowns[IRON_GOLD] = 3540
craftRow.tooltip(tooltip)
equal(HasLine(ns.L["Cooldown"], "1 hr"), true, "the cooldown length still shows while running")
equal(HasLine(ns.L["Cooldown remaining"], "59 min"), true, "and the tooltip shows the time left from the client")

Client.report("cooldown_route_spec")

-- luacheck: read globals scenario ADDON
-- #1201, #1203: replacing ScrollBox's data provider causes Blizzard's recipe selection to write
-- SchematicForm.currentRecipeInfo under SkillUp's taint, which then taints BankPanel.bankType when the bank opens
-- beside Professions and blocks bag right-clicks. With sortGameRows on, UI/RecipeRows.lua leaves the client's
-- provider and nodes alone and moves the client's own row frames with ClearAllPoints/SetPoint.
-- This scenario verifies clicks on moved rows, crafting (Create and Create All), scrolling via wheel and scrollbar,
-- offscreen rows staying non-hittable, SkillUp-owned unlearned rows opening the preview, collapsed categories falling
-- back cleanly to the client's own order, and MayReorder (gamepad) restoring the client's layout.
local ForeverCore = dofile("tests/forever_core.lua")

local RECIPES = {
	{ id = 2547, name = "Redridge Goulash", itemID = 1082, difficulty = "optimal", reagent = 1015 },
	{ id = 2541, name = "Coyote Steak", itemID = 2684, difficulty = "easy", reagent = 2673 },
	{ id = 2545, name = "Cooked Crab Claw", itemID = 2682, difficulty = "optimal", reagent = 2675 },
	{ id = 3371, name = "Blood Sausage", itemID = 3220, difficulty = "medium", reagent = 3173 },
	{ id = 6412, name = "Kaldorei Spider Kabob", itemID = 5472, difficulty = "trivial", reagent = 5465 },
	{ id = 3370, name = "Crocolisk Steak", itemID = 3662, difficulty = "medium", reagent = 2924 },
}

local EXPECTED = {
	skill = {
		"Kaldorei Spider Kabob",
		"Coyote Steak",
		"Blood Sausage",
		"Crocolisk Steak",
		"Cooked Crab Claw",
		"Redridge Goulash",
	},
	newest = {
		"Redridge Goulash",
		"Cooked Crab Claw",
		"Crocolisk Steak",
		"Blood Sausage",
		"Coyote Steak",
		"Kaldorei Spider Kabob",
	},
	chance = {
		"Cooked Crab Claw",
		"Crocolisk Steak",
		"Redridge Goulash",
		"Blood Sausage",
		"Coyote Steak",
		"Kaldorei Spider Kabob",
	},
	cost = {
		"Coyote Steak",
		"Blood Sausage",
		"Crocolisk Steak",
		"Redridge Goulash",
		"Cooked Crab Claw",
	},
	profit = {
		"Blood Sausage",
		"Coyote Steak",
		"Crocolisk Steak",
		"Redridge Goulash",
		"Cooked Crab Claw",
		"Kaldorei Spider Kabob",
	},
}

local function VisibleRowsInVisualOrder(sim)
	local visible = {}
	for _, row in ipairs(sim:recipeRows()) do
		if row.frame:GetEffectiveAlpha() > 0 then
			visible[#visible + 1] = row
		end
	end
	table.sort(visible, function(a, b)
		return a.frame:GetTop() > b.frame:GetTop()
	end)
	return visible
end

local function FindRowByName(sim, name)
	for _, row in ipairs(sim:recipeRows()) do
		if row.recipeInfo.name == name then
			return row
		end
	end
end

local function FindSkillUpScrollBar(list)
	for _, child in ipairs({ list:GetChildren() }) do
		if child ~= list.ScrollBar and child.Track and child.Track.Thumb and child.SetScrollPercentage then
			return child
		end
	end
end

local function SetupCooking(sim, fillerCount)
	local recipes = {}
	for _, r in ipairs(RECIPES) do
		recipes[#recipes + 1] = {
			id = r.id,
			name = r.name,
			itemID = r.itemID,
			difficulty = r.difficulty,
			category = 1,
			reagents = { { r.reagent, 1 } },
		}
	end
	for index = 1, (fillerCount or 0) do
		recipes[#recipes + 1] = {
			id = 99100 + index,
			name = ("A filler %02d"):format(index),
			itemID = 50000 + index,
			difficulty = "trivial",
			category = 1,
			reagents = { { 2672, 1 } },
		}
	end
	sim.world.professions = {
		{
			skillLineID = 185,
			name = "Cooking",
			skill = 120,
			max = 225,
			categories = { { id = 1, name = "Food" } },
			recipes = recipes,
		},
	}
	sim:runAs(
		"NaowhForever",
		[[
		NaowhForever = { AuctionPrice = function(itemID)
			local prices = { [1015] = 40, [2673] = 10, [2675] = 30, [3173] = 20, [5465] = 5, [2924] = 50,
				[1082] = 100, [2684] = 300, [2682] = 50, [3220] = 400, [5472] = 10, [3662] = 200 }
			return prices[itemID], GetServerTime()
		end }
	]]
	)
	local getInfo = sim.impl["C_TradeSkillUI.GetRecipeInfo"]
	sim.impl["C_TradeSkillUI.GetRecipeInfo"] = function(...)
		local info = getInfo(...)
		if info then
			info.canSkillUp = info.relativeDifficulty < 3
			info.canCreateMultiple = true
		end
		return info
	end
	sim.impl["C_TradeSkillUI.GetCraftableCount"] = function()
		return 5
	end
	sim.impl["C_Item.GetItemCount"] = function()
		return 5
	end
	sim.impl["C_Spell.GetSpellName"] = function(spellID)
		return "Spell " .. spellID
	end
	local crafts = {}
	sim.impl["C_TradeSkillUI.CraftRecipe"] = function(id, count)
		assert(sim.taint.current == nil, "craft executes securely")
		crafts[#crafts + 1] = { id, count }
	end
	return crafts
end

for _, mode in ipairs({ "skill", "newest", "chance", "cost", "profit" }) do
	scenario(
		"sortGameRows: moved row selects, crafts, scrolls and hides offscreen rows under " .. mode,
		{ addons = ForeverCore.addons() },
		function(sim)
			local crafts = SetupCooking(sim, mode == "cost" and 40 or 0)
			sim:login({
				savedVariables = {
					SkillUpForeverDB = {
						sortGameRows = true,
						sortMode = mode,
						priceSource = "naowh",
						craftValue = "auction",
					},
				},
			})
			local frame = sim:openProfessions(185)
			sim:advance(0.3)
			local page = frame.CraftingPage
			local list = page.RecipeList
			local box = list.ScrollBox

			local visible = VisibleRowsInVisualOrder(sim)
			for index, expectedName in ipairs(EXPECTED[mode]) do
				assert(
					visible[index] and visible[index].recipeInfo.name == expectedName,
					("row %d under %s is %s"):format(
						index,
						mode,
						tostring(visible[index] and visible[index].recipeInfo.name)
					)
				)
				assert(math.abs(visible[index].frame:GetTop() - (box:GetTop() - 21 * (index - 1))) < 1)
				sim:expectOnScreen(visible[index].frame)
			end

			local selected = page.SchematicForm:GetRecipeInfo()
			local native = sim:recipeRows()
			local target
			for index, row in ipairs(visible) do
				if
					native[index].frame ~= row.frame
					and row.recipeInfo.recipeID ~= selected.recipeID
					and row.recipeInfo.recipeID < 90000
				then
					target = row
					break
				end
			end
			assert(target, "a moved row other than the selected recipe is visible")

			sim:click(target.frame, "LeftButton")
			sim:advance(0.3)
			assert(frame:IsShown(), "Professions stays open after clicking a moved row")
			assert(
				page.SchematicForm:GetRecipeInfo().recipeID == target.recipeInfo.recipeID,
				"clicking the moved row selects its recipe"
			)

			for index, button in ipairs({ page.CreateButton, page.CreateAllButton }) do
				assert(button:IsVisible() and button:IsEnabled(), "create button " .. index .. " is ready")
				sim:click(button)
				assert(
					crafts[index]
						and crafts[index][1] == target.recipeInfo.recipeID
						and crafts[index][2] == (index == 1 and 1 or 5),
					"create button " .. index .. " crafted the selected recipe"
				)
			end

			if mode == "cost" then
				local scrollBar = assert(FindSkillUpScrollBar(list), "SkillUp draws its own scrollbar")
				assert(scrollBar:IsShown(), "SkillUp's scrollbar shows when content exceeds the viewport")
				assert(list.ScrollBar:GetAlpha() == 0, "the client's scrollbar is hidden while SkillUp scrolls")

				local offscreen = assert(FindRowByName(sim, "A filler 35"), "later recipe is realized")
				assert(offscreen.frame:GetEffectiveAlpha() == 0, "an offscreen row has zero alpha")
				assert(not offscreen.frame:IsMouseEnabled(), "an offscreen row is not hittable by mouse")
				assert(not offscreen.frame:IsMouseClickEnabled(), "an offscreen row cannot be clicked")
				assert(not offscreen.frame:IsMouseMotionEnabled(), "an offscreen row cannot raise hover tooltips")
				assert(
					not offscreen.frame.SkillUps:IsMouseEnabled(),
					"an offscreen row's SkillUps button is not hittable"
				)

				-- Model WoW's native Button default (mouse enabled) on a currently visible row before scrolling it off.
				local firstRow = assert(FindRowByName(sim, "Coyote Steak"))
				sim.run(function()
					firstRow.frame:EnableMouse(true)
					firstRow.frame.SkillUps:EnableMouse(true)
				end)
				assert(firstRow.frame:IsMouseEnabled(), "visible row starts mouse-enabled")

				-- Scroll down with the mouse wheel, then verify order and that top rows become non-hittable.
				for _ = 1, 8 do
					sim.widgets.dispatch(box, "OnMouseWheel", -1)
				end
				sim:advance(0.1)
				assert(not firstRow.frame:IsMouseEnabled(), "a row scrolled above the viewport is not hittable")
				assert(
					not firstRow.frame.SkillUps:IsMouseEnabled(),
					"a scrolled-off row's SkillUps button is not hittable"
				)
				assert(firstRow.frame:GetEffectiveAlpha() == 0, "a row scrolled above the viewport has zero alpha")

				-- Scroll to the end via SkillUp's scrollbar and confirm clamping + visual order.
				scrollBar:SetScrollPercentage(1, true)
				sim:advance(0.1)
				assert(offscreen.frame:GetEffectiveAlpha() == 1, "scrolling down makes the later row visible")
				assert(
					offscreen.frame:GetBottom() >= list:GetBottom() + 5 - 0.5,
					"visible bottom row stays above the 5px bottom border"
				)
				local afterScroll = VisibleRowsInVisualOrder(sim)
				assert(#afterScroll >= 5, "visible rows remain populated at the bottom")
				for index = 2, #afterScroll do
					assert(
						afterScroll[index - 1].frame:GetTop() > afterScroll[index].frame:GetTop(),
						"visible rows remain strictly ordered top-to-bottom after scrolling"
					)
				end
				-- Verify alphabetical order among filler rows (same cost/grey).
				local f34, f35 = FindRowByName(sim, "A filler 34"), FindRowByName(sim, "A filler 35")
				assert(f34.frame:GetTop() > f35.frame:GetTop(), "filler 34 stays above filler 35 after scrolling")
				sim:click(offscreen.frame, "LeftButton")
				sim:advance(0.1)
				assert(page.SchematicForm:GetRecipeInfo().recipeID == 99135, "clicking the scrolled-in row selects it")

				-- Scrolling further past the bottom stays clamped, and scrolling back to 0 restores top order & mouse.
				sim.widgets.dispatch(box, "OnMouseWheel", -10)
				sim:advance(0.05)
				assert(offscreen.frame:GetEffectiveAlpha() == 1, "scrolling past the end stays clamped to content")
				scrollBar:SetScrollPercentage(0, true)
				sim:advance(0.1)
				local backAtTop = VisibleRowsInVisualOrder(sim)
				assert(backAtTop[1].recipeInfo.name == "Coyote Steak", "scrolling back to top restores row 1")
				assert(
					firstRow.frame:IsMouseEnabled() and firstRow.frame.SkillUps:IsMouseEnabled(),
					"scrolling row 1 back into view restores its saved mouse state"
				)
				assert(offscreen.frame:GetEffectiveAlpha() == 0, "scrolling back hides the bottom row again")
			end

			sim:closeProfessions()
			sim:expectNoErrors(ADDON)
		end
	)
end

scenario(
	"sortGameRows: unlearned preview, collapsed category fallback, gamepad restore and reopen",
	{ addons = ForeverCore.addons() },
	function(sim)
		SetupCooking(sim, 0)
		sim:login({
			savedVariables = {
				SkillUpForeverDB = {
					sortGameRows = true,
					sortMode = "cost",
					showUnlearned = true,
					priceSource = "naowh",
					craftValue = "auction",
				},
			},
		})
		local frame = sim:openProfessions(185)
		sim:advance(0.3)
		local page = frame.CraftingPage
		local list = page.RecipeList
		local box = list.ScrollBox

		-- SkillUp draws its own unlearned rows below the learned rows, opening RecipePreview without SetDataProvider.
		local unlearnedButton
		for _, child in ipairs({ list:GetChildren() }) do
			if
				child ~= box
				and child ~= list.ScrollBar
				and child ~= list.FilterDropdown
				and child ~= list.SearchBox
			then
				for _, sub in ipairs({ child:GetChildren() }) do
					if sub:IsObjectType("Button") and sub:IsShown() and sub.data and sub.data.recipeInfo then
						unlearnedButton = sub
						break
					end
				end
			end
			if unlearnedButton then
				break
			end
		end
		assert(unlearnedButton, "SkillUp draws its own unlearned recipe row frames")
		local selectedBefore = page.SchematicForm:GetRecipeInfo().recipeID
		sim:click(unlearnedButton, "LeftButton")
		sim:advance(0.1)
		assert(page.SchematicForm.OutputText:GetAlpha() == 0, "clicking SkillUp's unlearned row opens RecipePreview")
		assert(
			page.SchematicForm:GetRecipeInfo().recipeID == selectedBefore,
			"previewing an unlearned row leaves the client's selected recipe untouched"
		)
		local learnedTop = VisibleRowsInVisualOrder(sim)[1]
		sim:click(learnedTop.frame, "LeftButton")
		sim:advance(0.1)
		assert(page.SchematicForm.OutputText:GetAlpha() > 0, "clicking a learned row closes the preview")

		-- Gamepad on (MayReorder false) restores the client's own layout and scrollbar.
		sim:setGamepad(true)
		sim:advance(0.2)
		assert(list.ScrollBar:GetAlpha() == 1, "gamepad restores Blizzard's scrollbar")
		sim:setGamepad(false)
		sim:advance(0.2)
		assert(list.ScrollBar:GetAlpha() == 0, "leaving gamepad resumes SkillUp's row layout")
		assert(VisibleRowsInVisualOrder(sim)[1].recipeInfo.name == "Coyote Steak", "sorted order returns after gamepad")

		-- Collapsed category containing recipes falls back cleanly to the client's own order, then resumes on expand.
		local root = box:GetDataProvider():GetRootNode()
		local categoryNode = root:GetNodes()[1]
		assert(categoryNode and categoryNode:GetData().categoryInfo, "client provider keeps its category node")
		sim.run(function()
			categoryNode:SetCollapsed(true)
		end)
		sim:advance(0.2)
		assert(list.ScrollBar:GetAlpha() == 1, "a collapsed category falls back to the client's own layout")
		sim.run(function()
			categoryNode:SetCollapsed(false)
		end)
		sim:advance(0.2)
		assert(list.ScrollBar:GetAlpha() == 0, "expanding the category resumes SkillUp's row layout")
		assert(VisibleRowsInVisualOrder(sim)[1].recipeInfo.name == "Coyote Steak", "sorted order resumes after expand")

		-- Close and reopen keeps sorted layout intact.
		sim:closeProfessions()
		sim:openProfessions(185)
		sim:advance(0.3)
		assert(VisibleRowsInVisualOrder(sim)[1].recipeInfo.name == "Coyote Steak", "sorted order survives close/reopen")
		sim:closeProfessions()
		sim:expectNoErrors(ADDON)
	end
)

scenario(
	"sortGameRows: selecting an offscreen recipe scrolls it into view without jumping on visible clicks or wheel",
	{ addons = ForeverCore.addons() },
	function(sim)
		SetupCooking(sim, 40)
		sim:login({
			savedVariables = {
				SkillUpForeverDB = {
					sortGameRows = true,
					sortMode = "cost",
					priceSource = "naowh",
					craftValue = "auction",
				},
			},
		})
		local frame = sim:openProfessions(185)
		sim:advance(0.3)
		local page = frame.CraftingPage
		local list = page.RecipeList
		local box = list.ScrollBox
		local scrollBar = assert(FindSkillUpScrollBar(list), "SkillUp draws its own scrollbar")

		-- Row 35 starts outside the viewport.
		local offscreen = assert(FindRowByName(sim, "A filler 35"))
		assert(offscreen.frame:GetEffectiveAlpha() == 0, "filler 35 starts outside the viewport")

		-- Client selects filler 35 programmatically (as a link or ScrollToElementData would).
		sim.run(function()
			local info = sim.G.C_TradeSkillUI.GetRecipeInfo(99135)
			list:SelectRecipe(info, true)
		end)
		sim:advance(0.2)
		assert(
			offscreen.frame:GetEffectiveAlpha() == 1,
			"selecting an offscreen recipe scrolls SkillUp's offset to show it"
		)
		assert(
			offscreen.frame:GetBottom() >= list:GetBottom() + 5 - 0.5 and offscreen.frame:GetTop() <= box:GetTop() + 0.5,
			"the revealed row sits inside the box area"
		)
		local pctAfterReveal = scrollBar:GetScrollPercentage()
		assert(pctAfterReveal > 0, "the scrollbar moved to reveal the offscreen row")

		-- Clicking an already-visible neighbour does not jump the scroll offset.
		local neighbour = assert(FindRowByName(sim, "A filler 34"))
		assert(neighbour.frame:GetEffectiveAlpha() == 1, "neighbour row is visible")
		sim:click(neighbour.frame, "LeftButton")
		sim:advance(0.2)
		assert(
			math.abs(scrollBar:GetScrollPercentage() - pctAfterReveal) < 0.001,
			"clicking a visible row does not jump the scroll offset"
		)

		-- Player scrolling with the wheel moves freely and does not jump back to the selected row.
		sim.widgets.dispatch(box, "OnMouseWheel", 3)
		sim:advance(0.2)
		assert(
			scrollBar:GetScrollPercentage() < pctAfterReveal,
			"player wheel scrolling moves away without jumping back"
		)
		sim:closeProfessions()
		sim:expectNoErrors(ADDON)
	end
)

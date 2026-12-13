-- luacheck: read globals scenario ADDON
local Secure = dofile("tests/sim/secure_flows.lua")
local ForeverCore = dofile("tests/forever_core.lua")

local function FindRecipeRow(sim, recipeID)
	for _, record in ipairs(sim:recipeRows()) do
		if record.recipeInfo.recipeID == recipeID then
			return record.frame, record.recipeInfo
		end
	end
end

local function FindClickTarget(sim, recipeID)
	local row, info = FindRecipeRow(sim, recipeID)
	if row then
		for _, child in ipairs({ row:GetChildren() }) do
			if child:IsObjectType("Button") and child:IsVisible() and child:IsMouseClickEnabled() then
				return child, row, info
			end
		end
	end
end

local function PreviewSelection(row)
	local native = row.SelectedOverlay
	local atlas = assert(native:GetAtlas(), "the native selection texture uses an atlas")
	for _, region in ipairs({ row:GetRegions() }) do
		if
			region ~= native
			and region:IsObjectType("Texture")
			and region:IsVisible()
			and region:GetEffectiveAlpha() > 0
			and region:GetAtlas() == atlas
		then
			local _, _, _, vertexAlpha = region:GetVertexColor()
			assert(vertexAlpha > 0, "the preview selection stays visible when the native texture is masked")
			return region
		end
	end
end

local function DisplaysText(frame, text)
	if not frame:IsVisible() then
		return false
	end
	for _, region in ipairs({ frame:GetRegions() }) do
		if region:IsObjectType("FontString") and region:IsVisible() and region:GetText() == text then
			return true
		end
	end
	for _, child in ipairs({ frame:GetChildren() }) do
		if DisplaysText(child, text) then
			return true
		end
	end
	return false
end

-- The client lists an unlearned recipe, so SkillUp reorders the list (unlearned after learned). Without sortGameRows,
-- replacing the data provider causes the client's recipe selection to write SchematicForm.currentRecipeInfo under
-- SkillUp's taint and leave ItemButtonUtil's ItemContextChanged registry slot tainted, so the bank's free first tab
-- purchase is refused in the simulator (#1083, #1107, #1201). With sortGameRows on, SkillUp leaves the client's
-- provider and nodes alone, keeping both previews and the free first bank tab purchase clean.
for _, case in ipairs({
	{
		sortGameRows = false,
		label = "known limitation: provider replacement blocks the free bank tab; previews keep selection and clicks",
	},
	{
		sortGameRows = true,
		label = "sortGameRows keeps the free bank tab purchase clean alongside client-listed unlearned previews",
	},
}) do
	scenario(case.label, {
		addons = ForeverCore.addons(),
	}, function(sim)
		Secure.prepare(sim)
		local learned, native = 2660, 91000
		local source = "Quest: A Blacksmith's Lesson"
		sim.world.professions = {
			{
				skillLineID = 164,
				name = "Blacksmithing",
				skill = 30,
				max = 75,
				categories = { { id = 1, name = "Materials" } },
				recipes = {
					{ id = learned, name = "Rough Sharpening Stone", category = 1, itemID = 2862 },
					{ id = native, name = "Quest Sharpening Stone", category = 1, learned = false },
				},
			},
		}
		sim.impl["C_TradeSkillUI.GetRecipeSourceText"] = function(recipeID)
			return recipeID == native and source or ""
		end
		sim:login({ savedVariables = { SkillUpForeverDB = { showTooltip = false, sortGameRows = case.sortGameRows } } })
		local page = sim:openProfessions(164).CraftingPage
		sim:advance(0.3)
		local form = page.SchematicForm
		assert(form:GetRecipeInfo().recipeID == learned, "the learned recipe is initially selected")

		local nativeClick, nativeRow, nativeInfo = FindClickTarget(sim, native)
		assert(nativeClick and nativeInfo.learned == false, "the client lists the recipe")
		local binding, pasted, tracked
		sim.G.IsModifiedClick = function(action)
			return binding ~= nil and (action == nil or action == binding)
		end
		local link = sim.G.C_TradeSkillUI.GetRecipeInfo(native).hyperlink
		assert(link and link ~= "", "the client supplies a recipe link")
		sim.G.C_TradeSkillUI.GetRecipeLink = function(recipeID)
			assert(recipeID == native, "only the native row requests a recipe link")
			return link
		end
		sim.G.HandleModifiedItemClick = function(recipeLink)
			assert(recipeLink == link, "the native handler receives the exact recipe link")
			if binding == "CHATLINK" then
				pasted = recipeLink
				return true
			end
			return false
		end
		sim.impl["C_TradeSkillUI.IsRecipeTracked"] = function(recipeID, isRecraft)
			assert(recipeID == native and isRecraft == false, "the client checks tracking for the native recipe")
			return tracked or false
		end
		sim.impl["C_TradeSkillUI.SetRecipeTracked"] = function(recipeID, shouldTrack, isRecraft)
			assert(recipeID == native and isRecraft == false, "the client toggles tracking for the native recipe")
			tracked = shouldTrack
		end

		local learnedRow = assert(FindRecipeRow(sim, learned), "the learned row is visible")
		local learnedSelection = learnedRow.SelectedOverlay
		assert(learnedSelection:IsShown(), "the learned row has the native selection")
		learnedSelection:SetAlpha(0.75)

		local alpha = form.OutputText:GetAlpha()
		binding = "CHATLINK"
		sim:click(nativeClick)
		assert(pasted == link and tracked == nil, "chat link uses the native path without toggling tracking")
		assert(form.OutputText:GetAlpha() == alpha, "chat link leaves the learned pane visible")
		binding = "RECIPEWATCHTOGGLE"
		sim:click(nativeClick)
		assert(tracked == true, "the native row can be tracked")
		sim:click(nativeClick)
		assert(tracked == false, "the native row can be untracked")
		assert(form.OutputText:GetAlpha() == alpha, "tracking leaves the learned pane visible")
		binding = nil
		nativeRow.Label:SetWordWrap(false)
		nativeRow.Label:SetWidth(1)
		assert(nativeRow.Label:IsTruncated())
		sim:hover(nativeClick)
		assert(sim.G.SkillUpForeverTooltip:IsOwned(nativeRow))
		assert(sim.G.SkillUpForeverTooltipTextLeft1:GetText() == "Quest Sharpening Stone")
		sim:leave()

		-- The client can include a texture's alpha in its vertex color. The simulator tracks them separately.
		local textureMethods = sim.widgets.methods.Texture
		local getVertexColor = textureMethods.GetVertexColor
		textureMethods.GetVertexColor = function(texture)
			local r, g, b, a = getVertexColor(texture)
			return r, g, b, a * texture:GetAlpha()
		end

		sim:click(nativeClick)
		assert(form.OutputText:GetAlpha() == 0, "a plain click still opens the preview")
		assert(DisplaysText(page, source), "the preview shows the recipe's source from the client")
		assert(form:GetRecipeInfo().recipeID == learned, "the learned recipe remains selected")
		assert(
			learnedSelection:IsShown() and learnedSelection:GetAlpha() == 0,
			"the learned selection artwork is masked without changing the native selection"
		)
		assert(not nativeRow.SelectedOverlay:IsShown(), "the preview does not toggle Blizzard's row selection")
		local selection = assert(PreviewSelection(nativeRow), "the preview draws its own native-style selection")
		local left, bottom, width, height = nativeRow.SelectedOverlay:GetRect()
		local x, y, w, h = selection:GetRect()
		assert(left and bottom and width and height, "the native selection has a rectangle")
		assert(
			x == left and y == bottom and w == width and h == height,
			"the preview matches the native selection bounds"
		)
		sim:click(learnedRow)
		assert(learnedSelection:IsShown() and learnedSelection:GetAlpha() == 0.75, "the native highlight is restored")
		assert(form.OutputText:GetAlpha() == alpha, "clicking the learned row restores its details")
		sim:closeProfessions()
		sim:expectNoErrors(ADDON)

		if case.sortGameRows then
			Secure.bank(sim)
			sim:expectNoErrors(ADDON)
		else
			assert(not pcall(Secure.bank, sim), "known limitation: the free bank tab purchase is refused after a sort")
			local refused = table.remove(sim.errors).message
			assert(refused:find("C_Bank.PurchaseBankTab", 1, true), "the refusal is the bank tab purchase: " .. refused)
			sim:expectNoErrors(ADDON)
		end
	end)
end

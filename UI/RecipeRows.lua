---@type string, SkillUpNamespace
local _, ns = ...

if ns.broken then
	return
end

-- Sorts and filters the crafting page's recipe list by moving the client's own row frames with
-- ClearAllPoints/SetPoint, leaving the client's ScrollBox data provider, tree nodes and selection untouched.
-- Opt-in behind ns.db.sortGameRows (read once on attach): meant to keep SchematicForm.currentRecipeInfo and
-- BankPanel.bankType untainted when the bank opens beside Professions (#1201, #1203).

local BOX_LEFT, BOX_TOP, BOX_RIGHT, BOX_BOTTOM = 8, -35, -20, 5
local RIGHT_PADDING = 5
local ROW_HEIGHT = 20
local CATEGORY_HEIGHT = 25
local ROW_SPACING = 1
local ROW_STEP = ROW_HEIGHT + ROW_SPACING
local TOP_PADDING_HEIGHT = 1
local BOTTOM_PADDING_HEIGHT = 10
local INDENT_STEP = 10
local WHEEL_STEP = ROW_STEP * 3
local OFFSCREEN_Y = 10000
-- ScrollBoxViewUtil.CheckDataIndicesReturn errors when dataIndexEnd - dataIndexBegin >= 1000.
local MAX_REALIZED_ELEMENTS = 999
-- Matches ProfessionsRecipeListRecipeTemplate: SkillUps is 26 wide at LEFT -9, plus a 4px gap to Label.
local UNLEARNED_LABEL_LEFT = 21

---@class SkillUpUnlearnedRow : Button
---@field Label FontString
---@field Source FontString
---@field Hover Texture
---@field Selection Texture
---@field data? SkillUpRecipeNodeData
---@field fittedData? SkillUpRecipeNodeData
---@field fittedWidth? number
---@field lastTop? number
---@field lastTopClip? number
---@field lastBottomClip? number

---@class SkillUpRecipeRowItem
---@field kind 'native'|'divider'|'unlearned'|'spacer'
---@field node? SkillUpTreeNode
---@field data? SkillUpRecipeNodeData
---@field y number
---@field height number
---@field indent number

---@param list SkillUpRecipeRowItem[]
---@param item SkillUpRecipeRowItem
local function PushItem(list, item)
	list[#list + 1] = item
end

---@param frame Frame
---@return table[]
local function SnapshotPoints(frame)
	local saved = {}
	for index = 1, frame:GetNumPoints() do
		saved[index] = { frame:GetPoint(index) }
	end
	return saved
end

---@param frame Frame
---@param points table[]
local function RestorePoints(frame, points)
	frame:ClearAllPoints()
	for _, point in ipairs(points) do
		frame:SetPoint(unpack(point))
	end
end

---@param y number
---@param height number
---@param offset number
---@param vh number
---@return boolean
local function IsNativeRowVisible(y, height, offset, vh)
	local relTop = y - offset
	local relBottom = relTop + height
	-- Native rows are clipped at TOP by ScrollBox (BOX_TOP), but ScrollBox extends past BOX_BOTTOM.
	-- Park rows whose bottom would cross BOX_BOTTOM so nothing draws over the 5px bottom border.
	return not (relBottom <= 0 or relTop >= vh or (relBottom > vh and relTop > 0))
end

---@param row SkillUpRecipeRow
---@param anchor Frame
---@param indent number
---@param y number
local function AnchorNativeRow(row, anchor, indent, y)
	local point, parent, relPoint, oldX, oldY = row:GetPoint(1)
	if point == "TOPLEFT" and parent == anchor and relPoint == "TOPLEFT" and oldX == indent and oldY == y then
		return
	end
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", anchor, "TOPLEFT", indent, y)
	row:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", -RIGHT_PADDING, y)
end

---@param plan SkillUpRecipeListPlan
---@param list SkillUpRecipeNodeData[]
---@return boolean
local function HasCollapsedEntry(plan, list)
	for _, data in ipairs(list) do
		if plan.collapsedData[data] then
			return true
		end
	end
	return false
end

---@param source SkillUpTreeProvider
---@param plan SkillUpRecipeListPlan
---@return SkillUpRecipeRowItem[]?, table<SkillUpTreeNode, SkillUpRecipeRowItem>?, SkillUpRecipeRowItem[]?, number
local function BuildItems(source, plan)
	if plan.mode == "native" then
		return nil, nil, nil, 0
	end
	if plan.mode == "flat" then
		if HasCollapsedEntry(plan, plan.learned) or HasCollapsedEntry(plan, plan.unlearned) then
			return nil, nil, nil, 0
		end
	elseif HasCollapsedEntry(plan, plan.unlearned) then
		return nil, nil, nil, 0
	end

	---@type SkillUpRecipeRowItem[]
	local items = {}
	---@type table<SkillUpTreeNode, SkillUpRecipeRowItem>
	local byNode = {}
	---@type SkillUpRecipeRowItem[]
	local addonItems = {}

	local function AppendUnlearned(hasLearned)
		if #plan.unlearned == 0 then
			return
		end
		local divider = {
			kind = "divider",
			y = 0,
			height = hasLearned and 70 or 30,
			indent = 0,
		}
		PushItem(items, divider)
		PushItem(addonItems, divider)
		for _, data in ipairs(plan.unlearned) do
			local info = data.recipeInfo
			if info and info.skillUpUnlearned then
				local item = { kind = "unlearned", data = data, y = 0, height = ROW_HEIGHT, indent = 0 }
				PushItem(items, item)
				PushItem(addonItems, item)
			else
				local node = plan.nodeByData[data]
				if node then
					local item = { kind = "native", node = node, y = 0, height = ROW_HEIGHT, indent = 0 }
					PushItem(items, item)
					byNode[node] = item
				end
			end
		end
	end

	if plan.mode == "flat" then
		for _, data in ipairs(plan.learned) do
			local node = plan.nodeByData[data]
			if node then
				local item = { kind = "native", node = node, y = 0, height = ROW_HEIGHT, indent = 0 }
				PushItem(items, item)
				byNode[node] = item
			end
		end
		AppendUnlearned(#plan.learned > 0)
	else
		local learnedCount = 0
		---@param parentNode SkillUpTreeNode
		---@param depth integer
		local function Walk(parentNode, depth)
			local children, lastLearned = parentNode:GetNodes(), 0
			for index, child in ipairs(children) do
				local info = child:GetData().recipeInfo
				if (info and info.learned) or (not info and ns.HasLearnedRecipe(child)) then
					lastLearned = index
				end
			end
			for index, child in ipairs(children) do
				local data = child:GetData()
				if data.recipeInfo and data.recipeInfo.learned then
					learnedCount = learnedCount + 1
					local item =
						{ kind = "native", node = child, y = 0, height = ROW_HEIGHT, indent = depth * INDENT_STEP }
					PushItem(items, item)
					byNode[child] = item
				elseif data.categoryInfo then
					if ns.HasLearnedRecipe(child) then
						local item = {
							kind = "native",
							node = child,
							y = 0,
							height = CATEGORY_HEIGHT,
							indent = depth * INDENT_STEP,
						}
						PushItem(items, item)
						byNode[child] = item
						if not (child.IsCollapsed and child:IsCollapsed()) then
							Walk(child, depth + 1)
						end
					end
				elseif data.isDivider and index < lastLearned then
					PushItem(items, { kind = "spacer", y = 0, height = data.dividerHeight or 30, indent = 0 })
				elseif data.topPadding then
					PushItem(items, { kind = "spacer", y = 0, height = TOP_PADDING_HEIGHT, indent = 0 })
				elseif data.bottomPadding then
					PushItem(items, { kind = "spacer", y = 0, height = BOTTOM_PADDING_HEIGHT, indent = 0 })
				end
			end
		end
		Walk(source:GetRootNode(), 0)
		AppendUnlearned(learnedCount > 0)
	end

	local y = 0
	for _, item in ipairs(items) do
		item.y = y
		y = y + item.height + ROW_SPACING
	end
	local totalHeight = #items > 0 and (y - ROW_SPACING) or 0
	return items, byNode, addonItems, totalHeight
end

---@param button SkillUpUnlearnedRow
local function UpdateUnlearnedSelection(button)
	local info = button.data and button.data.recipeInfo
	local selectedID = ns.PreviewRecipeID()
	local active = info ~= nil and selectedID ~= nil and info.recipeID == selectedID
	button.Selection:SetShown(active)
	button.Hover:SetShown(not active)
end

---@param button SkillUpUnlearnedRow
---@param width number
local function FitUnlearnedRow(button, width)
	local data = button.data
	if button.fittedData == data and button.fittedWidth == width then
		return
	end
	local info = data and data.recipeInfo
	local entry = info and info.skillUpUnlearned
	if not (info and entry) then
		return
	end
	button.fittedData = data
	button.fittedWidth = width
	local available = math.max(1, width - UNLEARNED_LABEL_LEFT - 4)
	button.Label:SetText(info.name)
	local nameWidth = math.max(1, math.min(button.Label:GetUnboundedStringWidth(), available))
	button.Label:SetWidth(nameWidth)
	local remaining = available - nameWidth - 4
	local source = ns.LearnSourceText(entry)
	if source and remaining > 0 then
		button.Source:SetText(source)
		if button.Source:GetUnboundedStringWidth() <= remaining then
			button.Source:Show()
			return
		end
	end
	button.Source:Hide()
end

---@param items SkillUpRecipeRowItem[]
---@param recipeID integer
---@param isFav boolean
---@return SkillUpRecipeRowItem?
local function FindItemForRecipe(items, recipeID, isFav)
	local fallback
	for _, item in ipairs(items) do
		if item.kind == "native" and item.node then
			local info = item.node:GetData().recipeInfo
			if info and info.recipeID == recipeID then
				if (info.favoritesInstance == true) == isFav then
					return item
				end
				fallback = fallback or item
			end
		end
	end
	return fallback
end

---@param page SkillUpCraftingPage
---@param recipeList SkillUpRecipeList
---@return SkillUpRecipeRowsController
function ns.AttachRecipeRows(page, recipeList)
	local box = recipeList.ScrollBox
	local nativeScrollBar = recipeList.ScrollBar
	local origClip = recipeList:DoesClipChildren()
	local origBoxPoints = SnapshotPoints(box)
	local origBoxInsets = { box:GetHitRectInsets() }
	local callbackOwner = {}

	-- Addon-owned frame used only as a one-shot next-frame flush; its OnUpdate stays nil while idle.
	local driver = CreateFrame("Frame", nil, recipeList)

	-- Clipped viewport for SkillUp's own unlearned rows and divider. Kept hidden while inactive so the
	-- native ScrollBox keeps mouse-wheel input when SkillUp's layout is not active.
	local viewport = CreateFrame("Frame", nil, recipeList)
	viewport:SetPoint("TOPLEFT", recipeList, "TOPLEFT", BOX_LEFT, BOX_TOP)
	viewport:SetPoint("BOTTOMRIGHT", recipeList, "BOTTOMRIGHT", BOX_RIGHT - RIGHT_PADDING, BOX_BOTTOM)
	viewport:SetClipsChildren(true)
	viewport:SetFrameLevel(box:GetFrameLevel() + 2)
	viewport:EnableMouse(false)
	viewport:EnableMouseWheel(true)
	viewport:Hide()

	local scrollBar = CreateFrame("EventFrame", nil, recipeList, "MinimalScrollBar") --[[@as SkillUpScrollBar]]
	scrollBar:SetPoint("TOPLEFT", recipeList, "TOPRIGHT", BOX_RIGHT, BOX_TOP)
	scrollBar:SetPoint("BOTTOMLEFT", recipeList, "BOTTOMRIGHT", BOX_RIGHT, BOX_BOTTOM)
	scrollBar:SetFrameLevel(box:GetFrameLevel() + 5)
	scrollBar:SetHideIfUnscrollable(true)
	scrollBar:Hide()

	local divider = CreateFrame("Frame", nil, viewport, "ProfessionsRecipeListDividerTemplate")
	divider:Hide()

	---@type SkillUpUnlearnedRow[]
	local unlearnedPool = {}
	---@type table<SkillUpRecipeRowItem, SkillUpUnlearnedRow>
	local unlearnedByItem = {}
	---@type table<SkillUpRecipeRow, table[]>
	local nativePoints = setmetatable({}, { __mode = "k" })
	---@type table<SkillUpRecipeRow, true>
	local touchedRows = setmetatable({}, { __mode = "k" })
	---@type table<SkillUpRecipeRow, true>
	local parkedRows = setmetatable({}, { __mode = "k" })
	---@type table<SkillUpRecipeRow, { [1]: number, [2]: number }>
	local rowInsets = setmetatable({}, { __mode = "k" })
	---@type table<SkillUpRecipeRow, true>
	local staleDecorateRows = setmetatable({}, { __mode = "k" })
	---@type table<Frame, { click: boolean, motion: boolean }>
	local savedMouse = setmetatable({}, { __mode = "k" })

	local active = false
	local flushPending = false
	local planDirty = true
	local blizzardLaidOut = true
	local redecoratePending = false
	local syncingScrollBar = false
	---@type number?
	local stretchedExtent
	---@type number?
	local lastBoxOverflow
	local scrollOffset = 0
	local maxScroll = 0
	local totalHeight = 0
	local lastWidth = recipeList:GetWidth() or 0
	local lastHeight = recipeList:GetHeight() or 0
	local cachedVh = math.max(1, lastHeight + BOX_TOP - BOX_BOTTOM)
	local cachedVpWidth = math.max(1, lastWidth - BOX_LEFT + BOX_RIGHT - RIGHT_PADDING)
	local lastResetKey
	---@type integer?
	local lastSelectedProfession
	---@type integer?
	local lastSelectedRecipeID
	---@type integer?
	local pendingRevealID
	local pendingRevealFav = false
	---@type SkillUpRecipeRowItem[]?
	local items
	---@type table<SkillUpTreeNode, SkillUpRecipeRowItem>?
	local itemByNode
	---@type SkillUpRecipeRowItem[]?
	local addonItems

	---@param frame Frame?
	local function DisableFrameMouse(frame)
		if not frame then
			return
		end
		local state = savedMouse[frame]
		if not state then
			state = {
				click = frame:IsMouseClickEnabled(),
				motion = frame:IsMouseMotionEnabled(),
			}
			savedMouse[frame] = state
		end
		if state.click then
			frame:SetMouseClickEnabled(false)
		end
		if state.motion then
			frame:SetMouseMotionEnabled(false)
		end
	end

	---@param frame Frame?
	local function RestoreFrameMouse(frame)
		if not frame then
			return
		end
		local state = savedMouse[frame]
		if not state then
			return
		end
		savedMouse[frame] = nil
		frame:SetMouseClickEnabled(state.click)
		frame:SetMouseMotionEnabled(state.motion)
	end

	---@param bar SkillUpScrollBar
	---@param enabled boolean
	local function SetNativeScrollBarEnabled(bar, enabled)
		bar:SetAlpha(enabled and 1 or 0)
		local toggle = enabled and RestoreFrameMouse or DisableFrameMouse
		toggle(bar)
		toggle(bar.Back)
		toggle(bar.Forward)
		if bar.Track then
			toggle(bar.Track)
			toggle(bar.Track.Thumb)
		end
	end

	---@param row SkillUpRecipeRow
	local function DisableRowMouse(row)
		DisableFrameMouse(row)
		DisableFrameMouse(row.SkillUps)
		DisableFrameMouse(row.LockedIcon)
		DisableFrameMouse(row.CollapseButton)
	end

	---@param row SkillUpRecipeRow
	local function RestoreRowMouse(row)
		RestoreFrameMouse(row)
		RestoreFrameMouse(row.SkillUps)
		RestoreFrameMouse(row.LockedIcon)
		RestoreFrameMouse(row.CollapseButton)
	end

	---@param row SkillUpRecipeRow
	---@param top number
	---@param bottom number
	local function SetRowHitInsets(row, top, bottom)
		local current = rowInsets[row]
		if current and current[1] == top and current[2] == bottom then
			return false
		end
		if top == 0 and bottom == 0 then
			rowInsets[row] = nil
		else
			rowInsets[row] = { top, bottom }
		end
		row:SetHitRectInsets(0, 0, top, bottom)
		return true
	end

	---@param button SkillUpUnlearnedRow
	local function OnUnlearnedEnter(button)
		local data = button.data
		if not (data and data.recipeInfo) then
			return
		end
		if ns.db.showTooltip then
			ns.ShowRecipeTooltip(ns, button --[[@as SkillUpRecipeRow]], data)
		elseif button.Label:IsTruncated() then
			local tooltip = ns.OwnTooltip(button, "ANCHOR_RIGHT")
			GameTooltip_AddHighlightLine(tooltip, data.recipeInfo.name)
			tooltip:Show()
		end
	end

	---@param button SkillUpUnlearnedRow
	local function OnUnlearnedClick(button)
		local info = button.data and button.data.recipeInfo
		if not info or ns.GamepadUI() or ForeverCore.ProfessionTabs.Selected() then
			return
		end
		if IsModifiedClick() then
			ns.HandleRecipeShortcut(info)
			return
		end
		ns.HideOwnedTooltip(button)
		ns.ShowUnlearnedRecipePreview(page, info.recipeID, info.name)
	end

	---@return SkillUpUnlearnedRow
	local function CreateUnlearnedButton()
		local button = CreateFrame("Button", nil, viewport) --[[@as SkillUpUnlearnedRow]]
		button:SetHeight(ROW_HEIGHT)
		button:EnableMouse(true)
		button:RegisterForClicks("LeftButtonUp")
		button.Hover = button:CreateTexture(nil, "HIGHLIGHT")
		button.Hover:SetAllPoints()
		button.Hover:SetColorTexture(1, 1, 1, 0.1)
		button.Selection = button:CreateTexture(nil, "OVERLAY", nil, 2)
		button.Selection:SetAtlas("Professions_Recipe_Active", true)
		button.Selection:SetPoint("CENTER", button, "CENTER", 0, -1)
		button.Selection:Hide()
		button.Label = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight_NoShadow")
		button.Label:SetJustifyH("LEFT")
		button.Label:SetWordWrap(false)
		button.Label:SetPoint("LEFT", button, "LEFT", UNLEARNED_LABEL_LEFT, 0)
		button.Label:SetTextColor(GRAY_FONT_COLOR:GetRGB())
		button.Source = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight_NoShadow")
		button.Source:SetJustifyH("RIGHT")
		button.Source:SetPoint("RIGHT", button, "RIGHT", -4, 0)
		button.Source:SetTextColor(GRAY_FONT_COLOR:GetRGB())
		button:SetScript("OnEnter", OnUnlearnedEnter)
		button:SetScript("OnLeave", ns.HideOwnedTooltip)
		button:SetScript("OnHide", ns.HideOwnedTooltip)
		button:SetScript("OnClick", OnUnlearnedClick)
		unlearnedPool[#unlearnedPool + 1] = button
		return button
	end

	local function HideAddonRows()
		divider:Hide()
		unlearnedByItem = {}
		for _, button in ipairs(unlearnedPool) do
			button.data = nil
			button.lastTop = nil
			button.lastTopClip = nil
			button.lastBottomClip = nil
			button:Hide()
		end
	end

	---@param row SkillUpRecipeRow
	---@param movedByBlizzard? boolean
	local function ParkNativeRow(row, movedByBlizzard)
		if parkedRows[row] then
			if movedByBlizzard then
				AnchorNativeRow(row, box, 0, OFFSCREEN_Y)
			end
			return
		end
		parkedRows[row] = true
		AnchorNativeRow(row, box, 0, OFFSCREEN_Y)
		row:SetAlpha(0)
		SetRowHitInsets(row, 0, 0)
		DisableRowMouse(row)
		ns.SetRecipeRowInView(row, false)
		ns.HideOwnedTooltip(row)
	end

	local function ReadViewportMetrics()
		local h = recipeList:GetHeight()
		if h and h > 0 then
			lastHeight = h
		end
		local w = recipeList:GetWidth()
		if w and w > 0 then
			lastWidth = w
		end
		cachedVh = math.max(1, lastHeight + BOX_TOP - BOX_BOTTOM)
		local vw = viewport:GetWidth()
		if vw and vw > 0 then
			cachedVpWidth = vw
		else
			cachedVpWidth = math.max(1, lastWidth - BOX_LEFT + BOX_RIGHT - RIGHT_PADDING)
		end
		return cachedVh, cachedVpWidth
	end

	---@param vh number
	local function SyncScrollBar(vh)
		maxScroll = math.max(0, totalHeight - vh)
		scrollOffset = math.max(0, math.min(scrollOffset, maxScroll))
		local visiblePct = totalHeight > 0 and math.min(1, vh / totalHeight) or 1
		local panPct = maxScroll > 0 and math.min(1, WHEEL_STEP / maxScroll) or 0
		syncingScrollBar = true
		scrollBar:SetPanExtentPercentage(panPct)
		scrollBar:SetVisibleExtentPercentage(visiblePct)
		scrollBar:SetScrollAllowed(maxScroll > 0)
		scrollBar:SetScrollPercentage(maxScroll > 0 and (scrollOffset / maxScroll) or 0, true)
		syncingScrollBar = false
	end

	---@param vh number
	---@param vpWidth number
	---@param checkBlizzardLayout boolean
	local function LayoutRows(vh, vpWidth, checkBlizzardLayout)
		if not (active and itemByNode) then
			return
		end
		local scrollTarget = checkBlizzardLayout and box:GetScrollTarget() or nil
		box:ForEachFrame(function(row, node)
			local movedByBlizzard = false
			if checkBlizzardLayout then
				local _, rel = row:GetPoint(1)
				if rel == scrollTarget then
					nativePoints[row] = SnapshotPoints(row)
					movedByBlizzard = true
				end
			end
			local item = itemByNode[node]
			if not item then
				touchedRows[row] = true
				ParkNativeRow(row, movedByBlizzard)
				return
			end
			if not IsNativeRowVisible(item.y, item.height, scrollOffset, vh) then
				touchedRows[row] = true
				ParkNativeRow(row, movedByBlizzard)
				return
			end
			local relTop = item.y - scrollOffset
			local relBottom = relTop + item.height
			touchedRows[row] = true
			local wasParked = parkedRows[row] == true
			parkedRows[row] = nil
			AnchorNativeRow(row, box, item.indent, -relTop)
			if wasParked then
				row:SetAlpha(1)
				RestoreRowMouse(row)
			end
			local topClip = math.max(0, -relTop)
			local bottomClip = math.max(0, relBottom - vh)
			local insetsChanged = SetRowHitInsets(row, topClip, bottomClip)
			if wasParked or insetsChanged or checkBlizzardLayout then
				ns.SetRecipeRowInView(row, true, topClip, bottomClip)
			end
			if staleDecorateRows[row] then
				staleDecorateRows[row] = nil
				ns.DecorateRecipeRow(row, node)
			end
		end)

		local dividerShown = false
		---@type SkillUpRecipeRowItem[]
		local visibleUnlearned = {}
		local keepButtons = {}
		for _, item in ipairs(addonItems or {}) do
			local relTop = item.y - scrollOffset
			local relBottom = relTop + item.height
			if relBottom > 0 and relTop < vh then
				if item.kind == "divider" then
					dividerShown = true
					divider:ClearAllPoints()
					divider:SetPoint("TOPLEFT", viewport, "TOPLEFT", 0, -relTop)
					divider:SetPoint("TOPRIGHT", viewport, "TOPRIGHT", 0, -relTop)
					divider:SetHeight(item.height)
					divider:Show()
				elseif item.kind == "unlearned" then
					visibleUnlearned[#visibleUnlearned + 1] = item
					local existing = unlearnedByItem[item]
					if existing then
						keepButtons[existing] = true
					end
				end
			end
		end
		if not dividerShown then
			divider:Hide()
		end

		local freeButtons = {}
		for _, button in ipairs(unlearnedPool) do
			if not keepButtons[button] then
				freeButtons[#freeButtons + 1] = button
			end
		end
		local nextByItem = {}
		local freeIndex = 0
		for _, item in ipairs(visibleUnlearned) do
			local button = unlearnedByItem[item]
			if not button then
				freeIndex = freeIndex + 1
				button = freeButtons[freeIndex] or CreateUnlearnedButton()
			end
			nextByItem[item] = button
			local relTop = item.y - scrollOffset
			local relBottom = relTop + item.height
			local topClip = math.max(0, -relTop)
			local bottomClip = math.max(0, relBottom - vh)
			button.data = item.data
			if button.lastTop ~= relTop then
				button.lastTop = relTop
				button:ClearAllPoints()
				button:SetPoint("TOPLEFT", viewport, "TOPLEFT", 0, -relTop)
				button:SetPoint("TOPRIGHT", viewport, "TOPRIGHT", 0, -relTop)
			end
			if button.lastTopClip ~= topClip or button.lastBottomClip ~= bottomClip then
				button.lastTopClip, button.lastBottomClip = topClip, bottomClip
				button:SetHitRectInsets(0, 0, topClip, bottomClip)
			end
			FitUnlearnedRow(button, vpWidth)
			UpdateUnlearnedSelection(button)
			button:Show()
		end
		for index = freeIndex + 1, #freeButtons do
			local button = freeButtons[index]
			button.data = nil
			button.lastTop = nil
			button.lastTopClip = nil
			button.lastBottomClip = nil
			button:Hide()
		end
		unlearnedByItem = nextByItem

		if recipeList.NoResultsText then
			recipeList.NoResultsText:SetAlpha((items and #items > 0) and 0 or 1)
		end
	end

	local function FlushRedecorate()
		if not redecoratePending then
			return
		end
		redecoratePending = false
		for _, button in ipairs(unlearnedPool) do
			button.fittedData = nil
			if button:IsShown() then
				FitUnlearnedRow(button, cachedVpWidth)
			end
		end
		box:ForEachFrame(function(row, node)
			if parkedRows[row] then
				staleDecorateRows[row] = true
			elseif node and node.GetData then
				staleDecorateRows[row] = nil
				ns.DecorateRecipeRow(row, node)
			end
		end)
	end

	---@param vh number
	local function ApplyPendingReveal(vh)
		if not (pendingRevealID and items) then
			return false
		end
		local recipeID, isFav = pendingRevealID, pendingRevealFav
		pendingRevealID = nil
		local item = FindItemForRecipe(items, recipeID, isFav)
		if not item then
			return false
		end
		if IsNativeRowVisible(item.y, item.height, scrollOffset, vh) then
			return false
		end
		local maxS = math.max(0, totalHeight - vh)
		local target = math.max(0, math.min(item.y - (vh - item.height) / 2, maxS))
		if math.abs(target - scrollOffset) < 0.01 then
			return false
		end
		scrollOffset = target
		return true
	end

	---@param row SkillUpRecipeRow
	---@param restoreAnchor boolean
	local function ResetTouchedRow(row, restoreAnchor)
		if touchedRows[row] then
			row:SetAlpha(1)
			SetRowHitInsets(row, 0, 0)
			RestoreRowMouse(row)
			ns.SetRecipeRowInView(row, true, 0, 0)
			if restoreAnchor then
				-- Restore saved anchors only while the row is still anchored to box by us; leave newer client layouts alone.
				local _, rel = row:GetPoint(1)
				local saved = nativePoints[row]
				if saved and rel == box then
					RestorePoints(row, saved)
				end
			end
			touchedRows[row] = nil
		end
		nativePoints[row] = nil
		parkedRows[row] = nil
		staleDecorateRows[row] = nil
	end

	---@return boolean reanchored
	local function Deactivate()
		pendingRevealID = nil
		if not active then
			return false
		end
		active = false
		stretchedExtent = nil
		lastBoxOverflow = nil
		items, itemByNode, addonItems = nil, nil, nil
		totalHeight, maxScroll, scrollOffset = 0, 0, 0
		blizzardLaidOut = true
		if next(staleDecorateRows) ~= nil then
			redecoratePending = true
		end
		recipeList:SetClipsChildren(origClip)
		viewport:Hide()
		SetNativeScrollBarEnabled(nativeScrollBar, true)
		if recipeList.NoResultsText then
			recipeList.NoResultsText:SetAlpha(1)
		end
		scrollBar:Hide()
		HideAddonRows()
		for row in pairs(touchedRows) do
			ResetTouchedRow(row, true)
		end
		-- Re-anchor ScrollBox last with no geometry measurements after it in this frame.
		RestorePoints(box, origBoxPoints)
		box:SetHitRectInsets(unpack(origBoxInsets))
		return true
	end

	---@return string
	local function ResetKey()
		local base = C_TradeSkillUI.GetBaseProfessionInfo()
		local line = base and base.professionID or 0
		local search = C_TradeSkillUI.GetRecipeItemNameFilter() or ""
		return ("%s|%s|%s|%s"):format(tostring(line), search, tostring(ns.db.sortMode), tostring(ns.db.buffsOnly))
	end

	local ScheduleFlush

	local function FinishInactive()
		if Deactivate() then
			if redecoratePending then
				-- ScrollBox was just re-anchored; defer measurement-bearing redecoration to the next frame.
				ScheduleFlush()
			end
			return
		end
		FlushRedecorate()
	end

	local function Refresh()
		if not recipeList:IsVisible() then
			return
		end
		local source = box:GetDataProvider()
		if not (source and source.GetRootNode) then
			FinishInactive()
			return
		end
		if not ns.MayReorderRecipeList() then
			FinishInactive()
			return
		end
		if box:GetDataProviderSize() > MAX_REALIZED_ELEMENTS then
			FinishInactive()
			return
		end

		local key = ResetKey()
		if key ~= lastResetKey then
			lastResetKey = key
			scrollOffset = 0
			planDirty = true
		end

		if planDirty or not items then
			planDirty = false
			local ok, plan = pcall(ns.PlanRecipeList, source, ns.SkillContext())
			if not ok then
				ns.ReportRecipeListFailure(plan)
				FinishInactive()
				return
			end
			---@cast plan SkillUpRecipeListPlan
			items, itemByNode, addonItems, totalHeight = BuildItems(source, plan)
		end

		if not (items and itemByNode) then
			FinishInactive()
			return
		end

		-- Read every layout metric before any re-anchor of ScrollBox: per Blizzard ScrollBox.lua:155-159,
		-- calling measurement APIs while ScrollBox is dirty can synchronously dispatch ScrollBox:OnSizeChanged
		-- under addon taint.
		local vh, vpWidth = ReadViewportMetrics()
		local neededExtent = math.max(vh, (box:GetDerivedExtent() or 0) + 2)
		local overflow = math.max(0, neededExtent - vh)

		if not active then
			active = true
			recipeList:SetClipsChildren(true)
			viewport:Show()
			SetNativeScrollBarEnabled(nativeScrollBar, false)
		end

		if stretchedExtent ~= neededExtent then
			stretchedExtent = neededExtent
			lastBoxOverflow = overflow
			box:ClearAllPoints()
			box:SetPoint("TOPLEFT", recipeList, "TOPLEFT", BOX_LEFT, BOX_TOP)
			box:SetPoint("BOTTOMRIGHT", recipeList, "TOPRIGHT", BOX_RIGHT, BOX_TOP - neededExtent)
			box:SetHitRectInsets(0, 0, 0, overflow)
			-- Defer layout, scrollbar sync and redecoration to the next frame after the client settles ScrollBox.
			blizzardLaidOut = true
			ScheduleFlush()
			return
		end

		if lastBoxOverflow ~= overflow then
			lastBoxOverflow = overflow
			box:SetHitRectInsets(0, 0, 0, overflow)
		end

		ApplyPendingReveal(vh)
		SyncScrollBar(vh)
		local checkBlizzard = blizzardLaidOut
		blizzardLaidOut = false
		LayoutRows(vh, vpWidth, checkBlizzard)
		FlushRedecorate()
	end

	ScheduleFlush = function()
		if flushPending or not recipeList:IsVisible() then
			return
		end
		flushPending = true
		driver:SetScript("OnUpdate", function()
			driver:SetScript("OnUpdate", nil)
			flushPending = false
			Refresh()
		end)
	end

	---@param offset number
	---@param fromScrollBar? boolean
	local function SetScrollOffset(offset, fromScrollBar)
		local clamped = math.max(0, math.min(offset, maxScroll))
		if math.abs(clamped - scrollOffset) < 0.01 then
			return
		end
		scrollOffset = clamped
		if not fromScrollBar then
			SyncScrollBar(cachedVh)
		end
		LayoutRows(cachedVh, cachedVpWidth, blizzardLaidOut)
	end

	---@param _ Frame
	---@param delta number
	local function OnWheel(_, delta)
		if not active or maxScroll <= 0 then
			return
		end
		SetScrollOffset(scrollOffset - delta * WHEEL_STEP, false)
	end

	box:HookScript("OnMouseWheel", OnWheel)
	viewport:SetScript("OnMouseWheel", OnWheel)
	scrollBar:RegisterCallback("OnScroll", function(_, percentage)
		if syncingScrollBar or not active then
			return
		end
		SetScrollOffset(percentage * maxScroll, true)
	end, callbackOwner)

	-- Reveal a recipe the client selects when it sits outside the viewport (e.g. opened from a link or route),
	-- without jumping on clicks to visible rows or during player scrolling. Read-only.
	EventRegistry:RegisterCallback("ProfessionsRecipeListMixin.Event.OnRecipeSelected", function(_, recipeInfo, list)
		if (list and list ~= recipeList) or not (recipeInfo and recipeInfo.recipeID) then
			return
		end
		local base = C_TradeSkillUI.GetBaseProfessionInfo()
		local professionID = base and base.professionID or 0
		if professionID ~= lastSelectedProfession then
			lastSelectedProfession = professionID
			lastSelectedRecipeID = nil
		end
		local openRecipeID = ProfessionsFrame.professionInfo and ProfessionsFrame.professionInfo.openRecipeID
		local shouldReveal = (openRecipeID == recipeInfo.recipeID)
			or (lastSelectedRecipeID ~= nil and lastSelectedRecipeID ~= recipeInfo.recipeID)
		lastSelectedRecipeID = recipeInfo.recipeID
		if not shouldReveal then
			return
		end
		pendingRevealID = recipeInfo.recipeID
		pendingRevealFav = recipeInfo.favoritesInstance == true
		if active and not planDirty and not flushPending and items then
			if ApplyPendingReveal(cachedVh) then
				SyncScrollBar(cachedVh)
				LayoutRows(cachedVh, cachedVpWidth, blizzardLaidOut)
			end
		else
			ScheduleFlush()
		end
	end, callbackOwner)

	-- ScrollBox fires OnUpdate/OnLayout whenever Blizzard runs Update/FullUpdate (new rows, collapse toggle, resize).
	box:RegisterCallback("OnUpdate", function()
		blizzardLaidOut = true
		ScheduleFlush()
	end, callbackOwner)
	box:RegisterCallback("OnLayout", function()
		planDirty = true
		blizzardLaidOut = true
		ScheduleFlush()
	end, callbackOwner)
	ScrollUtil.AddReleasedFrameCallback(box, function(_, row)
		ResetTouchedRow(row, false)
		if active then
			blizzardLaidOut = true
			ScheduleFlush()
		end
	end, callbackOwner)

	recipeList:HookScript("OnSizeChanged", function(_, width, height)
		if width == lastWidth and height == lastHeight then
			return
		end
		local widthChanged = width ~= lastWidth
		lastWidth, lastHeight = width, height
		if widthChanged then
			redecoratePending = true
		end
		ScheduleFlush()
	end)
	recipeList:HookScript("OnShow", function()
		planDirty = true
		blizzardLaidOut = true
		ScheduleFlush()
	end)
	recipeList:HookScript("OnHide", function()
		if flushPending then
			driver:SetScript("OnUpdate", nil)
			flushPending = false
		end
	end)

	ns.WhenStale("previewSelection", function()
		if not active then
			return
		end
		for _, button in ipairs(unlearnedPool) do
			if button:IsShown() then
				UpdateUnlearnedSelection(button)
			end
		end
	end)

	return {
		OnProviderChanged = function()
			planDirty = true
			blizzardLaidOut = true
			ScheduleFlush()
		end,
		OnFrameChanged = function()
			blizzardLaidOut = true
			ScheduleFlush()
		end,
		Invalidate = function(redecorate)
			planDirty = true
			if redecorate then
				redecoratePending = true
			end
			ScheduleFlush()
		end,
	}
end

-- Run from the repository root: luajit tests/recipe_rows_spec.lua
-- Focused unit spec for UI/RecipeRows.lua, UI/RecipePreview.lua row-view state, and sortGameRows mode lock.
local function noop() end

local Region = {}
Region.__index = Region

function Region:Show()
	self.shown = true
end
function Region:Hide()
	self.shown = false
end
function Region:SetShown(v)
	self.shown = not not v
end
function Region:IsShown()
	return self.shown
end
function Region:IsVisible()
	return self.shown
end
function Region:SetAlpha(a)
	self:note("SetAlpha")
	self.alpha = a
end
function Region:GetAlpha()
	return self.alpha
end
function Region:ClearAllPoints()
	self:note("ClearAllPoints")
	self.points = {}
end
function Region:SetPoint(...)
	self:note("SetPoint")
	self.points[#self.points + 1] = { ... }
end
function Region:GetNumPoints()
	return #self.points
end
function Region:GetPoint(i)
	local p = self.points[i or 1]
	if p then
		return unpack(p)
	end
end
Region.SetAllPoints = noop
function Region:SetSize(w, h)
	self.width, self.height = w, h
end
function Region:SetWidth(w)
	self:note("SetWidth")
	self.width = w
end
function Region:SetHeight(h)
	self.height = h
end
function Region:GetWidth()
	self:measure("GetWidth")
	return self.width
end
function Region:GetHeight()
	self:measure("GetHeight")
	return self.height
end
function Region:GetLeft()
	self:measure("GetLeft")
	return 0
end
function Region:GetRight()
	self:measure("GetRight")
	return self.width
end
function Region:GetTop()
	self:measure("GetTop")
	return 0
end
function Region:GetBottom()
	self:measure("GetBottom")
	return -self.height
end
function Region:SetText(t)
	self:note("SetText")
	self.text = t or ""
end
function Region:GetText()
	return self.text
end
function Region:SetFormattedText(fmt, ...)
	self:note("SetText")
	self.text = fmt:format(...)
end
function Region:GetStringWidth()
	self:measure("GetStringWidth")
	return #self.text * 6
end
function Region:GetUnboundedStringWidth()
	self:note("GetUnboundedStringWidth")
	return #self.text * 6
end
function Region.GetLineHeight()
	return 12
end
function Region.GetStringHeight()
	return 12
end
function Region.IsTruncated()
	return false
end
Region.SetJustifyH = noop
Region.SetWordWrap = noop
Region.SetTextColor = noop
Region.SetColorTexture = noop
Region.SetAtlas = noop
function Region:SetFrameLevel(l)
	self.level = l
end
function Region:GetFrameLevel()
	return self.level or 1
end
function Region:SetClipsChildren(v)
	self.clip = not not v
end
function Region:DoesClipChildren()
	return self.clip == true
end
function Region:EnableMouse(v)
	self:note("EnableMouse")
	self.clickEnabled, self.motionEnabled = not not v, not not v
end
function Region:SetMouseClickEnabled(v)
	self:note("SetMouseClickEnabled")
	self.clickEnabled = not not v
end
function Region:IsMouseClickEnabled()
	return self.clickEnabled
end
function Region:SetMouseMotionEnabled(v)
	self:note("SetMouseMotionEnabled")
	self.motionEnabled = not not v
end
function Region:IsMouseMotionEnabled()
	return self.motionEnabled
end
function Region:EnableMouseWheel(v)
	self.wheel = not not v
end
function Region:SetHitRectInsets(l, ri, t, b)
	self:note("SetHitRectInsets")
	self.hitInsets = { l, ri, t, b }
end
function Region:GetHitRectInsets()
	return unpack(self.hitInsets)
end
Region.RegisterForClicks = noop
function Region:SetScript(name, fn)
	self.scripts[name] = fn
end
function Region:GetScript(name)
	return self.scripts[name]
end
function Region:HookScript(name, fn)
	self.hooks[name] = self.hooks[name] or {}
	self.hooks[name][#self.hooks[name] + 1] = fn
end
function Region:FireHook(name, ...)
	for _, fn in ipairs(self.hooks[name] or {}) do
		fn(self, ...)
	end
end
function Region:RegisterCallback(event, fn, owner)
	self.callbacks[event] = self.callbacks[event] or {}
	self.callbacks[event][owner or fn] = fn
end
function Region:FireCallback(event, ...)
	for owner, fn in pairs(self.callbacks[event] or {}) do
		fn(owner, ...)
	end
end
function Region:SetHideIfUnscrollable(v)
	self.hideIfUnscrollable = v
end
function Region:SetPanExtentPercentage(v)
	self.panPct = v
end
function Region:SetVisibleExtentPercentage(v)
	self.visiblePct = v
	if self.hideIfUnscrollable then
		self.shown = v > 0 and v < 1
	end
end
function Region:SetScrollAllowed(v)
	self.scrollAllowed = v
end
function Region:SetScrollPercentage(v)
	self.scrollPct = v
end
function Region:GetScrollPercentage()
	return self.scrollPct or 0
end
function Region:note(op)
	if self._onCall then
		self._onCall(self, op)
	end
end
function Region:measure(op)
	if self._onMeasure then
		self._onMeasure(self, op)
	end
end

local function makeRegion(onMeasure, onCall)
	return setmetatable({
		shown = true,
		alpha = 1,
		points = {},
		width = 240,
		height = 20,
		text = "",
		clickEnabled = true,
		motionEnabled = true,
		hitInsets = { 0, 0, 0, 0 },
		scripts = {},
		hooks = {},
		callbacks = {},
		_onMeasure = onMeasure,
		_onCall = onCall,
	}, Region)
end
function Region:CreateTexture()
	return makeRegion(self._onMeasure, self._onCall)
end
function Region:CreateFontString()
	return makeRegion(self._onMeasure, self._onCall)
end

local function makeNode(data)
	local node = { data = data or {}, children = {}, collapsed = false }
	function node:GetData()
		return self.data
	end
	function node:GetNodes()
		return self.children
	end
	function node:Insert(childData)
		local child = makeNode(childData)
		self.children[#self.children + 1] = child
		return child
	end
	function node:IsCollapsed()
		return self.collapsed
	end
	return node
end

local function makeProvider()
	local root = makeNode({})
	return {
		GetRootNode = function()
			return root
		end,
		Insert = function(_, data)
			return root:Insert(data)
		end,
	}
end

local function makeNativeRow(scrollTarget, y, opts, onMeasure, onCall)
	opts = opts or {}
	local row = makeRegion(onMeasure, onCall)
	row.Label = makeRegion(onMeasure, onCall)
	row.Count = makeRegion(onMeasure, onCall)
	row.LockedIcon = makeRegion(onMeasure, onCall)
	row.LockedIcon:Hide()
	row.SkillUps = makeRegion(onMeasure, onCall)
	row.SelectedOverlay = makeRegion(onMeasure, onCall)
	if opts.category then
		row.CollapseButton = makeRegion(onMeasure, onCall)
	end
	if opts.clickEnabled ~= nil then
		row.clickEnabled = opts.clickEnabled
	end
	if opts.motionEnabled ~= nil then
		row.motionEnabled = opts.motionEnabled
	end
	row:SetPoint("TOPLEFT", scrollTarget, "TOPLEFT", 0, y)
	row:SetPoint("TOPRIGHT", scrollTarget, "TOPRIGHT", -5, y)
	-- Guard against writing any new field onto Blizzard's row table.
	local keys = {}
	for k in pairs(row) do
		keys[k] = true
	end
	return setmetatable({}, {
		__index = row,
		__newindex = function(_, k, v)
			assert(keys[k], "wrote new field onto Blizzard row: " .. tostring(k))
			row[k] = v
		end,
	})
end

local function Harness(dbInit, opts)
	opts = opts or {}
	local setDataProviderCalls, selectRecipeCalls = 0, 0
	local createdFrames, staleHandlers, registryCallbacks = {}, {}, {}
	local isLinked = false
	local unlearnedSource = opts.unlearned
		or { { recipeID = 9001, name = "Bundled Stew", skill = 60, thresholds = { 60, 70, 80, 90 } } }

	-- In the real WoW client (Blizzard ScrollBox.lua:155-159), measuring geometry while ScrollBox's anchors are
	-- dirty synchronously flushes layout and runs ScrollBox:OnSizeChanged under addon taint. The simulator
	-- batches layout at frame end so it cannot catch this; assert the ordering directly here.
	local boxDirty, counting = false, false
	local dirtyMeasures, widgetCalls = {}, {}
	local function onMeasure(region, op)
		if boxDirty then
			dirtyMeasures[#dirtyMeasures + 1] = op .. ":" .. tostring(region.debugName or region.kind or "region")
		end
	end
	local function onCall(region, op)
		if counting then
			widgetCalls[region] = widgetCalls[region] or {}
			widgetCalls[region][op] = (widgetCalls[region][op] or 0) + 1
		end
	end

	local list = makeRegion(onMeasure, onCall)
	list.debugName = "recipeList"
	list:SetSize(300, 140) -- viewportHeight = 100
	list.ScrollBar = makeRegion(onMeasure, onCall)
	list.ScrollBar.Back = makeRegion(onMeasure, onCall)
	list.ScrollBar.Forward = makeRegion(onMeasure, onCall)
	list.ScrollBar.Track = makeRegion(onMeasure, onCall)
	list.ScrollBar.Track.Thumb = makeRegion(onMeasure, onCall)
	list.NoResultsText = makeRegion(onMeasure, onCall)

	local scrollTarget = makeRegion(onMeasure, onCall)
	local box = makeRegion(onMeasure, onCall)
	box.debugName = "ScrollBox"
	box:SetPoint("TOPLEFT", list, "TOPLEFT", 8, -35)
	box:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -20, 5)
	local origBoxSetPoint = box.SetPoint
	function box:SetPoint(...)
		boxDirty = true
		return origBoxSetPoint(self, ...)
	end

	local currentProvider, realized, sizeOverride = nil, {}, nil
	function box.GetScrollTarget()
		return scrollTarget
	end
	function box.GetDataProvider()
		return currentProvider
	end
	function box:SetDataProvider(p)
		setDataProviderCalls = setDataProviderCalls + 1
		currentProvider = p
		self:FireCallback("OnDataProviderReassigned")
	end
	function box.GetDerivedExtent()
		onMeasure(box, "GetDerivedExtent")
		return #realized * 21
	end
	function box.GetDataProviderSize()
		return sizeOverride or #realized
	end
	function box.ForEachFrame(_, fn)
		for _, pair in ipairs(realized) do
			fn(pair[1], pair[2])
		end
	end
	list.ScrollBox = box
	function list.SelectRecipe()
		selectRecipeCalls = selectRecipeCalls + 1
	end

	local decoratedCount, decoratedRows = 0, {}
	local ns = {
		L = setmetatable({}, {
			__index = function(_, k)
				return k
			end,
		}),
		db = dbInit,
		RecipeData = {},
		SkillContext = function()
			return { skillLine = 185, skill = 50, max = 75 }
		end,
		GamepadUI = function()
			return false
		end,
		Readable = function(v)
			return v
		end,
		Describe = function(info)
			return { chance = 1, perSkillUp = info.recipeID * 10 }
		end,
		RangeThresholds = function(_, id)
			return { id, id + 10, id + 20, id + 30 }
		end,
		NetCost = function(id)
			return id * 10
		end,
		FormatRow = function()
			return "100%"
		end,
		RowColor = function()
			return {
				GetRGB = function()
					return 1, 1, 1
				end,
			}
		end,
		LearnSourceText = function(entry)
			return "Trainer (" .. tostring(entry.skill or 1) .. ")"
		end,
		UnlearnedRecipes = function()
			return unlearnedSource
		end,
		BuffProfessionLines = function()
			return {}
		end,
		ProfessionSkillLine = function()
			return 185
		end,
		HideOwnedTooltip = noop,
		ShowRecipeTooltip = noop,
		OwnTooltip = function()
			return makeRegion()
		end,
		HandleRecipeShortcut = noop,
		ShowUnlearnedRecipePreview = noop,
		PreviewRecipeID = noop,
		SetRecipeRowInView = noop,
		AttachRecipePreview = function()
			return noop
		end,
		AttachRoute = noop,
		AttachGear = noop,
		AttachBuffs = noop,
		AttachAuctionSearch = noop,
		AttachDetailsBar = noop,
		SetOption = function(k, v)
			dbInit[k] = v
		end,
		Print = noop,
		WhenEvent = noop,
		WhenStale = function(name, fn)
			staleHandlers[name] = fn
		end,
	}

	local env = setmetatable({
		CreateFrame = function(kind, name, parent, template)
			local f = makeRegion(onMeasure, onCall)
			f.kind, f.name, f.parent, f.template = kind, name, parent, template
			if
				opts.zeroViewportWidth
				and kind == "Frame"
				and parent == list
				and not template
				and #createdFrames == 1
			then
				f.width = 0
			end
			createdFrames[#createdFrames + 1] = f
			return f
		end,
		CreateTreeDataProvider = makeProvider,
		ScrollBoxConstants = { RetainScrollPosition = true },
		ScrollUtil = {
			AddInitializedFrameCallback = noop,
			AddReleasedFrameCallback = function(_, fn, owner)
				box:RegisterCallback("OnReleasedFrame", fn, owner)
			end,
		},
		EventRegistry = {
			RegisterCallback = function(_, ev, fn, owner)
				registryCallbacks[ev] = registryCallbacks[ev] or {}
				registryCallbacks[ev][owner or fn] = fn
			end,
		},
		Menu = { ModifyMenu = noop },
		ProfessionsFrame = { CraftingPage = { RecipeList = list }, professionInfo = { professionID = 185 } },
		Professions = {
			GetHighestLearnedRecipe = function(info)
				return info
			end,
		},
		ForeverCore = {
			ProfessionTabs = {
				Selected = function()
					return false
				end,
			},
		},
		C_TradeSkillUI = {
			GetCraftableCount = function()
				return 0
			end,
			GetRecipeItemNameFilter = function()
				return ""
			end,
			GetBaseProfessionInfo = function()
				return { professionID = 185, professionName = "Cooking" }
			end,
			IsTradeSkillLinked = function()
				return isLinked
			end,
			IsTradeSkillGuild = function()
				return false
			end,
		},
		C_Item = { GetItemInfo = noop },
		UnitLevel = function()
			return 60
		end,
		IsModifiedClick = function()
			return false
		end,
		GRAY_FONT_COLOR = {
			GetRGB = function()
				return 0.5, 0.5, 0.5
			end,
		},
		HIGHLIGHT_FONT_COLOR = {
			GetRGB = function()
				return 1, 1, 1
			end,
		},
		strfind = string.find,
		strlower = string.lower,
		strcmputf8i = function(a, b)
			return a < b and -1 or (a > b and 1 or 0)
		end,
	}, { __index = _G })

	setfenv(assert(loadfile("UI/RecipeList.lua")), env)("SkillUpForever", ns)
	setfenv(assert(loadfile("UI/RecipeRows.lua")), env)("SkillUpForever", ns)
	local realDecorate = ns.DecorateRecipeRow
	ns.DecorateRecipeRow = function(row, node)
		decoratedCount = decoratedCount + 1
		decoratedRows[row] = (decoratedRows[row] or 0) + 1
		return realDecorate(row, node)
	end
	ns.AttachRecipeList()

	local function hasPendingFlush()
		for _, f in ipairs(createdFrames) do
			if f:GetScript("OnUpdate") then
				return true
			end
		end
		return false
	end

	local function flushOnce()
		boxDirty = false
		local ran = 0
		for _, f in ipairs(createdFrames) do
			local onUpdate = f:GetScript("OnUpdate")
			if onUpdate then
				ran = ran + 1
				onUpdate(f, 0.016)
			end
		end
		return ran
	end

	local function flushAll()
		local ticks = 0
		for _ = 1, 6 do
			if flushOnce() == 0 then
				break
			end
			ticks = ticks + 1
		end
		return ticks
	end

	return {
		ns = ns,
		list = list,
		box = box,
		scrollTarget = scrollTarget,
		createdFrames = createdFrames,
		viewport = createdFrames[2],
		scrollBar = createdFrames[3],
		flushOnce = flushOnce,
		flushAll = flushAll,
		hasPendingFlush = hasPendingFlush,
		setProvider = function(p, rows, override)
			currentProvider, realized, sizeOverride = p, rows, override
			box:FireCallback("OnDataProviderReassigned")
		end,
		fireEvent = function(ev, ...)
			for owner, fn in pairs(registryCallbacks[ev] or {}) do
				fn(owner, ...)
			end
		end,
		stale = staleHandlers,
		makeRow = function(_, y, rowOpts)
			return makeNativeRow(scrollTarget, y, rowOpts, onMeasure, onCall)
		end,
		setLinked = function(v)
			isLinked = v
		end,
		counts = function()
			return setDataProviderCalls, selectRecipeCalls
		end,
		dirtyMeasures = dirtyMeasures,
		resetDecorations = function()
			decoratedCount, decoratedRows = 0, {}
		end,
		decorations = function()
			return decoratedCount, decoratedRows
		end,
		measureCalls = function(fn)
			widgetCalls, counting = {}, true
			fn()
			counting = false
			return widgetCalls
		end,
	}
end

-- Attach-time mode lock: flipping sortGameRows mid-session does not switch modes.
do
	local h = Harness({ sortMode = "skill", unlearnedSortMode = "skill", sortGameRows = false })
	local p = makeProvider()
	p:Insert({ recipeInfo = { recipeID = 30, name = "Beta", learned = true } })
	p:Insert({ recipeInfo = { recipeID = 10, name = "Alpha", learned = true } })
	h.ns.db.sortGameRows = true
	h.setProvider(p, {})
	assert(h.counts() == 1, "flipping sortGameRows on mid-session keeps provider replacement")
end

-- Items 1, 2, 3, 4, 5, 7: viewport visibility, box overflow hit-rect & bottom border clip, no dirty measures,
-- exact mouse flag restore (CollapseButton, padding, motion-only), Deactivate preserves newer Blizzard anchor,
-- and 5px right padding.
do
	local h = Harness({ sortMode = "skill", unlearnedSortMode = "skill", sortGameRows = true, showRowText = true })
	assert(not h.viewport:IsShown(), "item 1: viewport starts hidden while inactive")
	assert(select(4, h.viewport:GetPoint(2)) == -25, "item 7: viewport keeps 5px right padding clear of scrollbar")

	local p = makeProvider()
	local cat = p:Insert({ categoryInfo = { categoryID = 1, name = "Food" } })
	local padTop = cat:Insert({ topPadding = true })
	local catRow = h.makeRow(cat, 0, { category = true })
	local padRow = h.makeRow(padTop, -26, { clickEnabled = false, motionEnabled = false })
	local rows, byID = { { catRow, cat }, { padRow, padTop } }, {}
	for i, id in ipairs({ 80, 20, 60, 10, 50, 30, 70, 40 }) do
		local n = cat:Insert({ recipeInfo = { recipeID = id, name = "Recipe " .. id, learned = true } })
		local r = h.makeRow(n, -27 - (i - 1) * 21, id == 70 and { clickEnabled = false, motionEnabled = true } or nil)
		rows[#rows + 1] = { r, n }
		byID[id] = r
	end
	h.ns.db.sortGameRows = false -- mid-session toggle must not switch modes
	h.setProvider(p, rows)
	h.flushAll()

	local sdpCalls, selCalls = h.counts()
	assert(sdpCalls == 0 and selCalls == 0, "sortGameRows never calls SetDataProvider or SelectRecipe")
	assert(h.viewport:IsShown(), "item 1: viewport shows when active")
	assert(select(4, h.box:GetHitRectInsets()) == 112, "item 2: stretched ScrollBox bottom inset equals overflow")
	assert(select(4, byID[10]:GetPoint(2)) == -5, "item 7: native rows keep 5px right padding")
	assert(byID[50]:GetAlpha() == 0, "item 2: row crossing vh=100 is parked instead of drawing over bottom border")
	assert(
		not catRow.CollapseButton:IsMouseClickEnabled() and not catRow.CollapseButton:IsMouseMotionEnabled(),
		"item 4: parked category header disables CollapseButton"
	)

	-- Item 3 & 6: resize and WhenStale("recipeList") defer decoration and skip parked rows.
	h.resetDecorations()
	h.list:FireHook("OnSizeChanged", 340, 140)
	assert(h.decorations() == 0, "item 3: OnSizeChanged defers redecoration")
	h.flushAll()
	local decAfter, decMap = h.decorations()
	assert(decAfter > 0 and not decMap[byID[60]], "item 6: deferred redecoration skips parked rows")

	h.resetDecorations()
	h.stale.recipeList()
	assert(h.decorations() == 0, "item 3: WhenStale(recipeList) defers redecoration")
	h.flushAll()

	-- Scroll brings stale parked row 70 into view: decorates once and restores exact motion-only flags.
	h.resetDecorations()
	h.box:FireHook("OnMouseWheel", -10)
	local _, scrollDec = h.decorations()
	assert(scrollDec[byID[70]] == 1, "item 6: stale parked row decorates when scrolled into view")
	assert(
		not byID[70]:IsMouseClickEnabled() and byID[70]:IsMouseMotionEnabled(),
		"item 4: motion-only row restores click=false, motion=true"
	)

	-- Item 5: Blizzard re-anchors row 10 before Deactivate; Deactivate must keep Blizzard's newer anchor.
	byID[10]:ClearAllPoints()
	byID[10]:SetPoint("TOPLEFT", h.scrollTarget, "TOPLEFT", 0, -999)
	h.setLinked(true)
	h.stale.recipeList()
	h.flushAll()

	assert(#h.dirtyMeasures == 0, "item 3: zero dirty measures: " .. table.concat(h.dirtyMeasures, ", "))
	assert(not h.viewport:IsShown(), "item 1: Deactivate hides viewport")
	assert(select(4, h.box:GetHitRectInsets()) == 0, "item 2: Deactivate resets ScrollBox hit-rect insets")
	local _, rel10, _, _, y10 = byID[10]:GetPoint(1)
	assert(rel10 == h.scrollTarget and y10 == -999, "item 5: Deactivate preserves Blizzard's newer anchor")
	assert(select(2, byID[80]:GetPoint(1)) == h.scrollTarget, "Deactivate restores rows still anchored to box")
	assert(
		not padRow:IsMouseClickEnabled() and not padRow:IsMouseMotionEnabled(),
		"item 4: padding stays non-interactive after Deactivate"
	)
	assert(
		catRow.CollapseButton:IsMouseClickEnabled() and catRow.CollapseButton:IsMouseMotionEnabled(),
		"item 4: CollapseButton restored on Deactivate"
	)
end

-- Items 6 & 10: 100-row scroll cost (parked rows untouched, unchanged visible unlearned rows not refitted)
-- and zero viewport width fallback.
do
	local unlearned = {}
	for i = 1, 40 do
		unlearned[i] = {
			recipeID = 9000 + i,
			name = ("Unlearned %02d"):format(i),
			skill = i,
			thresholds = { i, i + 10, i + 20, i + 30 },
		}
	end
	local h = Harness({ sortMode = "skill", unlearnedSortMode = "skill", showUnlearned = true, sortGameRows = true }, {
		unlearned = unlearned,
		zeroViewportWidth = true,
	})
	local p = makeProvider()
	local cat = p:Insert({ categoryInfo = { categoryID = 1, name = "Food" } })
	local rows, learnedRows = { { h.makeRow(cat, 0, { category = true }), cat } }, {}
	for i = 1, 60 do
		local n = cat:Insert({ recipeInfo = { recipeID = i, name = ("Learned %02d"):format(i), learned = true } })
		local r = h.makeRow(n, -26 - (i - 1) * 21)
		rows[#rows + 1] = { r, n }
		learnedRows[i] = r
	end
	h.setProvider(p, rows)
	h.flushAll()

	local calls = h.measureCalls(function()
		h.box:FireHook("OnMouseWheel", -1)
	end)
	for i = 20, 60 do
		assert(calls[learnedRows[i]] == nil, "item 6: already-parked row " .. i .. " got 0 widget calls")
	end

	h.scrollBar:FireCallback("OnScroll", 0.85)
	local fittedWidth
	for _, f in ipairs(h.createdFrames) do
		if f.fittedWidth and f:IsShown() then
			fittedWidth = f.fittedWidth
			break
		end
	end
	assert(fittedWidth == 300 - 8 - 20 - 5, "item 10: zero viewport width falls back to computed list width")

	local uCalls = h.measureCalls(function()
		h.box:FireHook("OnMouseWheel", -1)
	end)
	local textWrites = 0
	for _, f in ipairs(h.createdFrames) do
		if f.Label and uCalls[f.Label] and uCalls[f.Label].SetText then
			textWrites = textWrites + uCalls[f.Label].SetText
		end
	end
	assert(textWrites <= 3, "item 6: wheel step refits only newly entering unlearned rows, got " .. textWrites)
end

-- Item 9: 1000+ realized elements leaves the client's layout alone without stretching ScrollBox.
do
	local h = Harness({ sortMode = "skill", unlearnedSortMode = "skill", sortGameRows = true })
	local p = makeProvider()
	local cat = p:Insert({ categoryInfo = { categoryID = 1, name = "Food" } })
	local n1 = cat:Insert({ recipeInfo = { recipeID = 10, name = "Bread", learned = true } })
	h.setProvider(p, { { h.makeRow(cat, 0, { category = true }), cat }, { h.makeRow(n1, -26), n1 } }, 1000)
	h.flushAll()
	assert(not h.viewport:IsShown() and select(5, h.box:GetPoint(2)) == 5, "item 9: 1000 elements skips stretch")
end

-- Item 12: OnRecipeSelected reveals an offscreen recipe without jumping on initial auto-select or visible clicks.
do
	local h = Harness({ sortMode = "skill", unlearnedSortMode = "skill", sortGameRows = true })
	local p = makeProvider()
	local cat = p:Insert({ categoryInfo = { categoryID = 1, name = "Food" } })
	local rows, byID = { { h.makeRow(cat, 0, { category = true }), cat } }, {}
	for i = 1, 20 do
		local n = cat:Insert({ recipeInfo = { recipeID = i * 10, name = ("Recipe %02d"):format(i), learned = true } })
		local r = h.makeRow(n, -26 - (i - 1) * 21)
		rows[#rows + 1] = { r, n }
		byID[i * 10] = r
	end
	h.setProvider(p, rows)
	h.flushAll()
	h.fireEvent("ProfessionsRecipeListMixin.Event.OnRecipeSelected", { recipeID = 180 }, h.list)
	assert(byID[10]:GetAlpha() == 1, "item 12: initial auto-select keeps row 1 at top")
	h.fireEvent("ProfessionsRecipeListMixin.Event.OnRecipeSelected", { recipeID = 150 }, h.list)
	assert(byID[150]:GetAlpha() == 1, "item 12: offscreen selection scrolls into view")
	local pct = h.scrollBar:GetScrollPercentage()
	h.fireEvent("ProfessionsRecipeListMixin.Event.OnRecipeSelected", { recipeID = 140 }, h.list)
	assert(h.scrollBar:GetScrollPercentage() == pct, "item 12: visible selection does not jump")

	-- Defect 2a: clicking a partly visible top-clipped row does not jump, while a bottom-parked row reveals.
	h.scrollBar:FireCallback("OnScroll", 10 / (20 * 21 - 1 - 100))
	assert(byID[10]:GetAlpha() == 1 and byID[10].hitInsets[3] > 0, "row 10 is partly clipped at top")
	h.fireEvent("ProfessionsRecipeListMixin.Event.OnRecipeSelected", { recipeID = 20 }, h.list)
	local partialPct = h.scrollBar:GetScrollPercentage()
	h.fireEvent("ProfessionsRecipeListMixin.Event.OnRecipeSelected", { recipeID = 10 }, h.list)
	assert(
		math.abs(h.scrollBar:GetScrollPercentage() - partialPct) < 1e-6,
		"partly visible top-clipped row must not re-centre on click"
	)

	h.scrollBar:FireCallback("OnScroll", 0)
	assert(byID[50]:GetAlpha() == 0, "row 50 crossing bottom edge is parked")
	h.fireEvent("ProfessionsRecipeListMixin.Event.OnRecipeSelected", { recipeID = 50 }, h.list)
	assert(
		byID[50]:GetAlpha() == 1 and h.scrollBar:GetScrollPercentage() > 0,
		"bottom-parked row is treated as outside and revealed"
	)
end

-- Defect 2b: pendingRevealID is cleared on native fallback and Deactivate so old selections never reveal later.
do
	local h = Harness({ sortMode = "blizzard", unlearnedSortMode = "skill", sortGameRows = true })
	local p = makeProvider()
	local cat = p:Insert({ categoryInfo = { categoryID = 1, name = "Food" } })
	local rows, byID = { { h.makeRow(cat, 0, { category = true }), cat } }, {}
	for i = 1, 20 do
		local n = cat:Insert({ recipeInfo = { recipeID = i * 10, name = ("Recipe %02d"):format(i), learned = true } })
		local r = h.makeRow(n, -26 - (i - 1) * 21)
		rows[#rows + 1] = { r, n }
		byID[i * 10] = r
	end
	h.setProvider(p, rows)
	h.flushAll()

	-- Queue a reveal while inactive (native fallback), then activate sorting later.
	h.fireEvent("ProfessionsRecipeListMixin.Event.OnRecipeSelected", { recipeID = 10 }, h.list)
	h.fireEvent("ProfessionsRecipeListMixin.Event.OnRecipeSelected", { recipeID = 180 }, h.list)
	h.flushAll()
	h.ns.db.sortMode = "skill"
	h.stale.recipeList()
	h.flushAll()
	assert(
		h.scrollBar:GetScrollPercentage() == 0 and byID[10]:GetAlpha() == 1,
		"native fallback clears pendingRevealID"
	)

	-- Queue a reveal while active with planDirty, then deactivate via linked window before reactivating.
	h.box:FireCallback("OnLayout")
	h.fireEvent("ProfessionsRecipeListMixin.Event.OnRecipeSelected", { recipeID = 190 }, h.list)
	h.setLinked(true)
	h.flushAll()
	h.setLinked(false)
	h.stale.recipeList()
	h.flushAll()
	assert(h.scrollBar:GetScrollPercentage() == 0 and byID[10]:GetAlpha() == 1, "Deactivate clears pendingRevealID")
end

-- Defect 1: WhenStale(recipeList) redecorates on every inactive exit without looping, and active -> inactive
-- redecorates stale parked rows on the next flush without measuring in the same frame as ScrollBox re-anchor.
do
	local h = Harness({ sortMode = "blizzard", unlearnedSortMode = "skill", sortGameRows = true, showRowText = true })
	local p = makeProvider()
	local cat = p:Insert({ categoryInfo = { categoryID = 1, name = "Food" } })
	local rows, byID = { { h.makeRow(cat, 0, { category = true }), cat } }, {}
	for i = 1, 8 do
		local id = i * 10
		local n = cat:Insert({ recipeInfo = { recipeID = id, name = "Recipe " .. id, learned = true } })
		local r = h.makeRow(n, -26 - (i - 1) * 21)
		rows[#rows + 1] = { r, n }
		byID[id] = r
	end
	h.setProvider(p, rows)
	h.flushAll()

	local function assertInactiveRedecorates(label)
		h.resetDecorations()
		h.stale.recipeList()
		assert(h.decorations() == 0, label .. ": redecoration is deferred")
		local ticks = h.flushAll()
		local _, decMap = h.decorations()
		assert(ticks == 1 and not h.hasPendingFlush(), label .. ": single flush with no reschedule")
		assert(decMap[byID[10]] == 1 and decMap[byID[80]] == 1, label .. ": rows redecorated while inactive")
	end

	-- Inactive via native mode, linked window, collapsed category, 1000+ elements, and plan error.
	assertInactiveRedecorates("native")
	h.ns.db.sortMode = "skill"
	h.setLinked(true)
	assertInactiveRedecorates("linked")
	h.setLinked(false)
	cat.collapsed = true
	assertInactiveRedecorates("collapsed")
	cat.collapsed = false
	h.setProvider(p, rows, 1000)
	h.flushAll()
	assertInactiveRedecorates("1000+")
	h.setProvider(p, rows)
	h.flushAll()

	-- Active -> inactive with a stale parked row (80) and no new Invalidate(true): Deactivate re-anchors box
	-- with zero dirty measures, defers redecoration one frame, decorates row 80 on the next flush, and stops.
	assert(byID[80]:GetAlpha() == 0, "row 80 is parked while active")
	h.resetDecorations()
	h.stale.recipeList()
	h.flushAll()
	local _, activeDec = h.decorations()
	assert(activeDec[byID[10]] == 1 and activeDec[byID[80]] == nil, "parked row 80 marked stale instead of decorated")

	h.resetDecorations()
	h.ns.db.sortMode = "blizzard"
	h.box:FireCallback("OnLayout")
	assert(h.flushOnce() == 1, "first flush deactivates")
	assert(#h.dirtyMeasures == 0, "no dirty measures in same frame as Deactivate re-anchor")
	assert(h.decorations() == 0 and h.hasPendingFlush(), "stale parked redecoration deferred past Deactivate")
	local ticks = h.flushAll()
	local _, afterDec = h.decorations()
	assert(ticks == 1 and not h.hasPendingFlush(), "next flush redecorates once and stops")
	assert(afterDec[byID[80]] == 1, "formerly parked stale row is redecorated after Deactivate")
	assert(#h.dirtyMeasures == 0, "zero dirty measures across full transition")

	-- PlanRecipeList error while active also deactivates and flushes pending redecoration cleanly.
	h.ns.db.sortMode = "skill"
	h.stale.recipeList()
	h.flushAll()
	assert(h.viewport:IsShown(), "reactivated before plan error check")
	local realPlan = h.ns.PlanRecipeList
	h.ns.PlanRecipeList = function()
		error("boom")
	end
	h.resetDecorations()
	h.stale.recipeList()
	local errTicks = h.flushAll()
	local _, errDec = h.decorations()
	h.ns.PlanRecipeList = realPlan
	assert(not h.viewport:IsShown() and not h.hasPendingFlush(), "plan error deactivates without looping")
	assert(errTicks == 2 and errDec[byID[80]] == 1, "plan error flushes redecoration on next frame")
	assert(#h.dirtyMeasures == 0, "zero dirty measures on plan error deactivation")
end

-- Defect 3: SetScrollOffset while blizzardLaidOut is pending snapshots native anchors without clearing
-- blizzardLaidOut for the pending flush.
do
	local h = Harness({ sortMode = "skill", unlearnedSortMode = "skill", sortGameRows = true })
	local p = makeProvider()
	local cat = p:Insert({ categoryInfo = { categoryID = 1, name = "Food" } })
	local rows, byID = { { h.makeRow(cat, 0, { category = true }), cat } }, {}
	for i = 1, 10 do
		local id = i * 10
		local n = cat:Insert({ recipeInfo = { recipeID = id, name = "Recipe " .. id, learned = true } })
		local r = h.makeRow(n, -26 - (i - 1) * 21)
		rows[#rows + 1] = { r, n }
		byID[id] = r
	end
	h.setProvider(p, rows)
	h.flushAll()

	-- Release rows 20 and 30 so their old nativePoints are dropped; Blizzard re-lays out row 20 first.
	h.box:FireCallback("OnReleasedFrame", byID[20])
	h.box:FireCallback("OnReleasedFrame", byID[30])
	byID[20]:ClearAllPoints()
	byID[20]:SetPoint("TOPLEFT", h.scrollTarget, "TOPLEFT", 0, -333)
	h.box:FireCallback("OnUpdate")

	-- Player scrolls before the pending flush runs: row 20 must be snapshotted, and blizzardLaidOut must stay true.
	h.box:FireHook("OnMouseWheel", -1)

	-- Later in the same frame before the flush, Blizzard lays out row 30 (without another callback).
	byID[30]:ClearAllPoints()
	byID[30]:SetPoint("TOPLEFT", h.scrollTarget, "TOPLEFT", 0, -444)
	h.flushAll()

	h.setLinked(true)
	h.stale.recipeList()
	h.flushAll()

	local _, rel20, _, _, y20 = byID[20]:GetPoint(1)
	local _, rel30, _, _, y30 = byID[30]:GetPoint(1)
	assert(rel20 == h.scrollTarget and y20 == -333, "SetScrollOffset snapshotted row 20 native anchor")
	assert(rel30 == h.scrollTarget and y30 == -444, "SetScrollOffset kept blizzardLaidOut for pending flush")
end

-- Items 8 & 11: real UI/RecipePreview.lua keeps parked overlays hidden and clipped across Bind, and fires
-- "previewSelection" (not "preview") when switching between two open previews.
do
	local changed = {}
	local ns = {
		L = setmetatable({}, {
			__index = function(_, k)
				return k
			end,
		}),
		db = { showTooltip = false, detailsBar = false },
		GamepadUI = function()
			return false
		end,
		Readable = function(v)
			return v
		end,
		Changed = function(kind)
			changed[#changed + 1] = kind
		end,
		HideOwnedTooltip = noop,
		ShowRecipeTooltip = noop,
		OwnTooltip = function()
			return makeRegion()
		end,
		WhenEvent = noop,
		WhenStale = noop,
		SkillContext = noop,
		RecipeOutput = noop,
		RecipeRequirements = function()
			return {}
		end,
		Describe = function()
			return {}
		end,
		DetailsBar = noop,
		LearnSource = noop,
		Reagents = function()
			return {}
		end,
		CreateSkillBar = function()
			local b = makeRegion()
			b.SetParent = noop
			return b
		end,
	}
	local page, form = makeRegion(), makeRegion()
	page.GetHighestFrameLevel = function()
		return 1
	end
	page.RecipeList = makeRegion()
	page.RecipeList.ScrollBox = makeRegion()
	page.RecipeList.ScrollBox.ForEachFrame = noop
	page.SchematicForm = form
	page.CreateButton = makeRegion()
	page.CreateButton.GetTextWidth = function()
		return 40
	end
	form.GetRegions = noop
	form.GetChildren = noop
	form.OutputText = makeRegion()
	form.OutputText.GetFontObject = noop
	form.OutputText.GetFont = noop
	form.Description, form.RequiredTools = form.OutputText, form.OutputText

	local lastCreated
	local env = setmetatable({
		CreateFrame = function()
			local f = makeRegion()
			f.SetScrollChild, f.SetVerticalScroll = noop, noop
			f.GetVerticalScroll = function()
				return 0
			end
			f.GetVerticalScrollRange = function()
				return 0
			end
			f.Icon, f.Count, f.CountShadow = makeRegion(), makeRegion(), makeRegion()
			f.GetTextWidth = function()
				return 40
			end
			lastCreated = f
			return f
		end,
		EventRegistry = { RegisterCallback = noop },
		ScrollUtil = { AddReleasedFrameCallback = noop },
		Professions = { SetupOutputIconCommon = noop },
		ForeverCore = {
			ProfessionTabs = {
				Selected = function()
					return false
				end,
			},
		},
		C_TradeSkillUI = { GetRecipeInfo = noop, GetRecipeDescription = noop, GetRecipeSourceText = noop },
		C_Spell = { GetSpellTexture = noop, GetSpellDescription = noop },
		C_Item = { GetItemIconByID = noop, GetItemQualityByID = noop, GetItemNameByID = noop },
		Enum = { RecipeRequirementType = { Totem = 1, SpellFocus = 2, Area = 3 } },
		HIGHLIGHT_FONT_COLOR = {
			GetRGB = function()
				return 1, 1, 1
			end,
			WrapTextInColorCode = function(_, s)
				return s
			end,
		},
		GRAY_FONT_COLOR = {
			GetRGB = function()
				return 0.5, 0.5, 0.5
			end,
		},
		RED_FONT_COLOR = {
			WrapTextInColorCode = function(_, s)
				return s
			end,
		},
		IsModifiedClick = function()
			return false
		end,
	}, { __index = _G })
	setfenv(assert(loadfile("UI/RecipePreview.lua")), env)("SkillUpForever", ns)
	local bind = ns.AttachRecipePreview(page)
	local row = makeRegion()
	local data = { recipeInfo = { recipeID = 500, name = "Unlearned A", learned = false } }
	bind(row, data)
	local overlay = assert(lastCreated)
	ns.SetRecipeRowInView(row, false)
	bind(row, data)
	assert(not overlay:IsShown(), "item 8: stale redraw keeps parked preview overlay hidden")
	ns.SetRecipeRowInView(row, true, 12, 0)
	bind(row, data)
	assert(overlay:IsShown() and overlay.hitInsets[3] == 12, "item 8: stale redraw preserves overlay clip insets")

	ns.ShowUnlearnedRecipePreview(page, 500, "Unlearned A")
	ns.ShowUnlearnedRecipePreview(page, 501, "Unlearned B")
	ns.CloseRecipePreview()
	assert(
		table.concat(changed, ",") == "preview,previewSelection,preview",
		"item 11: preview switch fires previewSelection only, got " .. table.concat(changed, ",")
	)
end

print("recipe_rows_spec: ok")

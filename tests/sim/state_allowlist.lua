-- Reviewed sites in the pinned Blizzard UI. Each entry covers the named operation's individual writes.
-- SkillUp writes to these callback registrations, widget internals or display caches through their APIs.
local native = {}
local function permit(file, lines, reason)
	for _, line in ipairs(lines) do
		native[file .. ":" .. line] = reason
	end
end

permit("Blizzard_Menu/Menu.lua", { 214, 2371, 630, 962 }, "Menu descriptions and proxy bookkeeping.")
permit("Blizzard_SharedXMLBase/ProxyUtil.lua", { 109, 116 }, "Create or release menu and widget proxies.")
permit("Blizzard_SharedXMLBase/Pools.lua", { 200, 445 }, "Object pool bookkeeping on acquisition and release.")
permit(
	"Blizzard_SharedXMLBase/SecureTypes.lua",
	{ 36, 40, 118, 288 },
	"Private collection bookkeeping for widget construction."
)
permit(
	"Blizzard_SharedXMLBase/TemplateInfoCache.lua",
	{ 15 },
	"Template metadata cache populated by widget construction."
)
permit("Blizzard_SharedXMLBase/FrameUtil.lua", { 29 }, "Initialize the widget template's update latch.")
permit("Blizzard_SharedXML/TimeUtil.lua", { 183 }, "Update interval for frame rendering.")
permit(
	"Blizzard_Settings_Shared/Blizzard_Setting.lua",
	{ 164, 165, 254 },
	"Persist and notify the selected settings value."
)
permit("Blizzard_MoneyFrame/Mainline/MoneyFrame.lua", { 168, 232, 233, 234, 235, 274, 275 }, "Money widget rendering.")
permit(
	"Blizzard_ObjectAPI/Mainline/AsyncCallbackSystem.lua",
	{ 88, 99 },
	"Register and remove asynchronous item data waits."
)
permit("Blizzard_SharedXML/InputUtil.lua", { 130 }, "Speculative gamepad icon display cache.")
permit("Blizzard_SharedXML/LayoutFrame.lua", { 109 }, "Menu template layout bookkeeping.")
permit("Blizzard_SharedXML/Shared/InputIcons/InputIconTexture.lua", { 716, 724 }, "Display the current input icon.")
permit("Blizzard_SharedXML/Shared/InputBox/InputBoxTemplates.lua", { 269 }, "Native numeric input value.")
permit("Blizzard_GamepadSmartNavigation/SmartNavigation.lua", { 1642 }, "Invalidate cached navigation button groups.")
permit("Blizzard_ItemButton/Shared/ItemButtonTemplate.lua", { 55 }, "Refresh item context highlights.")
permit("Blizzard_ItemButton/Mainline/ItemButtonTemplate.lua", { 18, 185, 186, 335, 338 }, "Refresh item display state.")
permit(
	"Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua",
	{ 59, 71, 1130, 1168, 1178 },
	"Coalesce simulated bag layout refreshes."
)
permit(
	"Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua",
	{ 1915, 1917, 1926, 1960 },
	"Native bag button display updates."
)
permit("Blizzard_SharedXML/Shared/Scroll/ScrollBar.lua", { 134 }, "Update the scrollbar's displayed extent.")
permit("Blizzard_SharedXML/Shared/Scroll/ScrollBox.lua", { 147 }, "Update scroll layout.")
permit("Blizzard_SharedXML/Shared/Scroll/ScrollController.lua", { 149, 177 }, "Update scrolling extent and percentage.")
permit("Blizzard_SharedXML/Shared/Scroll/ScrollUtil.lua", { 420 }, "Update scroll selection bookkeeping.")

-- These public API notifications synchronously dispatch display or add-on settings events.
-- Keep the permissions on the exact registry slots. Private registries and other event keys fail.
local notifications = {
	["Tooltip.OnShown"] = "Notify narration that a tooltip opened.",
	["Tooltip.OnHidden"] = "Notify narration that a tooltip closed.",
	["ContainerFrameItemButton.EnterButton"] = "Notify listeners when a native item tooltip opens.",
	["MenuProxy.OnShow"] = "Notify clients that a menu opened.",
	["MenuProxy.OnHide"] = "Notify clients that a menu hid.",
	["MenuProxy.OnClose"] = "Notify clients that a menu closed.",
	["UIParentPanelManager.HideUIPanel"] = "Notify clients that a panel closed.",
}
local dispatch = { [163] = true, [196] = true, [219] = true }
local registration = { [138] = true, [178] = true, [237] = true }
local events = {
	ADDON_LOADED = "Wait for the embedded core and the Professions addon to load.",
	PLAYER_LOGIN = "Resolve the embedded core at login.",
	["Professions.ProfessionSelected"] = "Close the preview when the current profession changes.",
	["Professions.TransactionUpdated"] = "Refresh the route's craft count.",
	["Professions.CraftingDisplayRefresh"] = "Refresh the recipe preview and route craft controls.",
	["Professions.RecipeSelected"] = "Refresh the route craft controls for the selected recipe.",
	["Professions.RecipeListOnEnter"] = "Display SkillUp's recipe tooltip for a native row.",
	["ProfessionsFrame.TabSet"] = "Close the preview when the window changes tabs.",
	["ProfessionsRecipeListMixin.Event.OnRecipeSelected"] = "Update the preview, details bar and reagent search.",
	["ProfessionsDebug.CraftingRecipeListRecipeClicked"] = "Return to crafting when selection stays the same.",
	["Settings.CategoryDefaulted"] = "Restore SkillUp's defaults from the Settings category.",
}

local function registrationReason(target)
	local registry, event = target:match("^(%w+)%.callbackTables%.[12]%.(.+)$")
	if registry == "EventRegistry" then
		return events[event]
	elseif registry == "RecipeListScrollBox" and event == "OnDataProviderReassigned" then
		return "Sort or filter each list the client gives its recipe list, in place (WFA-38 waiver, #1129)."
	elseif registry == "SettingsCallbackRegistry" and event:match("^SkillUpForever_") then
		return "Listen for changes to SkillUp's own settings."
	elseif
		registry == "CVarCallbackRegistry"
		and (event == "GamepadFocusStateColor" or event == "GamepadFocusStateOpacity")
	then
		return "Apply the gamepad focus colour and opacity to the shopping list's input widget."
	elseif registry == "InputDeviceIconSetManager" and event == "ACTIVE_INPUT_DEVICE_ICON_SET_UPDATED" then
		return "Keep the shopping list's input icon in sync with the active device."
	end
end

local previewRegions = {
	ProfessionsFrameCount = true,
	ProfessionsFrameIconTexture = true,
	ProfessionsFrameNormalTexture = true,
	ProfessionsFrameSearchOverlay = true,
	ProfessionsFrameStock = true,
}

local globals = {
	SLASH_SKILLUPFOREVER1 = "SkillUp's slash alias.",
	SkillUpForever = "SkillUp's public API.",
	SkillUpForeverDB = "SkillUp's SavedVariables.",
	SkillUpForever_OnAddonCompartmentClick = "SkillUp's registered compartment callback.",
}

return function(target, key, writer, createdFrame)
	if target == "_G" then
		if globals[key] then
			return globals[key]
		end
		if writer.file == "tools/forever_sim/widgets.lua" then
			if
				key:match("^GameTooltipTextLeft%d+$")
				or key:match("^GameTooltipTextRight%d+$")
				or key:match("^SkillUpForeverTooltipText[LR]%l+%d+$")
			then
				return "Simulator regenerates native tooltip text regions on demand."
			end
			local source = writer.origin and writer.origin.file
			if previewRegions[key] and (source == "SkillUpForever/UI/RecipePreview.lua") then
				return "Simulator resolves the unnamed preview item template's child name via its named ancestor."
			end
			if
				(key == "ProfessionsFrameText" or key == "SkillUpForeverProfessionTabPageText")
				and (source == "SkillUpForever/UI/Route.lua" or source == "SkillUpForever/UI/Gear.lua")
			then
				return "Simulator resolves the unnamed checkbox template's child name via its named ancestor."
			end
		end
		return createdFrame and "New global name for an addon-created widget."
	end
	if target == "SlashCmdList" and key == "SKILLUPFOREVER" then
		return "Register SkillUp's slash command."
	end
	if target == "UISpecialFrames" and writer.file == "SkillUpForever/UI/ShoppingList.lua" then
		return "Register SkillUp's own shopping window for Escape."
	end
	if target:find("ItemButtonUtilRegistry", 1, true) then
		return
	end
	if writer.file == "Blizzard_SharedXMLBase/CallbackRegistry.lua" then
		if registration[writer.line] then
			return registrationReason(target)
		end
		if not dispatch[writer.line] then
			return
		end
		if target == "EventRegistry.executingEvents" or target == "EventRegistry.deferredCallbacks" then
			return notifications[key]
		end
		if
			(
				target == "SettingsCallbackRegistry.executingEvents"
				or target == "SettingsCallbackRegistry.deferredCallbacks"
			) and key == "SkillUpForever_showTracker"
		then
			return "Notify listeners of SkillUp's own tracker setting."
		end
		return
	end
	local site = writer.file .. ":" .. writer.line
	return native[site]
end

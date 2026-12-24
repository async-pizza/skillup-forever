-- luacheck: read globals ActionStatus GetTime ProfessionsFrame SkillUpForeverProfessionTabPage
if ActionStatus then
	ActionStatus:UnregisterAllEvents()
	ActionStatus:Hide()
end
local function find(f, test, d)
	d = d or 0
	if not f or d > 8 or (f.IsForbidden and f:IsForbidden()) then
		return
	end
	for _, c in ipairs({ f:GetChildren() }) do
		if test(c) then
			return c
		end
		local r = find(c, test, d + 1)
		if r then
			return r
		end
	end
end
local function texts(c)
	local t = {}
	if c.GetText then
		local ok, s = pcall(c.GetText, c)
		if ok and type(s) == "string" then
			t[#t + 1] = s
		end
	end
	for _, r in ipairs({ c:GetRegions() }) do
		if r.GetText then
			local ok, s = pcall(r.GetText, r)
			if ok and type(s) == "string" then
				t[#t + 1] = s
			end
		end
	end
	return table.concat(t, "|")
end
local s, sided, clicked = GetTime(), nil, nil
return function()
	if not (ProfessionsFrame and ProfessionsFrame:IsShown()) then
		if GetTime() - s > 40 then
			error("Professions window did not open after typed /cast Cooking")
		end
		return false
	end
	if not sided then
		local side = find(ProfessionsFrame, function(c)
			return c:GetObjectType() == "Button" and c.tooltipText == "SkillUp"
		end)
		if not side then
			error("no SkillUp side tab")
		end
		side:GetScript("OnMouseUp")(side, "LeftButton", true)
		sided = GetTime()
		return false
	end
	if not clicked then
		local tab = SkillUpForeverProfessionTabPage
			and find(SkillUpForeverProfessionTabPage, function(c)
				return c:GetObjectType() == "Button" and texts(c) == "Route"
			end)
		if not tab then
			if
				GetTime() - sided > 3
				and SkillUpForeverProfessionTabPage
				and SkillUpForeverProfessionTabPage:IsShown()
			then
				return GetTime() - sided > 8
			end
			if GetTime() - sided > 10 then
				error("SkillUp page did not show")
			end
			return false
		end
		tab:Click()
		clicked = GetTime()
		return false
	end
	return GetTime() - clicked > 4
end

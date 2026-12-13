-- luacheck: read globals scenario ADDON
-- #1201: known limitation. When SkillUp replaces the recipe list (a sort, the buff filter, or an unlearned recipe), the
-- client selects a recipe while walking SkillUp's rows, which leaves ItemButtonUtil's ItemContextChanged registry slot
-- written as SkillUp's. The first bank visit reads it and leaves the bank frame's callback slots written the same way;
-- the second reads those before it writes BankPanel.bankType. Using a bag item by right-click passes that value to
-- UseContainerItem wherever the player is, so the client refuses it until a /reload.
local Secure = dofile("tests/sim/secure_flows.lua")
local ForeverCore = dofile("tests/forever_core.lua")

local POTION = 2459

local function VisitBank(sim)
	local G = sim.G
	sim.events.fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", G.Enum.PlayerInteractionType.Banker)
	sim:advance(0.1)
	assert(G.BankFrame:IsShown(), "the native bank opened")
	sim:input(function()
		G.HideUIPanel(G.BankFrame)
	end)
	sim:advance(0.1)
	assert(not G.BankFrame:IsShown(), "the native bank closed")
end

local function UsePotion(sim)
	local G = sim.G
	sim:input(G.OpenAllBags)
	sim:advance(0.1)
	local potion
	for _, button in G.ContainerFrameCombinedBags:EnumerateValidItems() do
		if button:GetBagID() == 0 and button:GetID() == 1 then
			potion = button
		end
	end
	assert(potion, "the combined bag shows the potion")
	sim:input(function()
		potion:Click("RightButton")
	end)
	sim:advance(0.1)
end

-- Each case is a fresh login with one bag click, so only the settings and the number of bank visits differ.
for _, case in ipairs({
	{ visits = 2, label = "bag items stay usable after two bank visits with the client's own list" },
	{ db = { sortMode = "cost" }, visits = 1, label = "bag items stay usable after one bank visit with a sorted list" },
	{ db = { sortMode = "cost" }, visits = 2, refused = true, label = "a sorted list" },
	{ db = { buffsOnly = true }, visits = 2, refused = true, label = "the buff filter" },
	{ db = { showUnlearned = true }, visits = 2, refused = true, label = "SkillUp's unlearned recipes" },
	{ unlearned = true, visits = 2, refused = true, label = "an unlearned recipe the client lists" },
}) do
	local label = case.refused and "known limitation: after two bank visits, bag items are blocked by " .. case.label
		or case.label
	scenario(label, { addons = ForeverCore.addons() }, function(sim)
		local G = sim.G
		Secure.prepare(sim)
		local recipes = {}
		for index = 1, 3 do
			recipes[index] = {
				id = index == 1 and 2539 or 99100 + index, -- 2539 makes a buff food, so the buff filter keeps it
				name = "Test Food " .. index,
				category = 1,
				itemID = 2679 + index,
				reagents = { { 2672, 1 } },
				learned = not (case.unlearned and index == 3),
			}
		end
		sim.world.professions = {
			{
				skillLineID = 185,
				name = "Cooking",
				skill = 50,
				max = 75,
				categories = { { id = 1, name = "Food" } },
				recipes = recipes,
			},
		}
		sim.items[POTION] = { name = "Swiftness Potion" }
		-- SkillUp lists a bundled recipe only when the client can name its spell.
		sim.impl["C_Spell.GetSpellName"] = function(spellID)
			return "Spell " .. spellID
		end
		sim.impl["C_TooltipInfo.GetBagItem"] = function(bag, slot)
			local itemID = G.C_Container.GetContainerItemID(bag, slot)
			return itemID and sim.impl["C_TooltipInfo.GetItemByID"](itemID) or nil
		end
		sim.impl["C_Bank.AreAnyBankTypesViewable"] = function()
			return true
		end
		sim.impl["C_Bank.CanViewBank"] = function(bankType)
			return bankType == G.Enum.BankType.Character
		end
		for _, name in ipairs({ "FetchMaxNumBankTabs", "FetchNumPurchasedBankTabs" }) do
			sim.impl["C_Bank." .. name] = function()
				return 1
			end
		end
		sim.impl["C_Bank.FetchPurchasedBankTabData"] = function()
			return {}
		end
		sim.impl["C_Bank.FetchNextPurchasableBankTabData"] = function() end
		-- The live client refuses a tainted use out of combat too (#1201); the shared sim lets it through.
		local uses, refusedBy = 0, nil
		sim.impl["C_Container.UseContainerItem"] = function(bag, slot)
			assert(bag == 0 and slot == 1, "the click uses the potion")
			if sim.taint.current then
				refusedBy = sim.taint.current
				return
			end
			uses = uses + 1
		end
		sim:login({ savedVariables = { SkillUpForeverDB = case.db or {} } })
		sim:putInBag(0, 1, POTION)

		sim:openProfessions(185)
		sim:advance(0.3)
		sim:closeProfessions()
		for _ = 1, case.visits do
			VisitBank(sim)
		end
		UsePotion(sim)
		if case.refused then
			assert(refusedBy == ADDON and uses == 0, "known limitation: the bag click is refused as SkillUp's")
		else
			assert(not refusedBy and uses == 1, "the potion is used")
		end
		sim:expectNoErrors(ADDON)
	end)
end

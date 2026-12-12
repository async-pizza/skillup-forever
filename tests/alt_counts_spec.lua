-- Run from the repository root: luajit tests/alt_counts_spec.lua
-- Alt counts exclude the current character even when WoW: Forever characters have surnames (#1159).
local Client = dofile("tests/client.lua")
local equal = Client.equal

local SILK = 4306
local SHIRT = 3

local c = Client.load({
	saved = {
		routeTargets = { [197] = 60 },
		trackedProfessions = { [197] = true },
	},
	data = {
		Thresholds = { [SHIRT] = { 40, 60, 70, 80 } },
		RecipeData = { [SHIRT] = { skillLine = 197, reagents = { { itemID = SILK, quantity = 1 } } } },
		TrainerFees = {},
		TrainerRanks = {},
		RankBooks = {},
		ProfessionTrainers = {},
		ItemSellPrices = {},
		GatheredBy = {},
		LootedFrom = {},
		VendorPrices = {},
		ScrollDrops = {},
		WorldDrops = {},
	},
})
c.player.name = "Barry"
c.player.surname = "Buckfast"
c.player.realm = "ABC"
c.G.UnitName = function(unit)
	if unit == "player" then
		return c.player.name, c.player.surname
	end
	return c.npc and c.npc.name
end
c.spells[SHIRT] = "Silk Shirt"
c.known[SHIRT] = true
c.items[SILK] = { name = "Silk Cloth" }
c.auction[SILK] = 50
c.professions = { { name = "Tailoring", icon = 1, rank = 50, max = 75, id = 197 } }

local ns = c.ns
local API = c.G.SkillUpForever.API

-- 1. Syndicator.API.GetCurrentCharacter() excludes the current character with surname and realm.
local currentChar = "Barry Buckfast-ABC"
local characters = {
	{ character = "Barry Buckfast", realmNormalized = "ABC", bags = 10, bank = 5, mail = 2 },
	{ character = "Barry Alt", realmNormalized = "ABC", bags = 1, bank = 2, mail = 3 },
	{ character = "Barry Bank", realmNormalized = "ABC", bags = 4, bank = 6, mail = 0 },
	{ character = "Barry Buckfast", realmNormalized = "Other", bags = 2, bank = 0, mail = 0 },
}
c.G.Syndicator = {
	API = {
		IsReady = function()
			return true
		end,
		GetCurrentCharacter = function()
			return currentChar
		end,
		GetInventoryInfoByItemID = function()
			return { characters = characters }
		end,
	},
}

local alts = ns.AltCounts(SILK)
equal(#alts, 3, "current character is excluded while alts and same-name other-realm characters remain")
equal(alts[1].name, "Barry Bank", "largest alt count is first")
equal(alts[1].count, 10, "largest alt sums bags, bank and mail")
equal(alts[2].name, "Barry Alt", "second alt follows")
equal(alts[2].count, 6, "second alt sums bags, bank and mail")
equal(alts[3].name, "Barry Buckfast", "same name on another connected realm is kept")
equal(alts[3].count, 2, "other-realm alt count matches")

-- ShoppingList() surfaces the same exclusion on each reagent row.
local lists = API.ShoppingList(197)
equal(#lists, 1, "tracked profession appears in ShoppingList")
equal(#lists[1].items[1].alt, 3, "ShoppingList alt counts exclude the current character")
equal(lists[1].items[1].alt[1].name, "Barry Bank", "ShoppingList keeps only alt entries")

-- 2. Fallback without GetCurrentCharacter combines first name and surname with CHARACTERNAME_SURNAME_SEPARATOR.
c.G.Syndicator.API.GetCurrentCharacter = nil
c.G.CHARACTERNAME_SURNAME_SEPARATOR = nil
characters = {
	{ character = "Barry Buckfast", realmNormalized = "ABC", bags = 10, bank = 5, mail = 0 },
	{ character = "Barry Alt", realmNormalized = "ABC", bags = 2, bank = 1, mail = 0 },
}
alts = ns.AltCounts(SILK)
equal(#alts, 1, "fallback without GetCurrentCharacter excludes current character with default space separator")
equal(alts[1].name, "Barry Alt", "only alt remains under fallback")
equal(alts[1].count, 3, "alt count preserved under fallback")

-- Custom CHARACTERNAME_SURNAME_SEPARATOR is respected when present.
c.G.CHARACTERNAME_SURNAME_SEPARATOR = "-"
characters = {
	{ character = "Barry-Buckfast", realmNormalized = "ABC", bags = 9, bank = 0, mail = 0 },
	{ character = "Barry Alt", realmNormalized = "ABC", bags = 4, bank = 0, mail = 0 },
}
alts = ns.AltCounts(SILK)
equal(#alts, 1, "fallback respects CHARACTERNAME_SURNAME_SEPARATOR")
equal(alts[1].name, "Barry Alt", "alt remains with custom separator")
c.G.CHARACTERNAME_SURNAME_SEPARATOR = nil

-- 3. Empty realm ("") works with GetCurrentCharacter (both "First Last-" and "First Last") and under fallback.
c.player.realm = ""
characters = {
	{ character = "Barry Buckfast", realmNormalized = "", bags = 8, bank = 0, mail = 0 },
	{ character = "Barry Alt", realmNormalized = "", bags = 5, bank = 0, mail = 0 },
}
c.G.Syndicator.API.GetCurrentCharacter = function()
	return "Barry Buckfast-"
end
alts = ns.AltCounts(SILK)
equal(#alts, 1, "empty realm with trailing hyphen in GetCurrentCharacter excludes current character")
equal(alts[1].name, "Barry Alt", "alt remains for empty realm with trailing hyphen")

c.G.Syndicator.API.GetCurrentCharacter = function()
	return "Barry Buckfast"
end
alts = ns.AltCounts(SILK)
equal(#alts, 1, "empty realm without trailing hyphen in GetCurrentCharacter excludes current character")
equal(alts[1].name, "Barry Alt", "alt remains for empty realm without trailing hyphen")

c.G.Syndicator.API.GetCurrentCharacter = nil
alts = ns.AltCounts(SILK)
equal(#alts, 1, "empty realm fallback excludes current character with surname")
equal(alts[1].name, "Barry Alt", "alt remains under empty realm fallback")

print("alt_counts_spec: ok")

---@meta

-- Optional addons own these APIs; callers test availability before using them.
---@class SkillUpAuctionatorAPI
---@field GetAuctionPriceByItemID fun(caller: string, itemID: integer): number?
---@field GetDisenchantPriceByItemID? fun(caller: string, itemID: integer): number?
---@field GetAuctionAgeByItemID fun(caller: string, itemID: integer): number?
---@field RegisterForDBUpdate? fun(caller: string, callback: fun())
---@field CreateShoppingList fun(caller: string, name: string, searches: string[])
---@field DeleteShoppingList? fun(caller: string, name: string)
-- A list's search strings in its own order; it raises for a name no list has, so a caller reads a gone list from
-- the error.
---@field GetShoppingListItems? fun(caller: string, name: string): string[]
---@field ConvertToSearchString fun(caller: string, search: {searchString: string, isExact: boolean, quantity: number}): string
---@field MultiSearchAdvanced? fun(caller: string, searches: {searchString: string, isExact: boolean, quantity: number}[])
---@field MultiSearchExact? fun(caller: string, names: string[])
---@class SkillUpAuctionatorScanEvents
---@field ScanStart string
---@field ScanComplete string
---@field ScanFailed string

-- Auctionator's own shopping list, as its edit button renames it.
---@class SkillUpAuctionatorList
---@field Rename fun(self: SkillUpAuctionatorList, name: string)

---@class SkillUpAuctionatorListManager
---@field GetByName fun(self: SkillUpAuctionatorListManager, name: string): SkillUpAuctionatorList?
---@field Sort fun(self: SkillUpAuctionatorListManager)

---@class SkillUpAuctionatorEventBus
---@field Register fun(self: SkillUpAuctionatorEventBus, listener: {ReceiveEvent: fun(self: table, event: string)}, events: string[])

-- Config is Auctionator's own settings table, which has no public API contract.
---@class SkillUpAuctionator
---@field API {v1: SkillUpAuctionatorAPI}
---@field Config? {Options: {AUTO_LIST_SEARCH: string}, Get: fun(name: string): any}
---@field EventBus? SkillUpAuctionatorEventBus
---@field FullScan? {Events: SkillUpAuctionatorScanEvents}
---@field IncrementalScan? {Events: SkillUpAuctionatorScanEvents}
---@field Shopping? {ListManager: SkillUpAuctionatorListManager?}

---@type SkillUpAuctionator?
Auctionator = nil

-- Auctionator appends this localized name when it creates a temporary MultiSearch list.
---@type string?
AUCTIONATOR_L_TEMPORARY_LOWER_CASE = nil

-- Read-only active scan state from Auctionator's modern auction house frames.
---@type {inProgress: boolean?}?
AuctionatorFullScanFrame = nil
---@type {doingFullScan: boolean?}?
AuctionatorIncrementalScanFrame = nil
---@type {searchRunning: boolean?}?
AuctionatorShoppingFrame = nil

-- TradeSkillMaster's public API: the price is in copper, nil with a message when it has none.
---@class SkillUpTSMAPI
---@field GetCustomPriceValue fun(customPrice: string, itemString: string): number?, string?
---@type SkillUpTSMAPI?
TSM_API = nil

---@class SkillUpInventoryCharacter
---@field character string
---@field realmNormalized string
---@field bags number
---@field bank number
---@field mail number
---@class SkillUpSyndicatorAPI
---@field IsReady fun(): boolean
---@field GetCurrentCharacter? fun(): string?
---@field GetInventoryInfoByItemID fun(itemID: integer, sameConnectedRealm: boolean, sameFaction: boolean): {characters: SkillUpInventoryCharacter[]}?
---@type {API: SkillUpSyndicatorAPI}?
Syndicator = nil

-- Shortest Path Forever's public API (version 1): uiMapID and 0-1 coordinates.
-- Navigate returns false in combat, with journeys off, without a player position
-- or on bad input; Estimate's travel seconds are nil with the reason.
---@class SkillUpShortestPathAPI
---@field version integer
---@field Navigate? fun(owner: string, map: integer, x: number, y: number, title?: string): boolean
---@field NavigateRoute? fun(owner: string, stops: {map: integer, x: number, y: number, title?: string, kind?: string}[]): boolean
---@field Estimate? fun(fromMap: integer, fromX: number, fromY: number, toMap: integer, toX: number, toY: number): seconds: number?, reason: ("combat"|"invalid"|"unreachable")?
---@type {API: SkillUpShortestPathAPI?}?
ShortestPathForever = nil

---@class SkillUpTomTom
---@field AddWaypoint fun(self: SkillUpTomTom, mapID: integer, x: number, y: number, options: {title: string, from: string})
---@type SkillUpTomTom?
TomTom = nil

-- QuestieDB's public tables (contract 6), as Integrations/Questie.lua reads them.
---@class SkillUpQuestieEntity
---@field GetAll fun(id: integer, fields: string[]): any[]?
---@field GetAllIds fun(): integer[]
---@class SkillUpQuestieDB
---@field Meta table<string, table<string, table<string, integer>>>
---@field Support {Get: fun(name: string): table?}
---@field Item SkillUpQuestieEntity
---@field Npc SkillUpQuestieEntity
---@field Quest SkillUpQuestieEntity
-- The old global, read only from a QuestieDB that predates GetLibQuestieDB.
---@type SkillUpQuestieDB?
LibQuestieDB = nil
---@type (fun(contract: integer, addonName: string): SkillUpQuestieDB?)?
GetLibQuestieDB = nil

---@class SkillUpQuestieZones
---@field area table<integer, integer>
---@field areaOverride table<integer, integer>
---@field parent table<integer, integer>
---@field parentOverride table<integer, integer>

---@type {API: {RegisterOnReady: fun(callback: fun())?}?}?
Questie = nil

-- AtlasLoot's public data modules.
---@class SkillUpAtlasLootRecipes
---@field GetRecipeForSpell fun(spellID: integer): integer?
---@field GetRecipeData fun(itemID: integer): number[]?
---@class SkillUpAtlasLootDroprate
---@field GetData fun(self: SkillUpAtlasLootDroprate, npcID: integer, itemID: integer): number?
---@type {Data: {Recipe: SkillUpAtlasLootRecipes?, Droprate: SkillUpAtlasLootDroprate?}?}?
AtlasLoot = nil

---@class SkillUpAHDB
---@field LastPrice fun(self: SkillUpAHDB, itemID: integer, house: string): number[]?
---@field ViewHouse fun(self: SkillUpAHDB): string
---@field Listen? fun(self: SkillUpAHDB, event: string, callback: fun())
---@type SkillUpAHDB?
AuctionDB = nil

---@type {AuctionPrice: fun(itemID: integer): number?, number?}?
NaowhForever = nil

-- Forever Ledger's read-only API over its own auction scans, in copper with times from time(). An item it never
-- scanned answers nothing; one it scanned with none listed has no price and a count of 0.
---@class SkillUpForeverLedgerListing
---@field price number
---@field count integer

---@alias SkillUpForeverLedgerWindow 'week'|'month'|'3months'|'6months'|'year'|'all'

---@class SkillUpForeverLedgerAPI
---@field version integer
---@field GetPrice fun(itemID: integer): typical: number?, cheapest: number?, listed: integer?, scannedAt: number?
---@field GetListings fun(itemID: integer): listings: SkillUpForeverLedgerListing[]?, listed: integer?, scannedAt: number?
---@field GetCost fun(itemID: integer, quantity: integer): copper: number?, priced: integer?, scannedAt: number?
---@field GetUsualPrice fun(itemID: integer, window?: SkillUpForeverLedgerWindow): copper: number?, days: integer?
---@field GetLastFullScan fun(): number?
---@type SkillUpForeverLedgerAPI?
ForeverLedgerAPI = nil

-- Gathering Guide's public hand-off API (cjber/gathering-guide-forever).
---@class GatheringGuideForeverAPI
---@field version integer
---@field Farm fun(items: table<string, integer>): changed: integer|false, unknown: string[]|string
---@field Rank fun(profession: string, targetSkill: integer): opened: boolean, reason: string?
---@type {API: GatheringGuideForeverAPI?}?
GatheringGuideForever = nil

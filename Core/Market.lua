---@type string, SkillUpNamespace
local _, ns = ...

if ns.broken then
	return
end

---@class SkillUpMarket
local Market = {}

-- Use whole percents in the stock Settings slider and fractions in the calculation.
---@type table<string, number[]>
Market.options = {
	minRegionSaleRate = { 0, 100 },
	minRegionDailySold = { 0, 1000 },
	maxMarketDays = { 1, 30 },
	marketShare = { 0, 100 },
	marketCommission = { 0, 100 },
}

function Market.Enabled()
	return ns.db and ns.db.marketLiquidity == true and ns.db.craftValue ~= "none"
end

---@param recipeID integer
---@return SkillUpMarketQuote?
function Market.Quote(recipeID)
	if not Market.Enabled() then
		return nil
	end
	local output = ns.RecipeOutput(recipeID)
	if not output or output.quantity <= 0 then
		return nil
	end
	local db = ns.db
	local data = ns.MarketData(output.itemID)
	local missing = data.rate == nil or data.daily == nil
	local low = (data.rate ~= nil and (data.rate == 0 or data.rate < db.minRegionSaleRate / 100))
		or (data.daily ~= nil and (data.daily == 0 or data.daily < db.minRegionDailySold))
	local cap
	if low or (missing and db.ignoreUnknownSales) then
		cap = 0
	elseif db.limitMarketBatch and data.daily ~= nil then
		cap = math.floor(data.daily * db.marketShare / 100 * db.maxMarketDays)
	end

	local auction
	if data.tradeable then
		-- TSM's regional average mixes reported sales and purchases. Use that figure as reported;
		-- listing and material prices are gross and take the configured commission once.
		auction = db.craftValue == "sale" and data.sale or nil
		if db.craftValue ~= "sale" and data.listing then
			auction = data.listing * (1 - db.marketCommission / 100)
		end
	end
	local vendor = db.marketVendor and data.vendor or nil
	local disenchant = db.marketDisenchant and data.destroy and data.destroy * (1 - db.marketCommission / 100) or nil
	local fallback = math.max(vendor or 0, disenchant or 0)
	return {
		itemID = output.itemID,
		quantity = output.quantity,
		status = low and "low" or missing and "unknown" or (cap == 0 and "low" or "eligible"),
		cap = cap,
		auction = auction,
		vendor = vendor,
		disenchant = disenchant,
		fallback = fallback,
		premium = math.max(0, (auction or 0) - fallback),
	}
end

---@param quote SkillUpMarketQuote
---@param quantity number
---@param already number Quantity already emitted by earlier steps.
---@return number
local function AuctionUnits(quote, quantity, already)
	if quote.premium == 0 then
		return 0
	end
	return quote.cap and math.min(quantity, math.max(0, quote.cap - already)) or quantity
end

---@param quote SkillUpMarketQuote
---@param quantity number
---@param already number
---@return number
function Market.Revenue(quote, quantity, already)
	return quote.fallback * quantity + quote.premium * AuctionUnits(quote, quantity, already)
end

---@param stock table<integer, SkillUpProduced[]>
---@param itemID integer
---@param units number
---@return SkillUpProduced
function Market.Produce(stock, itemID, units)
	local batch = { remaining = units }
	local batches = stock[itemID] or {}
	stock[itemID] = batches
	batches[#batches + 1] = batch
	return batch
end

---@param stock table<integer, SkillUpProduced[]>
---@param itemID integer
---@param units number
---@return number Units the route still needs after drawing from earlier steps.
function Market.Consume(stock, itemID, units)
	local batches = stock[itemID]
	if batches then
		for _, batch in ipairs(batches) do
			local take = math.min(batch.remaining, units)
			batch.remaining = batch.remaining - take
			units = units - take
			if units == 0 then
				break
			end
		end
	end
	return units
end

---@param quote SkillUpMarketQuote
---@param quantity number
---@param offered table<integer, number>
---@return SkillUpRealization
function Market.Allocate(quote, quantity, offered)
	local already = offered[quote.itemID] or 0
	local auction = AuctionUnits(quote, quantity, already)
	local left = quantity - auction
	offered[quote.itemID] = already + auction
	local vendor = quote.fallback > 0 and (quote.vendor or 0) >= quote.fallback and left or 0
	local disenchant = quote.fallback > 0 and vendor == 0 and left or 0
	local auctionRevenue = auction * (quote.auction or 0)
	local vendorRevenue = vendor * (quote.vendor or 0)
	local disenchantRevenue = disenchant * (quote.disenchant or 0)
	return {
		auction = auction,
		vendor = vendor,
		disenchant = disenchant,
		auctionRevenue = auctionRevenue,
		vendorRevenue = vendorRevenue,
		disenchantRevenue = disenchantRevenue,
		total = auctionRevenue + vendorRevenue + disenchantRevenue,
		limited = left > 0 and ((quote.premium > 0 and quote.cap ~= nil) or quote.status ~= "eligible"),
	}
end

ns.Market = Market

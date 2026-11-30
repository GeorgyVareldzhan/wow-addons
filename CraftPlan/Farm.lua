-- CraftPlan — "Фарм": counter of what was looted since the goal was set (prospecting / milling / disenchanting
-- loot is not counted), the gold goal (for sale: ore over its goals, everything else in full), prices (Auctionator), the pace from MapPlus trips and the value of
-- prospecting the farmed ore. The farm stack itself and its editing are in Calc.lua, the tile in UI/Plan.lua
local CP = CraftPlan

----------------------------------------------------------------------------------------------
-- Prices: Auctionator, sold the way MapPlus counts it (saronite — as bars, crystallized — as eternals)
local CONV = {
	[36912] = { 36913, 0.5 }, -- saronite ore -> bar
	[37700] = { 35623, 0.1 }, [37701] = { 35624, 0.1 }, [37702] = { 36860, 0.1 }, -- air, earth, fire
	[37703] = { 35627, 0.1 }, [37704] = { 35625, 0.1 }, [37705] = { 35622, 0.1 }, -- shadow, life, water
}
local function AuctionPrice(id)
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if not (api and api.GetAuctionPriceByItemID) then return nil end
	local ok, v = pcall(api.GetAuctionPriceByItemID, "CraftPlan", id)
	return ok and v or nil
end
-- copper for one piece; nil — no price
function CP.Price(id)
	local cv = CONV[id]
	local p = AuctionPrice(cv and cv[1] or id)
	return p and p * (cv and cv[2] or 1) or nil
end
function CP.GoldText(copper) return string.format("%dз", math.floor((copper or 0) / 10000 + 0.5)) end

----------------------------------------------------------------------------------------------
-- Prospecting n ore: expected gems (pct per prospect of 5 ore × average pieces) and their value
function CP.ProspectValue(ore, n)
	local data = CraftPlan_ProspectData and CraftPlan_ProspectData[ore]
	if not data or n < 5 then return nil end
	local times = math.floor(n / 5)
	local sum, any, gems = 0, false, {}
	for _, g in ipairs(data) do
		local cnt = times * g[2] / 100 * (g[5] or 1)
		local p = CP.Price(g[1])
		if p then sum, any = sum + cnt * p, true end
		gems[#gems + 1] = { id = g[1], n = cnt, value = p and cnt * p }
	end
	table.sort(gems, function(a, b) return (a.value or 0) > (b.value or 0) end)
	return any and sum or nil, gems, times
end

----------------------------------------------------------------------------------------------
-- Pace from the latest MapPlus trips (MapPlusDB.trips: items by name, veins, moving seconds)
local MIN_MOVING, LAST = 120, 15
local function Trips(ok)
	local list = MapPlusDB and MapPlusDB.trips
	local out = {}
	if type(list) ~= "table" then return out end
	local order = {}
	for _, t in ipairs(list) do if (t.moving or 0) >= MIN_MOVING and (t.veins or 0) > 0 and ok(t) then order[#order + 1] = t end end
	table.sort(order, function(a, b) return (a.start or 0) > (b.start or 0) end)
	for i = 1, math.min(LAST, #order) do out[i] = order[i] end
	return out
end
-- left pieces of item id -> veins, seconds of flight (nil when there is no history; veins then by vein chances)
function CP.FarmEta(id, left)
	if left <= 0 then return 0, 0 end
	local name = CP.ItemName(id)
	local got, veins, mv = 0, 0, 0
	for _, t in ipairs(Trips(function(t) return t.items and (t.items[name] or 0) > 0 end)) do
		got, veins, mv = got + t.items[name], veins + t.veins, mv + t.moving
	end
	if got <= 0 then return CP.VeinsFor and CP.VeinsFor(id, left), nil end
	return math.ceil(left / (got / veins)), left / (got / mv)
end
-- left copper -> veins, seconds (value of the trips by the current prices, MapPlusValue)
function CP.FarmGoldEta(left)
	if left <= 0 then return 0, 0 end
	if not MapPlusValue then return nil end
	local val, veins, mv = 0, 0, 0
	for _, t in ipairs(Trips(function(t) return t.items ~= nil end)) do
		local v = MapPlusValue(t.items)
		if v and v > 0 then val, veins, mv = val + v, veins + t.veins, mv + t.moving end
	end
	if val <= 0 then return nil end
	return math.ceil(left / (val / veins)), left / (val / mv)
end
function CP.EtaText(veins, sec)
	if not veins then return "" end
	local s = "~" .. veins .. " жил"
	if sec and sec > 0 then s = s .. string.format(", %d:%02d", math.floor(sec / 3600), math.floor(sec / 60) % 60) end
	return s
end

----------------------------------------------------------------------------------------------
-- Loot counter. "Ваша добыча: [x]" / "...x3"; loot right after prospecting, milling or disenchanting is not farmed
local function Pattern(fmt)
	if not fmt then return nil end
	fmt = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
	fmt = fmt:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
	return "^" .. fmt .. "$"
end
local P_MULTI, P_ONE = Pattern(LOOT_ITEM_SELF_MULTIPLE), Pattern(LOOT_ITEM_SELF)
local NOT_FARM = {}
for _, sid in ipairs({ 31252, 51005, 13262 }) do -- prospecting, milling, disenchanting
	local name = GetSpellInfo(sid)
	if name then NOT_FARM[name] = true end
end
local lastCast, lastAt = nil, 0

-- live farm and its edit snapshot (Cancel must not lose what was looted meanwhile)
local function FarmTables()
	local out = {}
	local st = CP.FarmStack()
	if st then out[#out + 1] = st end
	if CP.snap and CP.snap.farm then out[#out + 1] = CP.snap end
	return out
end
local function Count(id, n)
	if lastCast and GetTime() - lastAt < 4 then return end
	local changed
	for _, st in ipairs(FarmTables()) do
		if not st.off then
			-- ore with goals: it fills them first, only the surplus over all of them goes to the gold goal
			local sale = n
			local need = st.add[id]
			if need then
				st.got = st.got or {}
				local before = st.got[id] or 0
				st.got[id] = before + n
				sale = math.max(0, before + n - need) - math.max(0, before - need)
				changed = true
			end
			if st.gold and sale > 0 then
				local p = CP.Price(id)
				if p then st.goldGot = (st.goldGot or 0) + p * sale; changed = true end
			end
		end
	end
	if changed then CP.Changed() end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("CHAT_MSG_LOOT")
ev:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
ev:SetScript("OnEvent", function(_, e, a1, a2)
	if e == "UNIT_SPELLCAST_SUCCEEDED" then
		if a1 == "player" then
			if NOT_FARM[a2] then lastCast, lastAt = a2, GetTime() else lastCast = nil end
		end
		return
	end
	local link, n = nil, 1
	if P_MULTI then link, n = a1:match(P_MULTI) end
	if not link and P_ONE then link = a1:match(P_ONE); n = 1 end
	local id = link and tonumber(link:match("item:(%d+)"))
	if id then Count(id, tonumber(n) or 1) end
end)

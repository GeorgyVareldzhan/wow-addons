-- CraftPlan — окно «Поездки» справа от главного (на месте «Все рецепты», одно из двух): журнал
-- поездок за рудой из MapPlus (MapPlusDB.trips). Сверху список по дате (новые первыми): сессия — строка
-- с итогом и под ней её круги; снизу выбранная: время, жилы, руда, выручка, в час, все предметы из жил.
-- Круги до появления сессий: подряд по одному маршруту с перерывом до GAP — тоже сессия. Без MapPlus кнопки нет.
local CP = CraftPlan
local W = CP.W

local PW = 440
local ROWH = 18
local NROWS = 20   -- строк списка
local NITEMS = 10  -- строк предметов
local GAP = 300    -- секунд между кругами старых поездок, чтобы считать их одной сессией

local f = CreateFrame("Frame", "CraftPlanTrips", CP.win)
f:SetWidth(PW)
f:SetPoint("TOPLEFT", CP.win, "TOPRIGHT", -4, 0)
f:SetPoint("BOTTOMLEFT", CP.win, "BOTTOMRIGHT", -4, 0)
W.Backdrop(f)
f:EnableMouse(true)
f:Hide()

local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -18)
title:SetText("Поездки")
local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)

local function Trips()
	local t = MapPlusDB and MapPlusDB.trips
	return type(t) == "table" and t or {}
end

local function HMS(sec)
	sec = math.floor(sec or 0)
	return string.format("%d:%02d:%02d", math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60)
end

local function PerHour(t)
	if (t.moving or 0) < 60 then return nil end
	return math.floor((t.ore or 0) * 3600 / t.moving + 0.5)
end

-- жил в час (по времени в движении); меньше минуты — нет
local function VeinsPerHour(t)
	if (t.moving or 0) < 60 then return nil end
	return math.floor((t.veins or 0) * 3600 / t.moving + 0.5)
end

-- выручка по текущим ценам (MapPlus/Auctionator), иначе — записанная в конце круга
local function Value(t)
	local v = MapPlusValue and MapPlusValue(t.items)
	return v or t.value
end

local function Gold(copper) return string.format("%dз", math.floor(copper / 10000 + 0.5)) end

-- сессия из кругов: суммы и предметы
local function Session(key, laps)
	local s = { id = "S" .. key, laps = laps, start = laps[1].start, finish = 0, zone = laps[1].zone,
		route = laps[1].route, veins = 0, ore = 0, moving = 0, items = {}, value = 0 }
	for _, t in ipairs(laps) do
		s.finish = math.max(s.finish, t.finish or 0)
		s.veins, s.ore, s.moving = s.veins + (t.veins or 0), s.ore + (t.ore or 0), s.moving + (t.moving or 0)
		for n, c in pairs(t.items or {}) do s.items[n] = (s.items[n] or 0) + c end
		s.value = s.value + (Value(t) or 0)
	end
	if s.value == 0 then s.value = nil end
	return s
end

-- строки списка: { obj = поездка или сессия, lap = номер круга в сессии }; по дате, новые первыми
local function Sorted()
	local src, asc = Trips(), {}
	for i = 1, #src do asc[i] = src[i] end
	table.sort(asc, function(a, b) return (a.start or 0) < (b.start or 0) end)
	local groups, order, keyOf, prev = {}, {}, {}, nil
	for _, t in ipairs(asc) do
		local key = t.session
		if not key then
			if t.route and prev and not prev.session and prev.route == t.route and prev.zone == t.zone
				and (t.start or 0) - (prev.finish or 0) <= GAP then
				key = keyOf[prev]
			else
				key = (t.route and "r" or "t") .. (t.start or 0)
			end
		end
		keyOf[t] = key
		local g = groups[key]
		if not g then g = { key = key, laps = {} }; groups[key] = g; order[#order + 1] = g end
		g.laps[#g.laps + 1] = t
		if t.route then prev = t end -- поездка без маршрута между кругами цепочку не рвёт
	end
	table.sort(order, function(a, b) return (a.laps[1].start or 0) > (b.laps[1].start or 0) end)
	local list = {}
	for _, g in ipairs(order) do
		if #g.laps > 1 or g.laps[1].session then
			list[#list + 1] = { obj = Session(g.key, g.laps) }
			for n, t in ipairs(g.laps) do list[#list + 1] = { obj = t, lap = n } end
		else
			list[#list + 1] = { obj = g.laps[1] }
		end
	end
	return list
end

local sel -- выбранная: поездка (таблица из журнала) или id сессии
local shown -- то, что сейчас выбрано и показано снизу (поездка или сессия)
local Refresh

----------------------------------------------------------------------------------------------
-- список
local sc = CreateFrame("ScrollFrame", "CraftPlanTripsScroll", f, "FauxScrollFrameTemplate")
sc:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -46)
sc:SetWidth(PW - 52)
sc:SetHeight(NROWS * ROWH)
sc:SetScript("OnVerticalScroll", function(self, offset) FauxScrollFrame_OnVerticalScroll(self, offset, ROWH, function() Refresh() end) end)

local rows = {}
for i = 1, NROWS do
	local r = CreateFrame("Button", nil, f)
	r:SetHeight(ROWH)
	r:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, -(i - 1) * ROWH)
	r:SetPoint("RIGHT", sc, "RIGHT", 0, 0)
	r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	r.sel = r:CreateTexture(nil, "BACKGROUND")
	r.sel:SetAllPoints(r)
	r.sel:SetTexture(W.WHITE)
	r.sel:SetVertexColor(1, 0.82, 0, 0.15)
	r.left = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.left:SetPoint("LEFT", r, "LEFT", 4, 0)
	r.left:SetJustifyH("LEFT")
	r.right = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.right:SetPoint("RIGHT", r, "RIGHT", -4, 0)
	r.right:SetJustifyH("RIGHT")
	r.left:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
	r:SetScript("OnClick", function(self) sel = self.trip.id or self.trip; Refresh() end)
	r:SetScript("OnEnter", function(self)
		local t = self.trip
		if not (t and t.route) then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(t.route)
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	rows[i] = r
end

----------------------------------------------------------------------------------------------
-- выбранная поездка
local head = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
head:SetPoint("TOPLEFT", sc, "BOTTOMLEFT", 2, -14)
head:SetPoint("RIGHT", f, "RIGHT", -20, 0)
head:SetJustifyH("LEFT")
local sum = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
sum:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6)
sum:SetPoint("RIGHT", f, "RIGHT", -20, 0)
sum:SetJustifyH("LEFT")

local items = {}
for i = 1, NITEMS do
	local r = CreateFrame("Frame", nil, f)
	r:SetHeight(16)
	r:SetPoint("TOPLEFT", sum, "BOTTOMLEFT", 0, -8 - (i - 1) * 17)
	r:SetPoint("RIGHT", f, "RIGHT", -20, 0)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetWidth(16)
	r.icon:SetHeight(16)
	r.icon:SetPoint("LEFT", r, "LEFT", 0, 0)
	r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
	r.name:SetJustifyH("LEFT")
	r.n = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.n:SetPoint("RIGHT", r, "RIGHT", 0, 0)
	items[i] = r
end
local empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
empty:SetPoint("TOPLEFT", sc, "TOPLEFT", 4, -4)
empty:SetText("Поездок пока нет")

Refresh = function()
	if not f:IsShown() then return end
	local list = Sorted()
	local n = #list
	FauxScrollFrame_Update(sc, n, NROWS, ROWH)
	local off = FauxScrollFrame_GetOffset(sc)
	local cur
	for i = 1, n do
		local o = list[i].obj
		if o == sel or (o.id and o.id == sel) then cur = o end
	end
	if not cur and list[1] then cur = list[1].obj; sel = cur.id or cur end
	for i = 1, NROWS do
		local r = rows[i]
		local e = list[off + i]
		if e then
			local t = e.obj
			r.trip = t
			if t.laps then
				r.left:SetText(string.format("|cffffd100Сессия %s - %s, кругов %d|r", date("%d.%m %H:%M", t.start or 0),
					date("%H:%M", t.finish or 0), #t.laps))
			elseif e.lap then
				r.left:SetText(string.format("     Круг %d  %s - %s", e.lap, date("%H:%M", t.start or 0), date("%H:%M", t.finish or 0)))
			else
				r.left:SetText(string.format("%s - %s  %s", date("%d.%m %H:%M", t.start or 0), date("%H:%M", t.finish or 0), t.zone or "?"))
			end
			local v = t.laps and t.value or Value(t)
			r.right:SetText(string.format("%d жил, %d руды%s", t.veins or 0, t.ore or 0, v and (", " .. Gold(v)) or ""))
			if t == cur then r.sel:Show() else r.sel:Hide() end
			r:Show()
		else
			r.trip = nil
			r:Hide()
		end
	end
	if n == 0 then empty:Show() else empty:Hide() end
	shown = cur
	local t = cur
	if not t then
		head:SetText("")
		sum:SetText("")
		for i = 1, NITEMS do items[i]:Hide() end
		return
	end
	head:SetText((t.laps and "Сессия: " or "") .. (t.zone or "?") .. (t.route and (": " .. t.route) or ""))
	local ph = PerHour(t)
	local v = t.laps and t.value or Value(t)
	sum:SetText(string.format("%s - %s, всего %s, в движении %s%s\nЖил %d, руды %d%s%s",
		date("%d.%m %H:%M", t.start or 0), date("%H:%M", t.finish or 0),
		HMS((t.finish or 0) - (t.start or 0)), HMS(t.moving), t.laps and (", кругов " .. #t.laps) or "",
		t.veins or 0, t.ore or 0, v and (", выручка " .. Gold(v)) or "",
		ph and (string.format("\nВ час: жил %d, руды %d%s", VeinsPerHour(t), ph,
			v and (", выручка " .. Gold(v * 3600 / t.moving)) or "")) or "")
		.. (t.pts and string.format("\nТочек %d из %d (%d%%), жила на месте %d из %d (%d%%)", t.prog or t.passed or 0, t.pts,
			math.floor((t.prog or t.passed or 0) * 100 / t.pts), t.found or 0, t.passed or 0,
			(t.passed or 0) > 0 and math.floor((t.found or 0) * 100 / t.passed) or 0) or ""))
	local its = {}
	for name, cnt in pairs(t.items or {}) do its[#its + 1] = { name, cnt } end
	table.sort(its, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
	for i = 1, NITEMS do
		local r, it = items[i], its[i]
		if it and i == NITEMS and #its > NITEMS then
			r.icon:SetTexture(nil)
			r.name:SetText(string.format("и ещё %d", #its - NITEMS + 1))
			r.n:SetText("")
			r:Show()
		elseif it then
			local _, link, _, _, _, _, _, _, _, tex = GetItemInfo(it[1])
			r.icon:SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
			r.name:SetText(link or it[1])
			r.n:SetText(it[2])
			r:Show()
		else
			r:Hide()
		end
	end
end

----------------------------------------------------------------------------------------------
-- удаление выбранной поездки или сессии (все её круги и её итог в MapPlusDB.sessions)
local function Remove(o)
	local list = Trips()
	local drop = {}
	for _, t in ipairs(o.laps or { o }) do drop[t] = true end
	for i = #list, 1, -1 do if drop[list[i]] then table.remove(list, i) end end
	local key = o.laps and o.laps[1].session
	local ss = key and MapPlusDB and MapPlusDB.sessions
	if ss then for i = #ss, 1, -1 do if ss[i].start == key then table.remove(ss, i) end end end
	sel = nil
	Refresh()
end

StaticPopupDialogs["CRAFTPLAN_TRIP_DELETE"] = {
	text = "Удалить %s?", button1 = YES, button2 = NO, timeout = 0, whileDead = 1, hideOnEscape = 1,
	OnAccept = function(self, o) Remove(o or self.data) end,
}

local del = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
del:SetText("Удалить")
del:SetWidth(80)
del:SetHeight(22)
del:SetPoint("RIGHT", close, "LEFT", -4, 0)
del:SetScript("OnClick", function()
	local o = shown
	if not o then return end
	local what = o.laps and string.format("сессию %s (кругов %d)", date("%d.%m %H:%M", o.start or 0), #o.laps)
		or string.format("поездку %s", date("%d.%m %H:%M", o.start or 0))
	local dlg = StaticPopup_Show("CRAFTPLAN_TRIP_DELETE", what)
	if dlg then dlg.data = o end
end)

-- пока окно открыто — текущая поездка идёт, раз в 2 с перерисовать
local acc = 0
f:SetScript("OnUpdate", function(_, el)
	acc = acc + el
	if acc >= 2 then acc = 0; Refresh() end
end)

----------------------------------------------------------------------------------------------
-- кнопка в заголовке, слева от «Все рецепты»; окно — одно из двух справа
local btn = CreateFrame("Button", nil, CP.win, "UIPanelButtonTemplate")
btn:SetText("Поездки")
btn:SetWidth(80)
btn:SetHeight(22)
btn:SetPoint("RIGHT", CP.recipesBtn, "LEFT", -4, 0)

local function Toggle(on)
	if on == nil then on = not f:IsShown() end
	if on then
		if CP.ToggleRecipes then CP.ToggleRecipes(false) end
		f:Show()
		btn:LockHighlight()
		Refresh()
	else
		f:Hide()
		btn:UnlockHighlight()
	end
end
btn:SetScript("OnClick", function() Toggle() end)
close:SetScript("OnClick", function() Toggle(false) end)
hooksecurefunc(CP, "ToggleRecipes", function(on)
	if on ~= false and f:IsShown() then Toggle(false) end
end)

-- кнопка — только если журнал MapPlus есть
CP.win:HookScript("OnShow", function()
	if MapPlusDB or IsAddOnLoaded("MapPlus") then btn:Show() else btn:Hide(); Toggle(false) end
end)

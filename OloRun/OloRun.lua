-- OloRun: стрелка TomTom по кругу за саронитом в Озере Ледяных Оков и небольшая статистика.
-- Ничего не сохраняет. /olo — показать/скрыть окно.

local PTS = "14.01,43.34;23.01,45.24;30.18,40.69;29.70,17.50;35.18,13.52;35.77,12.55;38.80,18.50;46.63,35.13;53.54,31.25;58.54,16.95;61.90,17.30;71.99,21.26;72.40,27.50;82.63,41.89;83.68,43.33;84.03,45.35;74.40,44.83;72.46,41.54;72.78,49.68;73.35,56.94;75.85,58.45;79.18,57.19;77.98,67.23;79.10,68.30;79.10,67.20;79.10,66.40;84.80,65.10;86.99,67.99;86.12,76.01;79.27,78.36;79.26,81.01;77.39,88.11;58.65,85.80;58.73,84.07;68.20,72.69;63.84,69.27;65.01,53.87;60.67,57.79;56.61,54.79;50.22,58.31;50.01,49.57;39.69,45.82;36.05,49.54;28.00,62.01;21.95,68.19;20.80,58.40;6.08,66.14"
local MAPFILE = "LakeWintergrasp"
local ARRIVE = 30 -- ярдов: долетели — стрелка на следующую точку
local ORE = { [36912] = "sar", [36910] = "tit" } -- саронитовая, титановая руда

local route = {}
for x, y in PTS:gmatch("([%d.]+),([%d.]+)") do route[#route + 1] = { tonumber(x) / 100, tonumber(y) / 100 } end
local N = #route

local run -- { idx, steps, lap, lapStart, uid }
local st = { start = nil, time = 0, laps = 0, last = nil, best = nil, veins = 0, sar = 0, tit = 0 }

local function Msg(s) DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffOloRun:|r " .. s) end

local function Astro()
	local ok, A = pcall(DongleStub, "Astrolabe-0.4-Sirus")
	if ok then return A end
end

local function CZ()
	local c, z = TomTom:GetCZ(MAPFILE)
	if c and z and z > 0 then return c, z end
end

-- расстояние от вас до точки маршрута, ярды (nil — неизвестно)
local function Dist(i)
	local A, c, z = Astro(), CZ()
	if not (A and c) then return end
	local pc, pz, px, py = A:GetCurrentPlayerPosition()
	if not pc then return end
	return A:ComputeDistance(pc, pz, px, py, c, z, route[i][1], route[i][2])
end

local function Unmark()
	if run and run.uid then pcall(TomTom.RemoveWaypoint, TomTom, run.uid) end
	if run then run.uid = nil end
end

local function Mark()
	local c, z = CZ()
	if not c then return end
	Unmark()
	local p = route[run.idx]
	run.uid = TomTom:AddZWaypoint(c, z, p[1] * 100, p[2] * 100,
		string.format("Саронит %d/%d", (run.idx - run.first) % N + 1, N), false, true, true, nil, true, true)
end

local function Now() return GetTime() end
local function SessionTime() return st.time + (st.start and Now() - st.start or 0) end

local function Start()
	if not CZ() then Msg("TomTom не знает карту Озера Ледяных Оков.") return end
	local best, bd = 1, nil
	for i = 1, N do
		local d = Dist(i)
		if d and (not bd or d < bd) then best, bd = i, d end
	end
	run = { idx = best, first = best, steps = 0, lv = 0, lapStart = Now() }
	st.start = st.start or Now()
	Mark()
end

local function Stop()
	Unmark()
	run = nil
	if st.start then st.time, st.start = st.time + Now() - st.start, nil end
end

local function Next()
	if not run then return end
	run.idx = run.idx % N + 1
	run.steps = run.steps + 1
	if run.steps >= N then
		local t = Now() - run.lapStart
		st.laps, st.last = st.laps + 1, t
		if not st.best or t < st.best then st.best = t end
		run.steps, run.first, run.lv, run.lapStart = 0, run.idx, 0, Now()
		Msg(string.format("круг %d за %d:%02d", st.laps, t / 60, t % 60))
	end
	Mark()
end

----------------------------------------------------------------------------------------------
-- окно
local f = CreateFrame("Frame", "OloRunFrame", UIParent)
f:SetSize(190, 128)
f:SetPoint("CENTER", UIParent, "CENTER", 300, 100)
f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
f:SetBackdropColor(0, 0, 0, 0.7)
f:SetMovable(true)
f:EnableMouse(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", f.StartMoving)
f:SetScript("OnDragStop", f.StopMovingOrSizing)
f:SetClampedToScreen(true)

local text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
text:SetPoint("TOPLEFT", 8, -8)
text:SetJustifyH("LEFT")

local function Button(label, x, fn)
	local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	b:SetSize(56, 20)
	b:SetPoint("BOTTOMLEFT", x, 6)
	b:SetText(label)
	b:SetScript("OnClick", fn)
	return b
end
local goBtn
goBtn = Button("Старт", 6, function() if run then Stop() else Start() end end)
Button("Дальше", 66, Next)
Button("Сброс", 126, function()
	local was = run ~= nil
	Stop()
	st = { start = nil, time = 0, laps = 0, veins = 0, sar = 0, tit = 0 }
	if was then Start() end
end)

local function MinSec(t) return t and string.format("%d:%02d", t / 60, t % 60) or "-" end

-- под стрелкой TomTom: руда и темп, пройдено круга, на скольких точках была жила
local under = TomTomCrazyArrow and TomTomCrazyArrow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
if under then under:SetPoint("TOP", TomTomCrazyArrow.tta or TomTomCrazyArrow, "BOTTOM", 0, -2) end

local function Under()
	if not under then return end
	if not run then under:SetText("") return end
	local t = SessionTime()
	local ore = st.sar + st.tit
	local s = string.format("Руда: %d за %s", ore, MinSec(t))
	if t >= 60 then s = s .. string.format(", в час: %d", ore * 3600 / t) end
	local p = run.steps
	s = s .. string.format(", пройдено %d%%", p * 100 / N)
	if p > 0 then s = s .. string.format("\nЖила на месте: %d из %d (%d%%)", run.lv, p, run.lv * 100 / p) end
	under:SetText(s)
end

local function Refresh()
	goBtn:SetText(run and "Стоп" or "Старт")
	local t = SessionTime()
	local h = t > 60 and 3600 / t or 0
	local lines = {
		run and string.format("Точка %d/%d, круг %s", (run.idx - run.first) % N + 1, N, MinSec(Now() - run.lapStart)) or "Стоит",
		string.format("Кругов %d, прошлый %s, лучший %s", st.laps, MinSec(st.last), MinSec(st.best)),
		string.format("Время %s, жил %d (%d/ч)", MinSec(t), st.veins, st.veins * h),
		string.format("Саронит %d (%d/ч)", st.sar, st.sar * h),
		string.format("Титан %d", st.tit),
	}
	text:SetText(table.concat(lines, "\n"))
end

----------------------------------------------------------------------------------------------
-- события и ведение
local function Pattern(fmt)
	if not fmt then return nil end
	fmt = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
	fmt = fmt:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
	return "^" .. fmt .. "$"
end
local P_MULTI, P_ONE = Pattern(LOOT_ITEM_SELF_MULTIPLE), Pattern(LOOT_ITEM_SELF)
local MINING = GetSpellInfo(2575)

f:RegisterEvent("CHAT_MSG_LOOT")
f:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
f:SetScript("OnEvent", function(self, event, a1, a2)
	if not run then return end
	if event == "UNIT_SPELLCAST_SUCCEEDED" then
		if a1 == "player" and a2 == MINING then st.veins, run.lv = st.veins + 1, run.lv + 1 end
		return
	end
	local link, n = a1:match(P_MULTI or "^$")
	if not link then link, n = a1:match(P_ONE or "^$"), 1 end
	local id = link and tonumber(link:match("|Hitem:(%d+)"))
	local key = id and ORE[id]
	if key then st[key] = st[key] + (tonumber(n) or 1) end
end)

local tick = 0
local ticker = CreateFrame("Frame") -- работает и при скрытом окне
ticker:SetScript("OnUpdate", function(self, el)
	tick = tick + el
	if tick < 0.25 then return end
	tick = 0
	if run then
		local d = Dist(run.idx)
		if d and d <= ARRIVE then Next() end
	end
	Under()
	if f:IsShown() then Refresh() end
end)

SLASH_OLORUN1 = "/olo"
SlashCmdList.OLORUN = function()
	if f:IsShown() then f:Hide() else f:Show() end
end

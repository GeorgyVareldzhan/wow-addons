-- CraftPlan 2.0 — the "Все рецепты" window to the right of the main one: all recipes of your professions from the addon table
-- (learned or not), the "Навык" filter, search, "- N +" into the stack being edited.
local CP = CraftPlan
local W = CP.W
local DB = CP.DB

local PW = 440
-- Rows have their own height: name 1-2 lines + reagents 0-2 rows, 12 px padding top/bottom.
-- STEP is the scroll unit per row for the scrollbar (rows are scrolled one by one).
local STEP, MINH = 50, 56
local NAMEW = PW - 16 - 36 - 42 - 74 -- name width: panel - scroll insets - icon column - right buttons

local f = CreateFrame("Frame", "CraftPlanRecipes", CP.win)
f:SetWidth(PW)
f:SetPoint("TOPLEFT", CP.win, "TOPRIGHT", -4, 0)
f:SetPoint("BOTTOMLEFT", CP.win, "BOTTOMRIGHT", -4, 0)
W.Backdrop(f)
f:EnableMouse(true)
f:Hide()

local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -18)
title:SetText("Все рецепты")
local target = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
target:SetPoint("LEFT", title, "RIGHT", 10, 0)
local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
close:SetScript("OnClick", function() CP.ToggleRecipes(false) end)

-- Lower case for search: string.lower leaves Cyrillic UTF-8 alone, so А-Я and Ё (2-byte sequences) are mapped here
local LOWER = { ["\208\129"] = "\209\145" } -- Ё -> ё
for b = 0x90, 0x9F do LOWER["\208" .. string.char(b)] = "\208" .. string.char(b + 0x20) end -- А..П -> а..п
for b = 0xA0, 0xAF do LOWER["\208" .. string.char(b)] = "\209" .. string.char(b - 0x20) end -- Р..Я -> р..я
local function Lower(s) return (s:gsub("\208[\129\144-\175]", LOWER):lower()) end
local lowerName = {} -- [recipe name] = lower-case name (static)
local function LowerName(name)
	local l = lowerName[name]
	if not l then l = Lower(name); lowerName[name] = l end
	return l
end

local profBtns = {}
local query = ""
local ResetScroll -- back to the top of the list (defined with the scroll frame)
local box = W.SearchBox(f, "CraftPlanRecipesSearch", 150, function(t) query = Lower(t); if f:IsShown() then CP.RefreshRecipes() end end)
local KINDS = {
	{ "skill", "Всё, что даёт навык" }, { "orange", "Только оранжевые" }, { "oy", "Оранжевые и жёлтые" },
	{ "yellow", "Только жёлтые" }, { "green", "Только зелёные" }, { "all", "Все (и серые)" },
}
local KSET = { skill = "oyg", orange = "o", oy = "oy", yellow = "y", green = "g", all = "oygt" }
local LETTER = { optimal = "o", medium = "y", easy = "g", trivial = "t" }
local drop = W.Dropdown(f, "CraftPlanRecipesKind", 150, KINDS,
	function() return DB().apKind or "skill" end,
	function(k) DB().apKind = k; ResetScroll(); CP.RefreshRecipes() end)
-- "Только у учителя": hide recipes you'd have to buy, loot or get from a quest
local trainerCheck = W.Check(f, "CraftPlanRecipesTrainer", "Только у учителя",
	function() return DB().apTrainer end,
	function(v) DB().apTrainer = v or nil; ResetScroll(); CP.RefreshRecipes() end,
	"Только изученные и те, что учит учитель профессии. Рецепты с торговцев, добычи и заданий скрыты.")
-- "Группировать": headers as in the profession window (gems, plate, mail ...); off by default
local groupCheck = W.Check(f, "CraftPlanRecipesGroup", "Группировать",
	function() return DB().apGroup end,
	function(v) DB().apGroup = v or nil; ResetScroll(); CP.RefreshRecipes() end,
	"Разделы как в окне профессии. Изученные рецепты берут раздел из окна профессии (откройте его хотя бы раз), неизученные - по типу предмета. Щелчок по разделу сворачивает его.")
-- "Класс" / "Ветка": hide gear the chosen class and talent tree would not use: armor — the main type (+ shield/relic
-- where the tree uses them), weapons the tree wields, stats of its role (tank / physical / caster; by item stats when
-- the item is in the client cache). Cloaks, rings, necks, trinkets — by stats only; non-gear always stays; no item data — stays.
local CLASSES = {
	{ "WARRIOR", "Воин", { "Оружие", "Неистовство", "Защита" } },
	{ "PALADIN", "Паладин", { "Свет", "Защита", "Возмездие" } },
	{ "DEATHKNIGHT", "Рыцарь смерти", { "Кровь", "Лед", "Нечестивость" } },
	{ "HUNTER", "Охотник", { "Повелитель зверей", "Стрельба", "Выживание" } },
	{ "SHAMAN", "Шаман", { "Стихии", "Совершенствование", "Исцеление" } },
	{ "ROGUE", "Разбойник", { "Ликвидация", "Бой", "Скрытность" } },
	{ "DRUID", "Друид", { "Баланс", "Сила зверя", "Исцеление" } },
	{ "PRIEST", "Жрец", { "Послушание", "Свет", "Темная магия" } },
	{ "MAGE", "Маг", { "Тайная магия", "Огонь", "Лед" } },
	{ "WARLOCK", "Чернокнижник", { "Колдовство", "Демонология", "Разрушение" } },
}
local CLASS_ITEMS = { { "", "Все классы" } }
for _, c in ipairs(CLASSES) do CLASS_ITEMS[#CLASS_ITEMS + 1] = { c[1], c[2] } end
local SPEC_ITEMS = { { 0, "Все ветки" } } -- refilled for the chosen class
local function FillSpecs()
	for i = #SPEC_ITEMS, 2, -1 do SPEC_ITEMS[i] = nil end
	for _, c in ipairs(CLASSES) do
		if c[1] == DB().apCls then for i, n in ipairs(c[3]) do SPEC_ITEMS[#SPEC_ITEMS + 1] = { i, n } end end
	end
end
local specDrop
local clsDrop = W.Dropdown(f, "CraftPlanRecipesCls", 120, CLASS_ITEMS,
	function() return DB().apCls or "" end,
	function(k) DB().apCls = (k ~= "") and k or nil; DB().apSpec = nil; FillSpecs(); ResetScroll(); CP.RefreshRecipes() end)
specDrop = W.Dropdown(f, "CraftPlanRecipesSpec", 130, SPEC_ITEMS,
	function() return DB().apSpec or 0 end,
	function(k) DB().apSpec = (k ~= 0) and k or nil; ResetScroll(); CP.RefreshRecipes() end)
local function Set(t) local r = {} for _, v in ipairs(t) do r[v] = true end return r end
local ARMOR = { -- item subclass of armor (class 4): main type, shields 6, relics 7-10
	WARRIOR = Set { 4, 6 }, PALADIN = Set { 4, 6, 7 }, DEATHKNIGHT = Set { 4, 10 }, HUNTER = Set { 3 },
	SHAMAN = Set { 3, 6, 9 }, ROGUE = Set { 2 }, DRUID = Set { 2, 8 }, PRIEST = Set { 1 }, MAGE = Set { 1 }, WARLOCK = Set { 1 },
}
local WEAPON = { -- item subclass of weapons (class 2); 14 misc, 20 fishing pole — everyone
	WARRIOR = Set { 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 }, PALADIN = Set { 0, 1, 4, 5, 6, 7, 8 },
	DEATHKNIGHT = Set { 0, 1, 4, 5, 6, 7, 8 }, HUNTER = Set { 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 },
	SHAMAN = Set { 0, 1, 4, 5, 10, 13, 15 }, ROGUE = Set { 0, 2, 3, 4, 7, 13, 15, 16, 18 },
	DRUID = Set { 4, 5, 6, 10, 13, 15 }, PRIEST = Set { 4, 10, 15, 19 }, MAGE = Set { 7, 10, 15, 19 }, WARLOCK = Set { 7, 10, 15, 19 },
}
-- by talent tree (most points): role, weapons (nil — all of the class), shields
local RANGED = { 2, 3, 16, 18 }
local function W2(t) for _, v in ipairs(RANGED) do t[#t + 1] = v end return Set(t) end
local SPEC = {
	WARRIOR = { { "phys", W2 { 1, 5, 6, 8, 10 } }, { "phys" }, { "tank", W2 { 0, 4, 7, 13, 15 }, true } },
	PALADIN = { { "caster", Set { 0, 4, 7 }, true }, { "tank", Set { 0, 4, 7 }, true }, { "phys", Set { 1, 5, 6, 8 } } },
	DEATHKNIGHT = { { "tank" }, { "phys" }, { "phys" } },
	HUNTER = { { "phys" }, { "phys" }, { "phys" } }, ROGUE = { { "phys" }, { "phys" }, { "phys" } },
	SHAMAN = { { "caster", nil, true }, { "phys", Set { 0, 1, 4, 5, 13, 15 } }, { "caster", nil, true } },
	DRUID = { { "caster" }, { "tank" }, { "caster" } },
	PRIEST = { { "caster" }, { "caster" }, { "caster" } }, MAGE = { { "caster" }, { "caster" }, { "caster" } },
	WARLOCK = { { "caster" }, { "caster" }, { "caster" } },
}
local STAT = { -- GetItemStats keys: T tank, P physical, C caster (stamina, hit, crit, haste — anyone)
	ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "T", ITEM_MOD_DODGE_RATING_SHORT = "T", ITEM_MOD_PARRY_RATING_SHORT = "T",
	ITEM_MOD_BLOCK_RATING_SHORT = "T", ITEM_MOD_BLOCK_VALUE_SHORT = "T",
	ITEM_MOD_STRENGTH_SHORT = "P", ITEM_MOD_AGILITY_SHORT = "P", ITEM_MOD_ATTACK_POWER_SHORT = "P",
	ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT = "P", ITEM_MOD_EXPERTISE_RATING_SHORT = "P",
	ITEM_MOD_INTELLECT_SHORT = "C", ITEM_MOD_SPIRIT_SHORT = "C", ITEM_MOD_SPELL_POWER_SHORT = "C",
	ITEM_MOD_MANA_REGENERATION_SHORT = "C", ITEM_MOD_POWER_REGEN0_SHORT = "C",
}
local OK = { tank = { T = true, P = true }, phys = { P = true }, caster = { C = true } }
-- items not in the client cache: asked from the server a few at a time (a hidden tooltip), then the list is rebuilt
local warmQ, warmAsked, warmGot = {}, {}, false
local warmTip = CreateFrame("GameTooltip", "CraftPlanWarmTip", nil, "GameTooltipTemplate")
local warm = CreateFrame("Frame")
warm:Hide()
local warmAcc, warmIdle = 0, 0
warm:SetScript("OnUpdate", function(self, el)
	warmAcc = warmAcc + el
	if warmAcc < 0.25 then return end
	warmAcc = 0
	if #warmQ > 0 then
		for _ = 1, 3 do
			local id = table.remove(warmQ, 1)
			if not id then break end
			warmTip:SetOwner(WorldFrame, "ANCHOR_NONE")
			warmTip:SetHyperlink("item:" .. id)
			warmTip:Hide()
		end
		warmIdle, warmGot = 0, true
	else
		warmIdle = warmIdle + 1
		if warmIdle >= 4 then -- a second after the last request: rebuild with the answers
			self:Hide()
			if warmGot then
				warmGot = false
				CP.DropCache() -- the list cache (listKey) is declared below; DropCache clears it (CP.OnDrop)
				if f:IsShown() then CP.RefreshRecipes() end
			end
		end
	end
end)
local function Warm(item)
	if warmAsked[item] then return end
	warmAsked[item] = true
	warmQ[#warmQ + 1] = item
	warm:Show()
end
local function StatsFit(item, role)
	if not (role and GetItemStats) then return true end
	local _, link = GetItemInfo(item)
	local st = link and GetItemStats(link)
	if not link then Warm(item) end
	if not st then return true end -- not in the cache (yet): keep
	local tank = false
	for k in pairs(st) do
		local c = STAT[k]
		if c and not OK[role][c] then return false end
		if c == "T" then tank = true end
	end
	-- tank: only gear with a tank stat (defense, dodge, parry, block); plain strength gear is for damage dealers
	return role ~= "tank" or tank
end
local ForClass
ForClass = function(item, cls, si)
	local v = item and item > 0 and CraftPlanItemType and CraftPlanItemType[item]
	if not v then return true end -- no item data: keep
	if not si and SPEC[cls] then -- "Все ветки": fits any tree of the class
		for i = 1, #SPEC[cls] do if ForClass(item, cls, i) then return true end end
		return false
	end
	local spec = si and SPEC[cls] and SPEC[cls][si]
	local cl, sub, inv = math.floor(v / 10000), math.floor(v / 100) % 100, v % 100
	if cl == 4 then
		if not ARMOR[cls] then return true end
		if sub == 0 or inv == 16 then return StatsFit(item, spec and spec[1]) end -- rings, necks, trinkets, cloaks: by stats only
		if sub == 6 and spec and not spec[3] then return false end -- shield: spec without one
		return (ARMOR[cls][sub] and StatsFit(item, spec and spec[1])) or false
	elseif cl == 2 then
		if sub == 14 or sub == 20 or not WEAPON[cls] then return true end
		local ws = spec and spec[2] or WEAPON[cls]
		return (WEAPON[cls][sub] and ws[sub] and StatsFit(item, spec and spec[1])) or false
	end
	return true
end
-- required level of the product: "Ур. мин - макс" (empty — no bound); items without a level requirement stay
local lvLbl = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
lvLbl:SetText("Ур.")
local lvDash = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
lvDash:SetText("-")
local function LvBox(name, key)
	local b = CreateFrame("EditBox", name, f, "InputBoxTemplate")
	b:SetAutoFocus(false)
	b:SetNumeric(true)
	b:SetMaxLetters(2)
	b:SetWidth(24)
	b:SetHeight(20)
	b:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	b:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	b:SetScript("OnEditFocusGained", function(self) self.focus = true end)
	b:SetScript("OnEditFocusLost", function(self) self.focus = nil end)
	b:SetScript("OnTextChanged", function(self)
		local v = tonumber(self:GetText() or "")
		if DB()[key] ~= v then
			DB()[key] = v
			ResetScroll()
			if f:IsShown() then CP.RefreshRecipes() end
		end
	end)
	return b
end
local lvMin = LvBox("CraftPlanRecipesLvMin", "apLvMin")
local lvMax = LvBox("CraftPlanRecipesLvMax", "apLvMax")
-- sort: by skill (default), item level, required level
local SORTS = { { "skill", "По навыку" }, { "ilvl", "Ур. предмета" }, { "req", "Треб. уровень" } }
local sortDrop = W.Dropdown(f, "CraftPlanRecipesSort", 100, SORTS,
	function() return DB().apSort or "skill" end,
	function(k) DB().apSort = (k ~= "skill") and k or nil; ResetScroll(); CP.RefreshRecipes() end)
local skillLbl = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
skillLbl:SetText("Навык")

local sc = CreateFrame("ScrollFrame", "CraftPlanRecipesScroll", f, "FauxScrollFrameTemplate")
sc:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -36, 16)
-- scrolling only refills the rows (FillRows, below); while ResetScroll moves to the top the refill is skipped —
-- its caller redraws anyway
local FillRows
local quiet = false
local function Noop() end
local function Fill() if f:IsShown() then FillRows() end end
sc:SetScript("OnVerticalScroll", function(self, offset) FauxScrollFrame_OnVerticalScroll(self, offset, STEP, quiet and Noop or Fill) end)
sc:SetScript("OnSizeChanged", function() if f:IsShown() and not CP.sizing then CP.RefreshRecipes() end end) -- the grip redraws on release
ResetScroll = function()
	FauxScrollFrame_SetOffset(sc, 0)
	quiet = true
	sc:SetVerticalScroll(0)
	quiet = false
end

local rows = {}
local function Row(i)
	if rows[i] then return rows[i] end
	local r = CreateFrame("Button", nil, f)
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	r.sep = r:CreateTexture(nil, "BACKGROUND")
	r.sep:SetTexture(W.WHITE)
	r.sep:SetVertexColor(0.16, 0.13, 0.09, 1)
	r.sep:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
	r.sep:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0)
	r.sep:SetHeight(1)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetWidth(30)
	r.icon:SetHeight(30)
	r.icon:SetPoint("TOPLEFT", r, "TOPLEFT", 4, -12)
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	r.plus = CreateFrame("Button", nil, r)
	r.plus:SetWidth(16)
	r.plus:SetHeight(16)
	r.plus:SetPoint("TOPRIGHT", r, "TOPRIGHT", -22, -12)
	r.plus:SetNormalTexture("Interface\\Buttons\\UI-PlusButton-Up")
	r.plus:SetPushedTexture("Interface\\Buttons\\UI-PlusButton-Down")
	r.plus:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
	r.count = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	r.count:SetPoint("RIGHT", r.plus, "LEFT", -2, 0)
	r.count:SetWidth(24)
	r.count:SetJustifyH("CENTER")
	r.minus = CreateFrame("Button", nil, r)
	r.minus:SetWidth(16)
	r.minus:SetHeight(16)
	r.minus:SetPoint("RIGHT", r.count, "LEFT", -2, 0)
	r.minus:SetNormalTexture("Interface\\Buttons\\UI-MinusButton-Up")
	r.minus:SetPushedTexture("Interface\\Buttons\\UI-MinusButton-Down")
	r.minus:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
	-- cross: remove the recipe from the stack being edited entirely
	r.remove = CreateFrame("Button", nil, r)
	r.remove:SetWidth(14)
	r.remove:SetHeight(14)
	r.remove:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, -13)
	r.remove:SetNormalTexture(W.TEX.clear)
	r.remove:SetHighlightTexture(W.TEX.clear, "ADD")
	r.remove:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine("Убрать из стека"); GameTooltip:Show() end)
	r.remove:SetScript("OnLeave", function() GameTooltip:Hide() end)
	-- green check in the top-left icon corner: the recipe is in some stack
	r.inStack = r:CreateTexture(nil, "OVERLAY")
	r.inStack:SetWidth(16)
	r.inStack:SetHeight(16)
	r.inStack:SetPoint("TOPLEFT", r.icon, "TOPLEFT", -4, 4) -- top-left corner of the icon
	r.inStack:SetTexture(W.TEX.ok)
	r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 42, -12)
	r.name:SetPoint("RIGHT", r, "RIGHT", -74, 0)
	-- no fixed height: the string grows with wrapping, reagents hang right under it
	r.name:SetJustifyH("LEFT")
	r.name:SetJustifyV("TOP")
	-- bottom right: status icon, "+N", learn skill
	r.status = r:CreateTexture(nil, "OVERLAY")
	r.status:SetWidth(14)
	r.status:SetHeight(14)
	r.status:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -4, 12)
	r.gain2 = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.gain2:SetPoint("RIGHT", r.status, "LEFT", -4, 0) -- centered on the status icon
	r.gain = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.gain:SetPoint("BOTTOMRIGHT", r.gain2, "TOPRIGHT", 0, 1)
	-- trainer price of a not learned recipe: bottom right, under the status icon
	r.price = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.price:SetPoint("TOPRIGHT", r.status, "BOTTOMRIGHT", 0, -1)
	r.price:SetTextColor(0.78, 0.72, 0.56)
	r.req = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.req:SetPoint("RIGHT", r.status, "LEFT", -48, 0)
	-- reagents: 3 per row, up to 2 rows
	r.rg = {}
	for k = 1, 6 do
		local t = r:CreateTexture(nil, "ARTWORK")
		t:SetWidth(14)
		t:SetHeight(14)
		t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		-- right under the name, whatever its height (1 or 2 lines)
		t:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", ((k - 1) % 3) * 72, -6 - math.floor((k - 1) / 3) * 20)
		local fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetPoint("LEFT", t, "RIGHT", 3, 0)
		-- hovering a reagent shows the item tooltip, as in the profession window
		local b = CreateFrame("Button", nil, r)
		b:SetPoint("TOPLEFT", t, "TOPLEFT", 0, 0)
		b:SetWidth(68)
		b:SetHeight(14)
		b:SetFrameLevel(r:GetFrameLevel() + 2)
		b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		b:SetScript("OnEnter", function(self)
			if not self.id then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetHyperlink("item:" .. self.id)
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("Есть " .. CP.Have(self.id) .. ", нужно " .. self.need .. " на одно создание.", 1, 1, 1)
			GameTooltip:AddLine("Правый щелчок — где взять.", 0.5, 0.8, 1)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		b:SetScript("OnClick", function(self, button)
			if button == "RightButton" and self.id and WhereToGet_ShowItem then WhereToGet_ShowItem(self.id) return end
			r:GetScript("OnClick")(r, button)
		end)
		r.rg[k] = { t = t, fs = fs, b = b }
	end
	-- the number changes at once, the recalc runs after a pause in clicks
	local function bump(d, step)
		local n = CP.Bump(d.rec.sk, d.rec.name, step)
		if not n then return end
		r.count:SetText(n > 0 and ("|cffffd200" .. n .. "|r") or "|cff5555550|r")
		if n > 0 then r.minus:Show(); r.remove:Show() else r.minus:Hide(); r.remove:Hide() end
	end
	r.remove:SetScript("OnClick", function(self)
		local d = self:GetParent().data
		if not d then return end
		CP.RemoveFromEdit(d.rec.sk, d.rec.name)
		r.count:SetText("|cff5555550|r")
		r.minus:Hide(); r.remove:Hide()
	end)
	r.plus:SetScript("OnClick", function(self) local d = self:GetParent().data; if d then bump(d, W.Step()) end end)
	r.minus:SetScript("OnClick", function(self) local d = self:GetParent().data; if d then bump(d, -W.Step()) end end)
	r:SetScript("OnClick", function(self, button)
		local d = self.data
		if not d then return end
		if IsModifiedClick("CHATLINK") and d.rec.item > 0 and ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow() then
			local _, link = GetItemInfo(d.rec.item)
			if link then ChatEdit_InsertLink(link) return end
		end
		bump(d, (button == "RightButton") and -W.Step() or W.Step())
	end)
	-- tooltip (item description, how to learn, thresholds, reagents) — only on icon hover
	r.iconBtn = CreateFrame("Button", nil, r)
	r.iconBtn:SetAllPoints(r.icon)
	r.iconBtn:SetFrameLevel(r:GetFrameLevel() + 2)
	r.iconBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r.iconBtn:SetScript("OnClick", function(self, button)
		local d = r.data
		local item = d and d.rec.item or 0
		-- Ctrl: try on, as everywhere in the game
		if item > 0 and button == "LeftButton" and IsModifiedClick("DRESSUP") then
			local _, link = GetItemInfo(item)
			if link then DressUpItemLink(link) end
			return
		end
		r:GetScript("OnClick")(r, button)
	end)
	-- the game calls UpdateTooltip of the tooltip owner every 0.2 s: Shift pressed or released redraws with/without
	-- the comparison with what is worn, as on any item
	r.iconBtn.UpdateTooltip = function(self)
		if (IsModifiedClick("COMPAREITEMS") or GetCVarBool("alwaysCompareItems")) ~= self.cmp then
			self:GetScript("OnEnter")(self)
		end
	end
	r.iconBtn:SetScript("OnEnter", function(self)
		local d = r.data
		if not d then return end
		self.cmp = IsModifiedClick("COMPAREITEMS") or GetCVarBool("alwaysCompareItems")
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if d.rec.item > 0 then GameTooltip:SetHyperlink("item:" .. d.rec.item) else GameTooltip:AddLine(d.rec.name) end
		GameTooltip:AddLine(" ")
		if d.known then
			GameTooltip:AddLine("Изучен.", 0.25, 1, 0.25)
		end
		if d.inStack then GameTooltip:AddLine("В стеке: " .. d.inStack, 0.25, 1, 0.25) end
		if not d.known then
			GameTooltip:AddLine("Не изучен" .. (d.req and (", учится с навыка " .. d.req) or "") .. ". Где учить:", 1, 0.5, 0.25)
			local src = CP.RecipeSource and CP.RecipeSource(d.prof, d.rec.name) or { "Нет данных: перезапустите игру (новый файл Sources.lua)." }
			local sh = CP.ShopInfo(d.rec.sk, d.rec.name)
			if sh then
				GameTooltip:AddLine("  Видели у торговца: " .. (sh.npc or "?") .. (sh.zone and (" (" .. sh.zone .. ")") or "") ..
					(sh.ext and ", особая валюта" or (", " .. CP.Money(sh.cost))), 0.4, 0.8, 1, true)
			end
			for _, l in ipairs(src) do GameTooltip:AddLine("  " .. l, 1, 1, 1, true) end
		end
		GameTooltip:AddLine("Пороги: жёлтый с " .. d.rec.y .. ", серый с " .. d.rec.g .. ".", 0.8, 0.8, 0.8)
		GameTooltip:AddLine("Материалы на одно создание (есть / нужно):", 1, 0.82, 0)
		for _, rg in ipairs(d.rec.reag) do
			local have = CP.Have(rg.id)
			local ok = have >= rg.count
			GameTooltip:AddDoubleLine("  " .. CP.ItemName(rg.id), have .. " / " .. rg.count, 1, 1, 1, ok and 0.25 or 1, ok and 1 or 0.4, ok and 0.25 or 0.4)
		end
		GameTooltip:AddLine("Щелчок или «+» — в стек на правке, правый — убрать (Shift — по 10).", 0.5, 0.8, 1, true)
		if d.rec.item > 0 and IsEquippableItem(d.rec.item) then
			GameTooltip:AddLine("Shift — сравнить с надетым, Ctrl+щелчок — примерить.", 0.5, 0.8, 1, true)
		end
		GameTooltip:Show()
		if self.cmp and d.rec.item > 0 then
			GameTooltip_ShowCompareItem(GameTooltip)
		else
			ShoppingTooltip1:Hide(); ShoppingTooltip2:Hide()
			if ShoppingTooltip3 then ShoppingTooltip3:Hide() end
		end
	end)
	r.iconBtn:SetScript("OnLeave", function()
		GameTooltip:Hide()
		ShoppingTooltip1:Hide(); ShoppingTooltip2:Hide()
		if ShoppingTooltip3 then ShoppingTooltip3:Hide() end
	end)
	rows[i] = r
	return r
end

local listKey, listMemo -- the list cache (List, below); declared here for the header click
-- Group header rows (a separate pool; the slot i is either a recipe row or a header row)
local HDRH = 24
local hdrs = {}
local function Hdr(i)
	if hdrs[i] then return hdrs[i] end
	local h = CreateFrame("Button", nil, f)
	h:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	h.pm = h:CreateTexture(nil, "ARTWORK")
	h.pm:SetWidth(14)
	h.pm:SetHeight(14)
	h.pm:SetPoint("LEFT", h, "LEFT", 4, 0)
	h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	h.text:SetPoint("LEFT", h.pm, "RIGHT", 6, 0)
	h.text:SetPoint("RIGHT", h, "RIGHT", -4, 0)
	h.text:SetJustifyH("LEFT")
	h:SetScript("OnClick", function(self)
		local db = DB()
		db.apCollapsed = db.apCollapsed or {}
		listKey = nil -- collapsing is not in the cache key
		local k = self.key
		if db.apCollapsed[k] then db.apCollapsed[k] = nil else db.apCollapsed[k] = true end
		CP.RefreshRecipes()
	end)
	hdrs[i] = h
	return h
end

-- Row height: measured with a hidden string (unwrapped width / name width = lines), cached by name
local measure = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
measure:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0) -- anchored, single point (no wrapping), invisible
measure:SetAlpha(0)
local nameLines, lineH = {}, nil
local function RowHeight(rec)
	if not lineH then
		measure:SetText("Ag")
		lineH = math.max(12, math.floor((measure:GetStringHeight() or 14) + 0.5))
	end
	local n = nameLines[rec.name]
	if not n then
		measure:SetText(rec.name)
		n = math.min(3, math.max(1, math.ceil((measure:GetStringWidth() + 4) / NAMEW)))
		nameLines[rec.name] = n
	end
	local rr = #rec.reag == 0 and 0 or (#rec.reag > 3 and 2 or 1)
	local rh = rr == 0 and 0 or (6 + 14 + (rr - 1) * 20) -- gap under the name, reagent rows 20 px apart
	return math.max(MINH, 12 + n * lineH + rh + 12) -- top pad, name, reagents, bottom pad
end

-- "+expected-max" over the skill range [a, b) starting at skill from
local function Span(rec, from, a, b)
	local lo = math.max(from, a)
	if b <= lo then return nil end
	local e = 0
	for x = lo, b - 1 do e = e + CP.Chance(rec.y, rec.g, x) end
	return "+" .. math.max(1, math.floor(e + 0.5)) .. "-" .. (b - lo)
end

-- Learnable at the trainer: learned already, or in the trainer list (db.learn). Not trainer: a recipe item
-- exists, or the trainer list for this profession is known and lacks it. No data either way — kept.
local function AtTrainer(sk, prof, name, known)
	if known then return true end
	local learn = DB().learn and DB().learn[sk]
	if learn and learn[name] then return true end
	if learn and next(learn) then return false end
	if CP.RecipeItem and CP.RecipeItem(prof, name) then return false end
	return true
end

-- The filtered, sorted list of one profession; cached for one key (profession, skill, filters, search) until
-- CP.DropCache (learned recipes, the stack being edited, trainer data). Scrolling reuses it.
CP.OnDrop(function() listKey, listMemo = nil, nil end)
-- Group of a recipe: the header from the profession window (db.cats, Core.lua DoScan); not seen there - the header
-- most known recipes with the same item type/subtype have; else the subtype itself; no item data - "Прочее".
local OTHER = "Прочее"
local NOITEM = "\0" -- type key of recipes without an item (sockets, spurs): they vote among themselves
-- class/subclass/slot of recipe products from the client tables (Data/ItemTypes.lua): known without seeing the item
local function Code(item)
	local v = CraftPlanItemType and CraftPlanItemType[item]
	if v then return math.floor(v / 100), v % 100 end
end
local function ItemType(item)
	if not item or item <= 0 then return NOITEM end
	local code = Code(item)
	if code then return code, CraftPlanSubName[code] or OTHER end
	local _, _, _, _, _, cls, sub = GetItemInfo(item) -- not in the tables (server items): only if seen
	if not cls then return nil end
	return cls .. "|" .. (sub or ""), (sub and sub ~= "" and sub ~= cls) and sub or cls
end
-- equippable non-weapons are split further by slot: "Разное - Кольца", "Латные - Голова"
local SLOTS = { -- equip location, InventoryType, name
	{ "INVTYPE_HEAD", 1, "Голова" }, { "INVTYPE_NECK", 2, "Шея" }, { "INVTYPE_SHOULDER", 3, "Плечи" },
	{ "INVTYPE_CLOAK", 16, "Спина" }, { "INVTYPE_CHEST", 5, "Грудь" }, { "INVTYPE_ROBE", 20, "Грудь" },
	{ "INVTYPE_BODY", 4, "Рубашка" }, { "INVTYPE_TABARD", 19, "Гербовая накидка" }, { "INVTYPE_WRIST", 9, "Запястья" },
	{ "INVTYPE_HAND", 10, "Кисти рук" }, { "INVTYPE_WAIST", 6, "Пояс" }, { "INVTYPE_LEGS", 7, "Ноги" },
	{ "INVTYPE_FEET", 8, "Ступни" }, { "INVTYPE_FINGER", 11, "Кольца" }, { "INVTYPE_TRINKET", 12, "Аксессуары" },
	{ "INVTYPE_SHIELD", 14, "Щиты" }, { "INVTYPE_HOLDABLE", 23, "Левая рука" }, { "INVTYPE_RELIC", 28, "Реликвии" },
}
local SLOT_NAME, SLOT_ORD, SLOT_OF = {}, {}, {}
for i, s in ipairs(SLOTS) do SLOT_NAME[s[1]], SLOT_ORD[s[1]], SLOT_OF[s[2]] = s[3], i, s[1] end
local function Slot(item)
	if not item or item <= 0 then return nil end
	local code, inv = Code(item)
	local loc
	if code then loc = SLOT_OF[inv] else loc = select(9, GetItemInfo(item)) end
	return loc and SLOT_NAME[loc] and loc
end
local function Groups(prof, sk)
	local cat = DB().cats and DB().cats[prof]
	local rec, ord = cat and cat.rec or {}, cat and cat.ord or {}
	local votes = {}
	for _, r in ipairs(CP.Recipes(sk)) do
		local h = rec[r.name]
		local t = h and ItemType(r.item)
		if t then
			votes[t] = votes[t] or {}
			votes[t][h] = (votes[t][h] or 0) + 1
		end
	end
	local byType = {}
	for t, v in pairs(votes) do
		local best, n = nil, 0
		for h, c in pairs(v) do if c > n or (c == n and h < best) then best, n = h, c end end
		byType[t] = best
	end
	local function Base(r)
		local h = rec[r.name]
		if h then return h end
		local t, label = ItemType(r.item)
		if not t then return OTHER end
		if t == NOITEM then return byType[t] or "Улучшения" end -- sockets, spurs: they improve an item
		return byType[t] or label
	end
	local ord2 = setmetatable({}, { __index = ord })
	return function(r)
		local g = Base(r)
		local loc = Slot(r.item)
		if not loc then return g end
		if g == SLOT_NAME[loc] then return g end -- "Щиты", not "Щиты - Щиты"
		local name = g .. " - " .. SLOT_NAME[loc]
		-- right after the base header's place, slots in body order
		ord2[name] = (ord[g] or (g == OTHER and 100001 or 100000)) + SLOT_ORD[loc] / 100
		return name
	end, ord2
end

-- Item level / required level come only from the game (GetItemInfo), for items the client has seen.
-- The rest are asked from the server through a hidden tooltip, a few at a time; when the answers are in,
-- the list is rebuilt.
local askTip
local asked, queue, pending, lastAsk = {}, {}, false, 0
local pump = CreateFrame("Frame")
pump:Hide()
local acc = 0
pump:SetScript("OnUpdate", function(self, e)
	acc = acc + e
	if acc < 0.2 then return end
	acc = 0
	if #queue > 0 then
		askTip = askTip or CreateFrame("GameTooltip", "CraftPlanAskTip", UIParent, "GameTooltipTemplate")
		for _ = 1, math.min(3, #queue) do
			askTip:SetOwner(UIParent, "ANCHOR_NONE")
			askTip:SetHyperlink("item:" .. table.remove(queue, 1))
			askTip:Hide()
		end
		pending, lastAsk = true, GetTime()
	elseif pending and GetTime() - lastAsk > 1.5 then
		pending = false
		self:Hide()
		listKey, listMemo = nil, nil
		if f:IsShown() then CP.RefreshRecipes() end
	end
end)
local function Levels(item)
	if not item or item <= 0 then return nil end
	local _, _, _, il, rl = GetItemInfo(item)
	if il then return il, rl end
	if not asked[item] then
		asked[item] = true
		queue[#queue + 1] = item
		pump:Show()
	end
end

-- required level within [lmin, lmax]; unknown (not in the cache yet — Levels asks the server) or none — stays
local function LevelFits(item, lmin, lmax)
	if not (lmin or lmax) then return true end
	local _, rl = Levels(item)
	if not rl or rl <= 1 then return true end
	return (not lmin or rl >= lmin) and (not lmax or rl <= lmax)
end

local function List(prof, rank)
	local group = DB().apGroup
	local mode = DB().apSort
	local lmin, lmax = DB().apLvMin, DB().apLvMax
	local key = prof .. "|" .. rank .. "|" .. (DB().apKind or "skill") .. "|" .. (DB().apTrainer and "t" or "") .. "|" .. query .. (group and "|g" or "") .. "|" .. (mode or "") .. "|" .. (DB().apCls or "") .. (DB().apSpec or "") .. "|" .. (lmin or "") .. "-" .. (lmax or "")
	if listMemo and listKey == key then return listMemo end
	local sk = CP.SKILL_ID[prof]
	local set = KSET[DB().apKind or "skill"]
	local trainerOnly = DB().apTrainer
	local cls, si = DB().apCls, DB().apSpec
	local out = {}
	for _, rec in ipairs(CP.Recipes(sk)) do
		local kind = CP.KindAt(rec.y, rec.g, rank)
		local cnt = CP.CountIn(sk, rec.name)
		-- all filters together (AND): search, skill colour, trainer, class/tree, required level
		if set:find(LETTER[kind], 1, true) and (query == "" or LowerName(rec.name):find(query, 1, true)) then
			local known = CP.KnownRecipe(prof, rec.name) and true
			if (not trainerOnly or AtTrainer(sk, prof, rec.name, known)) and (not cls or ForClass(rec.item, cls, si)) and LevelFits(rec.item, lmin, lmax) then
				out[#out + 1] = { rec = rec, prof = prof, kind = kind, count = cnt, known = known, req = CP.LearnReq(sk, rec.name) }
			end
		end
	end
	if mode then
		for _, d in ipairs(out) do
			local il, rl = Levels(d.rec.item)
			d.lv = (mode == "ilvl") and il or rl
		end
	end
	table.sort(out, function(a, b)
		-- item level / required level, when chosen (no data — after); ties and default: the skill order
		if mode and a.lv ~= b.lv then
			if not a.lv or not b.lv then return a.lv ~= nil end
			return a.lv < b.lv
		end
		-- by the skill at which the recipe turns yellow, then by the learn skill (unknown — last)
		if a.rec.y ~= b.rec.y then return a.rec.y < b.rec.y end
		local ra, rb = a.req or 9999, b.req or 9999
		if ra ~= rb then return ra < rb end
		return a.rec.name < b.rec.name
	end)
	if group then
		local GroupOf, ord = Groups(prof, sk)
		local byG, names = {}, {}
		for _, d in ipairs(out) do
			local g = GroupOf(d.rec)
			if not byG[g] then byG[g] = {}; names[#names + 1] = g end
			local t = byG[g]
			t[#t + 1] = d
		end
		-- order of the profession window; groups it never showed - after, by name; "Прочее" - last
		table.sort(names, function(a, b)
			local oa, ob = ord[a] or (a == OTHER and 100001 or 100000), ord[b] or (b == OTHER and 100001 or 100000)
			if oa ~= ob then return oa < ob end
			return a < b
		end)
		local col = DB().apCollapsed or {}
		local flat = {}
		for _, g in ipairs(names) do
			local k = prof .. "|" .. g
			flat[#flat + 1] = { hdr = g, key = k, n = #byG[g], collapsed = col[k] }
			if not col[k] then
				for _, d in ipairs(byG[g]) do flat[#flat + 1] = d end
			end
		end
		out = flat
	end
	listKey, listMemo = key, out
	return out
end
local function ItemHeight(d) return d.hdr and HDRH or RowHeight(d.rec) end

local curProf, curRank -- the profession shown and its skill (set by CP.RefreshRecipes, used by FillRows)

-- collapse / expand all groups of the shown profession (only with "Группировать")
local function AnyOpen()
	for _, d in ipairs(List(curProf, curRank)) do
		if d.hdr and not d.collapsed then return true end
	end
	return false
end
local allBtn = CreateFrame("Button", nil, f)
allBtn:SetWidth(16)
allBtn:SetHeight(16)
allBtn:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
allBtn:SetScript("OnClick", function(self)
	local db = DB()
	db.apCollapsed = db.apCollapsed or {}
	local close = self.open
	for _, d in ipairs(List(curProf, curRank)) do
		if d.hdr then db.apCollapsed[d.key] = close or nil end
	end
	listKey = nil -- collapsing is not in the cache key
	ResetScroll()
	CP.RefreshRecipes()
	if GameTooltip:IsOwned(self) then self:GetScript("OnEnter")(self) end
end)
allBtn:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine(self.open and "Свернуть все" or "Развернуть все")
	GameTooltip:Show()
end)
allBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

function CP.RefreshRecipes()
	if not f:IsShown() then return end
	local db = DB()
	local lines = CP.SkillLines()
	local profs = {}
	for prof, sk in pairs(CP.SKILL_ID) do
		if lines[prof] and #CP.Recipes(sk) > 0 then profs[#profs + 1] = prof end
	end
	table.sort(profs)
	local cur = db.apProfName
	local okCur = false
	for _, p in ipairs(profs) do if p == cur then okCur = true end end
	if not okCur then cur = profs[1]; db.apProfName = cur end
	local _, editSi = CP.Editing()
	target:SetText(editSi and ("|cffffd200в " .. (CP.Goal().stacks[editSi].farm and "Фарм" or ("Стек " .. CP.StackNum(editSi))) .. "|r") or "")
	-- profession buttons
	local x, y = 16, -44
	for i, p in ipairs(profs) do
		local b = profBtns[i]
		if not b then
			b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
			b:SetHeight(20)
			b:SetScript("OnClick", function(self) DB().apProfName = self.prof; ResetScroll(); CP.RefreshRecipes() end)
			profBtns[i] = b
		end
		b:SetText(p .. " " .. lines[p].rank)
		b:SetWidth(b:GetFontString():GetStringWidth() + 18)
		if x > 16 and x + b:GetWidth() > PW - 16 then x, y = 16, y - 24 end
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
		b.prof = p
		if p == cur then b:LockHighlight(); b:GetFontString():SetTextColor(1, 0.82, 0) else b:UnlockHighlight(); b:GetFontString():SetTextColor(0.6, 0.6, 0.6) end
		b:Show()
		x = x + b:GetWidth() + 4
	end
	for i = #profs + 1, #profBtns do profBtns[i]:Hide() end
	y = y - 30
	box:ClearAllPoints()
	box:SetPoint("TOPLEFT", f, "TOPLEFT", 24, y)
	skillLbl:ClearAllPoints()
	skillLbl:SetPoint("LEFT", box, "RIGHT", 14, 0)
	drop:ClearAllPoints()
	drop:SetPoint("LEFT", skillLbl, "RIGHT", -10, -2)
	drop.Refresh()
	y = y - 28
	trainerCheck:ClearAllPoints()
	trainerCheck:SetPoint("TOPLEFT", f, "TOPLEFT", 20, y + 2)
	trainerCheck:SetChecked(DB().apTrainer)
	groupCheck:ClearAllPoints()
	groupCheck:SetPoint("LEFT", trainerCheck.label, "RIGHT", 16, -1)
	groupCheck:SetChecked(DB().apGroup)
	sortDrop:ClearAllPoints()
	sortDrop:SetPoint("LEFT", groupCheck.label, "RIGHT", -6, -2)
	sortDrop.Refresh()
	y = y - 24
	clsDrop:ClearAllPoints()
	clsDrop:SetPoint("TOPLEFT", f, "TOPLEFT", 4, y + 4)
	clsDrop.Refresh()
	FillSpecs()
	specDrop:ClearAllPoints()
	specDrop:SetPoint("LEFT", clsDrop, "RIGHT", -24, 0)
	specDrop.Refresh()
	if DB().apCls then specDrop:Show() else specDrop:Hide() end
	lvLbl:ClearAllPoints()
	lvLbl:SetPoint("LEFT", DB().apCls and specDrop or clsDrop, "RIGHT", -6, 2)
	lvMin:ClearAllPoints()
	lvMin:SetPoint("LEFT", lvLbl, "RIGHT", 8, 0)
	lvDash:ClearAllPoints()
	lvDash:SetPoint("LEFT", lvMin, "RIGHT", 2, 0)
	lvMax:ClearAllPoints()
	lvMax:SetPoint("LEFT", lvDash, "RIGHT", 8, 0)
	if not lvMin.focus then lvMin:SetText(DB().apLvMin and tostring(DB().apLvMin) or "") end
	if not lvMax.focus then lvMax:SetText(DB().apLvMax and tostring(DB().apLvMax) or "") end
	y = y - 30
	sc:SetPoint("TOPLEFT", f, "TOPLEFT", 16, y)
	curProf, curRank = cur, cur and lines[cur].rank
	allBtn:ClearAllPoints()
	allBtn:SetPoint("LEFT", sortDrop, "RIGHT", -12, 2)
	if DB().apGroup and cur then
		allBtn.open = AnyOpen()
		allBtn:SetNormalTexture(allBtn.open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
		allBtn:SetPushedTexture(allBtn.open and "Interface\\Buttons\\UI-MinusButton-Down" or "Interface\\Buttons\\UI-PlusButton-Down")
		allBtn:Show()
	else
		allBtn:Hide()
	end
	FillRows()
end

-- the visible rows of the current list from the scroll offset
FillRows = function()
	local cur, rank = curProf, curRank
	if not cur then
		for _, r in ipairs(rows) do r:Hide() end
		for _, h in pairs(hdrs) do h:Hide() end
		return
	end
	local db = DB()
	local _, editSi = CP.Editing()
	local list = List(cur, rank)
	-- how many rows fit at the very end of the list: the scroll range stops so that the last screen is full
	local area = sc:GetHeight()
	if list.fitArea ~= area then
		local fitLast, acc = 0, 0
		for j = #list, 1, -1 do
			acc = acc + ItemHeight(list[j])
			if acc > area then break end
			fitLast = fitLast + 1
		end
		list.fitArea, list.fitLast = area, fitLast
	end
	FauxScrollFrame_Update(sc, #list, math.max(1, list.fitLast), STEP)
	local offset = FauxScrollFrame_GetOffset(sc)
	local shown, ry = 0, 0
	for i = 1, #list - offset do
		local h = ItemHeight(list[offset + i])
		if ry + h > area and i > 1 then break end
		shown = i
		local d = list[offset + i]
		if d.hdr then
			if rows[i] then rows[i]:Hide(); rows[i].data = nil end
			local hb = Hdr(i)
			hb:ClearAllPoints()
			hb:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, -ry)
			hb:SetPoint("RIGHT", sc, "RIGHT", 0, 0)
			hb:SetHeight(HDRH)
			ry = ry + HDRH
			hb.key = d.key
			hb.pm:SetTexture(d.collapsed and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
			hb.text:SetText(d.hdr .. " |cff9a9a9a(" .. d.n .. ")|r")
			hb:Show()
			d = nil
		elseif hdrs[i] then
			hdrs[i]:Hide()
		end
		local r = d and Row(i)
		if r then
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, -ry)
		r:SetPoint("RIGHT", sc, "RIGHT", 0, 0)
		r:SetHeight(h)
		ry = ry + h
		r.data = d
		if d then
			local rec = d.rec
			local locked = not d.known and d.req and d.req > rank
			local hex = locked and "|cffff4040" or CP.KIND_HEX[d.kind]
			r.icon:SetTexture(CP.ItemIcon(rec.item > 0 and rec.item or nil))
			r.icon:SetDesaturated(not d.known)
			r.icon:SetAlpha(d.known and 1 or 0.6)
			r.name:SetText(hex .. rec.name .. "|r")
			local li = not d.known and CP.LearnInfo(rec.sk, d.prof, rec.name)
			local sh = not d.known and not (li and li.at) and CP.ShopInfo(rec.sk, rec.name)
			r.price:SetText(((li and li.at and li.cost > 0) and CP.Money(li.cost)) or ((sh and not sh.ext and sh.cost > 0) and CP.Money(sh.cost)) or "")
			-- learn skill (not for grey), gain
			local mid = math.floor((rec.y + rec.g) / 2)
			local from = math.max(rank, d.req or 0)
			r.req:SetText((d.req and d.kind ~= "trivial") and ((locked and "|cffff6060" or (d.known and "|cff9a9a9a" or "|cffcccccc")) .. d.req .. "|r") or "")
			local set = KSET[db.apKind or "skill"]
			local o = (d.kind == "optimal" or locked) and rec.y > from and ("|cffff8040+" .. (rec.y - from) .. "|r") or nil
			if o and set:find("o", 1, true) then
				r.gain:SetText("")
				r.gain2:SetText(o)
			else
				local ys = set:find("y", 1, true) and Span(rec, from, rec.y, mid)
				local gs = set:find("g", 1, true) and Span(rec, from, mid, rec.g)
				if ys and gs then
					r.gain:SetText("|cffffff00" .. ys .. "|r")
					r.gain2:SetText("|cff40c040" .. gs .. "|r")
				else
					r.gain:SetText("")
					r.gain2:SetText((ys and ("|cffffff00" .. ys .. "|r")) or (gs and ("|cff40c040" .. gs .. "|r")) or "")
				end
			end
			-- icon: learned / can learn / too early / unknown
			local kind
			if d.known then kind = "ok"
			elseif locked then kind = "lock"
			elseif d.req or rec.y <= rank then kind = "book"
			else kind = "question" end
			r.status:SetTexture(W.TEX[kind])
			r.status:SetDesaturated(kind == "lock" or kind == "question")
			if kind == "book" then r.status:SetTexCoord(0.08, 0.92, 0.08, 0.92) else r.status:SetTexCoord(0, 1, 0, 1) end
			-- reagents
			for k = 1, 6 do
				local rg, slot = rec.reag[k], r.rg[k]
				if rg then
					local have = CP.Have(rg.id)
					slot.t:SetTexture(CP.ItemIcon(rg.id))
					slot.fs:SetText(((have >= rg.count) and "|cff40ff40" or "|cffff6060") .. have .. "/" .. rg.count .. "|r" .. ((k == 6 and #rec.reag > 6) and (" |cff999999+" .. (#rec.reag - 6) .. "|r") or ""))
					slot.t:Show(); slot.fs:Show()
					slot.b.id, slot.b.need = rg.id, rg.count
					slot.b:Show()
				else
					slot.t:Hide(); slot.fs:Hide(); slot.b:Hide()
				end
			end
			if editSi then
				r.count:SetText(d.count > 0 and ("|cffffd200" .. d.count .. "|r") or "|cff5555550|r")
				r.plus:Show()
				if d.count > 0 then r.minus:Show(); r.remove:Show() else r.minus:Hide(); r.remove:Hide() end
			else
				r.count:SetText("")
				r.plus:Hide()
				r.minus:Hide()
				r.remove:Hide()
			end
			d.inStack = CP.StacksWith(rec.sk, rec.name)
			if d.inStack then r.inStack:Show() else r.inStack:Hide() end
			r:Show()
		else
			r:Hide()
		end
		end
	end
	for i, rw in pairs(rows) do if i > shown then rw:Hide() end end -- sparse too: header slots have no row
	for i, hb in pairs(hdrs) do if i > shown then hb:Hide() end end -- sparse: slots are headers only sometimes
end

local function Highlight(on)
	if CP.recipesBtn then
		if on then CP.recipesBtn:LockHighlight() else CP.recipesBtn:UnlockHighlight() end
	end
end
function CP.ToggleRecipes(on)
	if on == nil then on = not f:IsShown() end
	DB().apOpen = on or nil
	if on then
		if not CP.win:IsShown() then
			CP.ToggleWindow() -- opens this panel too (OnWindowShow) and redraws both
		else
			f:Show()
			CP.RefreshRecipes()
		end
	else
		f:Hide()
	end
	Highlight(on)
end
-- the window is being opened (CP.ToggleWindow redraws right after): only show the panel
CP.OnWindowShow = function()
	if DB().apOpen then
		f:Show()
		Highlight(true)
	end
end

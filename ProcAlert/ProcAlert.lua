-- ProcAlert: два ряда иконок в центре экрана.
--  * Нижний ряд — сработавшие способности (Превосходство, Казнь и т.д.), крупные иконки.
--    Показываются, пока условие выполнено; при нехватке ярости — тусклые и синеватые,
--    как кнопка на панели команд.
--  * Верхний ряд — обычные удары, которые можно применить прямо сейчас (хватает ярости,
--    нет перезарядки, цель в зоне досягаемости), иконки поменьше.
--  * В обоих рядах только то, что применяется в текущей стойке.
-- Пока ничего не сработало, обычные удары стоят на месте нижнего ряда; когда срабатывает
-- способность, они плавно уезжают вверх, а на их место встают сработавшие.

-- Номера заклинаний; названия берутся из клиента (GetSpellInfo), поэтому совпадают с русским переводом.
-- Стойки: стойка, в которой удар применяется. Без stances — в любой стойке.
-- В другой стойке иконка не показывается; переключились — иконка уходит.
local BATTLE, DEFENSIVE, BERSERKER = "battle", "defensive", "berserker"
local STANCE_SPELLS = { [BATTLE] = 2457, [DEFENSIVE] = 71, [BERSERKER] = 2458 }

-- buff — эффект таланта на вас, открывающий удар; пока он висит, под иконкой отсчёт секунд,
-- в конце иконка мигает. buffOnly — показывать удар только при этом эффекте.
local PROCS = {
	{ id = 7384,  stances = { BATTLE }, buff = 60503, glow = "KickOnCdCast" }, -- Превосходство; эффект «Вкус крови» (Taste for Blood); ИМБА — цель кастует, а прерывание на перезарядке
	{ id = 5308,  stances = { BATTLE, BERSERKER }, buff = 52437, sound = true, soundBuff = true }, -- Казнь; эффект «Внезапная смерть» (Sudden Death)
	{ id = 6572,  stances = { DEFENSIVE } },                       -- Реванш (Revenge): после блока, парирования или уклонения
	-- needShield — без щита показывать со значком щита (первое нажатие макроса наденет сет)
	-- sound — звук при появлении, даже если общий звук выключен (/pa alert); soundBuff — только при этом эффекте
	{ id = 1464,  buff = 46916, buffOnly = true },                 -- Мощный удар мгновенный; эффект «Мощный удар!» (Bloodsurge)
	{ id = 23922, cond = "ShieldSlamProc", buff = 50227, freeBuff = true, glow = "SwordBoard", sound = true, soundBuff = true }, -- Мощный удар щитом: в любой стойке, щит надет, готов и ярости хватает;
	                                                               -- «Щит и меч» (Sword and Board) — бесплатно: ИМБА и звук
	{ id = 20243, cond = "DevastateFill" },                        -- Сокрушение: в «Защите» — когда Мощный удар щитом, Реванш и Ударная волна не готовы
	{ id = 6343,  stances = { BATTLE, DEFENSIVE }, cond = "ThunderProc" }, -- Удар грома: в «Защите» — по готовности, цель рядом
	{ id = 46968, cond = "ShockwaveProc" },                        -- Ударная волна (талант Защиты): по готовности, цель рядом
	{ id = 772,   stances = { BATTLE, DEFENSIVE }, cond = "RendProc" }, -- Кровопускание: в боевой — всегда, когда его нет на цели;
	                                                               -- в оборонительной — только если его держим (TRACKED), иначе оно в «Ударах»
	{ id = 12294, cond = "MortalProc" },                           -- Смертельный удар: в берсерка — когда готов; в боевой — то же, но если нужно
	                                                               -- Кровопускание, то только при ярости на оба; в оборонительной — Реванша нет,
	                                                               -- Мощному удару щитом до готовности больше SLAM_WAIT с, ярости хватает
	{ id = 23881, stances = { BERSERKER }, cond = "BloodthirstProc" }, -- Кровожадность: Оружие в стойке берсерка — когда готова
	                                                               -- (в остальных случаях — в «Ударах»)
	{ id = 1680,  stances = { BERSERKER }, cond = "WhirlwindReady" }, -- Вихрь (Whirlwind): когда готов
	{ id = 46924, stances = { BATTLE, BERSERKER }, cond = "BladestormReady", glow = "SweepActive" }, -- Вихрь клинков (талант): готов, в бою, цель рядом
	-- cond — имя условия из CONDS (ниже); anyTarget — показывать и без враждебной цели;
	-- alts — показать первую готовую из списка (иконка меняется)
	{ id = 18499, anyTarget = true, cond = "Feared", sound = true, glow = "Feared" }, -- Ярость берсерка: на вас страх и т. п. (золотая рамка и звук)
	{ id = 355, alts = { 355, 694, 1161 }, stances = { DEFENSIVE }, cond = "NotOnMe" }, -- Провокация / Дразнящий удар / Вызывающий крик: цель бьёт не вас
	{ id = 3411,  stances = { DEFENSIVE }, cond = "InterveneProc" }, -- Вмешательство: в группе цель бьёт союзника, Провокация на перезарядке
	{ id = 50720, anyTarget = true, cond = "NoVigilance" },          -- Бдительность: в группе её нет ни на ком
}

-- Обычные удары в порядке показа. skipDebuff — не показывать, если ваш дебафф с этим
-- заклинанием уже висит на цели (иначе иконка торчала бы всегда).
-- Прерывания: показываются крупно над рядами, когда цель или фокус (враг) читает заклинание,
-- которое можно сбить. reflect — только если заклинание летит в вас.
local KICKS = {
	{ id = 6552,  stances = { BERSERKER } },                       -- Зуботычина (Pummel)
	{ id = 72,    stances = { BATTLE, DEFENSIVE }, needShield = true }, -- Удар щитом (Shield Bash), нужен щит
	{ id = 12809 },                                                -- Оглушающий удар (Concussion Blow), талант Защиты
	{ id = 23920, stances = { BATTLE, DEFENSIVE }, reflect = true, needShield = true, anyStance = true }, -- Отражение заклинания (Spell Reflection), нужен щит;
	                                                               -- в стойке берсерка — со значком Оборонительной стойки
}

local REGULAR = {
	-- imba — «ИМБА»: нажать срочно, прямо сейчас (или просто очень сильно); всегда первыми в ряду, золотая пульсирующая рамка
	{ id = 871,   cond = "ShieldWallProc", imba = true, needShield = true, anyStance = true }, -- Глухая оборона: здоровья < 40%; в любой стойке — макрос встанет в «деф»
	{ id = 2565,  stances = { DEFENSIVE }, cond = "ShieldBlockProc", needShield = true }, -- Блок щитом: цель бьёт вас, готов, ещё не висит (нужен щит)
	{ id = 1719,  stances = { BERSERKER }, cond = "RecklessProc", imba = true },    -- Безрассудство (Recklessness): в бою, готово, ещё не висит
	-- Смертельный удар и Вихрь — в «Срабатываниях»
	{ id = 23881 },                                         -- Кровожадность (Bloodthirst)
	{ id = 78 },                                            -- Удар героя (Heroic Strike)
	{ id = 772,   stances = { DEFENSIVE }, cond = "RendOk", skipDebuff = true, longFight = true }, -- Кровопускание (Rend): в «Ударах», пока его нет на цели (в боевой — в «Срабатываниях»); не на слабых мобах и не в «Защите»
	{ id = 6673, alts = { "shout" }, anyTarget = true, cond = "NoShout", saveExec = true }, -- Боевой / Командирский крик: на вас нет ни одного
	{ id = 1160, stances = { DEFENSIVE }, skipDebuff = true },                -- Деморализующий крик: нет на цели
}
-- Удар героя — только при лишней ярости: хватает на сам удар и ещё на самый
-- дорогой из изученных главных ударов, доступных в текущей стойке. Удары по условию (proc —
-- Казнь, Превосходство, Реванш) учитываются, только когда условие сработало прямо сейчас.
-- /pa hs <число> — свой порог, /pa hs auto — так
local DUMP_SPELLS = { [78] = true }
-- Копить ярость на Казнь: когда у цели здоровья не больше EXECUTE_PCT + SAVE_PCT процентов,
-- Удар героя не показывается (в стойках, где есть Казнь)
local EXECUTE_PCT = 20
local SAVE_PCT = 10
local SLAM_WAIT = 2 -- Мощному удару щитом осталось меньше стольких секунд — Смертельный в оборонительной не показываем
local RESERVE_SPELLS = {
	{ id = 12294 },                                -- Смертельный удар
	{ id = 23881 },                                -- Кровожадность
	{ id = 23922 },                                -- Мощный удар щитом
	{ id = 20243 },                                -- Сокрушение
	{ id = 1680, stances = { BERSERKER } },         -- Вихрь
	{ id = 5308, stances = { BATTLE, BERSERKER }, proc = true }, -- Казнь: цель ниже 20% или «Внезапная смерть»
	{ id = 7384, stances = { BATTLE }, proc = true },            -- Превосходство: после уклонения или «Вкус крови»
	{ id = 6572, stances = { DEFENSIVE }, proc = true },         -- Реванш: после блока, парирования, уклонения
	{ id = 772, stances = { BATTLE, DEFENSIVE }, rend = true },  -- Кровопускание: пока его нет на цели или осталось меньше REND_RESERVE с
}
-- Что снимает Ярость берсерка: страх, ошеломление, паралич (названия берутся из клиента)
local FEAR_SPELLS = { 5782, 5484, 8122, 5246, 6358, 10326, 1513, 6770, 1776, 20066 }
local THREAT_WARN = 90    -- в группе кто-то набрал столько % угрозы, нужной для срыва, — оранжевая рамка у моба справа
local REND_FORGOT = 3     -- в бою с целью столько секунд нет вашего Кровопускания — его значок мигает
local RendAlert           -- задаётся ниже (нужна анимации значков)
local REND_REFRESH = 3   -- за сколько секунд до конца Кровопускания его значок у мобов справа мигает
local REND_RESERVE = 3   -- за сколько секунд до конца Кровопускания держать на него ярость (запас Удара героя)
local LOW_LEVEL_DIFF = 5  -- цель ниже вас на столько уровней (обычная) — бой короткий: без Кровопускания
                          -- и без копления на Казнь
local SHIELD_TEX = "Interface\\Icons\\INV_Shield_06" -- значок в углу: нужен щит
local OVERFLOW_RAGE = 90  -- от стольких ярости Удар героя пульсирует: ярость скоро пропадёт

local CHECK_INTERVAL = 0.1 -- как часто проверять доступность, сек
local PROC_SIZE = 52       -- размер иконок сработавших способностей
local REGULAR_SIZE = 36    -- размер иконок обычных ударов
local IMBA_SIZE = 52       -- размер иконок «ИМБА» (в ряду обычных ударов — крупнее остальных)
local KICK_SIZE = 60       -- размер иконок прерываний
local KICK_Y = 125         -- высота ряда прерываний над нижним рядом
local ROW_SPACING = 14     -- расстояние между рядами по вертикали
local DEFAULT_GAP = 8      -- расстояние между иконками в ряду (как было у вас в /pa gap)
local SLIDE_SPEED = 10     -- скорость сдвига (больше — быстрее)
local POP_TIME = 0.25      -- длительность «пульса» при появлении сработавшей способности, сек
local POP_SCALE = 1.5      -- во сколько раз иконка больше в начале «пульса»
local FADE_IN = 0.15
local FADE_OUT = 0.35
local BLINK_TIME = 1.5     -- за сколько секунд до конца эффекта иконка начинает мигать
local NO_RAGE_ALPHA = 0.45 -- прозрачность сработавшей способности при нехватке ярости
local GCD_MAX = 1.6        -- перезарядка короче — это общая (GCD), её не считаем
local TEST_TIME = 3        -- сколько держатся иконки в /pa test, сек

-- Защитные способности: в оборонительной стойке при низком здоровье — колонка слева
local DEFENSIVE_CDS = {
	871,   -- Глухая оборона (Shield Wall)
	12975, -- Ни шагу назад (Last Stand)
	2565,  -- Блок щитом (Shield Block)
}
-- Действующие эффекты ваших способностей: пока висят на вас — в ряду прерываний сверху с отсчётом
local ACTIVE_BUFFS = {
	2565,  -- Блок щитом
	23920, -- Отражение заклинания
	871,   -- Глухая оборона
	12975, -- Ни шагу назад
	20230, -- Возмездие
	1719,  -- Безрассудство
	18499, -- Ярость берсерка
	12292, -- Инстинкт смерти
	12328, -- Размашистые удары
	46924, -- Вихрь клинков
	55694, -- Безудержное восстановление
}
local DEF_HEALTH = 0.4     -- показывать, когда здоровья меньше этой доли
local ER_HEALTH = 0.6      -- Безудержное восстановление — при здоровье меньше этой доли
local DEF_X, DEF_Y = -220, 0 -- центр колонки «мои КД»: слева от персонажа, по центру экрана по высоте


local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cffff7f00ProcAlert:|r " .. msg)
end

local function SoundEnabled() -- по умолчанию без звука; /pa sound
	return ProcAlertDB and ProcAlertDB.sound == true
end

local function AlertEnabled() -- звук «Внезапной смерти» и «Мощного удара!»; по умолчанию включён; /pa alert
	return not (ProcAlertDB and ProcAlertDB.alert == false)
end

local function KeysEnabled() -- по умолчанию клавиши не подписываются; /pa keys
	return ProcAlertDB and ProcAlertDB.showKeys == true
end

local function RegularEnabled() -- по умолчанию верхний ряд включён; /pa normal
	return not (ProcAlertDB and ProcAlertDB.regular == false)
end

local function RageBarEnabled() -- по умолчанию включено; /pa rage
	return not (ProcAlertDB and ProcAlertDB.rageBar == false)
end

local function DefEnabled() -- по умолчанию включено; /pa def
	return not (ProcAlertDB and ProcAlertDB.def == false)
end

local function GetGap()
	return DEFAULT_GAP
end

-- Точка, вокруг которой центрируются ряды
local anchor = CreateFrame("Frame", "ProcAlertFrame", UIParent)
anchor:SetWidth(1)
anchor:SetHeight(1)
anchor:SetPoint("CENTER", UIParent, "CENTER", 0, 160)
anchor:SetFrameStrata("LOW") -- под окнами игры (карта, персонаж и т. п.)

----------------------------------------------------------------------------------------------
-- Клавиша, назначенная на ячейку панели команд со способностью
-- Ячейки: 1-12 главная панель, 25-36 правая, 37-48 правая 2, 49-60 нижняя правая,
-- 61-72 нижняя левая, 73-120 — главная панель в стойках (подменяет 1-12)
local function BindingForSlot(slot)
	if slot >= 73 or slot <= 12 then return "ACTIONBUTTON" .. ((slot - 1) % 12 + 1) end
	if slot >= 61 then return "MULTIACTIONBAR1BUTTON" .. (slot - 60) end
	if slot >= 49 then return "MULTIACTIONBAR2BUTTON" .. (slot - 48) end
	if slot >= 37 then return "MULTIACTIONBAR4BUTTON" .. (slot - 36) end
	if slot >= 25 then return "MULTIACTIONBAR3BUTTON" .. (slot - 24) end
	return nil -- 13-24: вторая страница главной панели, своей клавиши нет
end

local function SlotHasSpell(slot, spellName)
	local actionType, id, subType, globalID = GetActionInfo(slot)
	if actionType == "spell" then
		-- id — номер в книге заклинаний, а не номер заклинания: по нему GetSpellInfo дал бы чужое заклинание
		if globalID then return GetSpellInfo(globalID) == spellName end
		return (id and GetSpellInfo(id) == spellName)
			or (id and GetSpellName(id, subType or BOOKTYPE_SPELL) == spellName)
	elseif actionType == "macro" then
		return GetMacroSpell(id) == spellName
	end
end

local function FindKey(spellName)
	if not KeysEnabled() then return nil end
	local order = {}
	local bonus = GetBonusBarOffset() -- 1-3: стойки воина
	if bonus and bonus > 0 then
		local first = 72 + (bonus - 1) * 12
		for s = first + 1, first + 12 do order[#order + 1] = s end
	else
		for s = 1, 12 do order[#order + 1] = s end
	end
	for s = 25, 72 do order[#order + 1] = s end
	for s = 1, 12 do order[#order + 1] = s end
	for _, slot in ipairs(order) do
		if HasAction(slot) and SlotHasSpell(slot, spellName) then
			local command = BindingForSlot(slot)
			local key = command and GetBindingKey(command)
			if key then return GetBindingText(key, "KEY_", 1) end
		end
	end
end

----------------------------------------------------------------------------------------------
-- Ряды иконок
local function NewRow(size, keyFont, ordered)
	return { size = size, keyFont = keyFont, ordered = ordered, items = {}, bySpell = {}, pool = {}, y = 0, targetY = 0 }
end
local procRow = NewRow(PROC_SIZE, 18, false)       -- порядок появления
local regularRow = NewRow(REGULAR_SIZE, 14, true)  -- порядок как в списке REGULAR
local kickRow = NewRow(KICK_SIZE, 18, false)       -- прерывания
local rows = { procRow, regularRow, kickRow }

local regularOrder = {}
for i, r in ipairs(REGULAR) do regularOrder[r.id] = i end

local function CreateItem(row)
	local f = CreateFrame("Frame", nil, anchor)
	f:SetWidth(row.size)
	f:SetHeight(row.size)
	f.icon = f:CreateTexture(nil, "ARTWORK")
	f.icon:SetPoint("CENTER", f, "CENTER", 0, 0)
	f.key = f:CreateFontString(nil, "OVERLAY")
	f.key:SetFont("Fonts\\FRIZQT__.TTF", row.keyFont, "THICKOUTLINE")
	f.key:SetPoint("TOP", f, "BOTTOM", 0, -4)
	f.key:SetTextColor(1, 1, 1)
	f.cd = CreateFrame("Cooldown", nil, f) -- затемнение-«часы», как на кнопке панели
	f.cd:SetAllPoints(f)
	local over = CreateFrame("Frame", nil, f) -- отсчёт эффекта поверх «часов»
	over:SetAllPoints(f)
	over:SetFrameLevel(f.cd:GetFrameLevel() + 1)
	f.timer = over:CreateFontString(nil, "OVERLAY")
	f.timer:SetFont("Fonts\\FRIZQT__.TTF", math.floor(row.size * 0.4), "THICKOUTLINE")
	f.timer:SetPoint("CENTER", f, "CENTER", 0, 0)
	f.timer:SetTextColor(1, 0.85, 0)
	f.rage = over:CreateFontString(nil, "OVERLAY") -- сколько ярости есть от нужной, при нехватке
	f.rage:SetFont("Fonts\\FRIZQT__.TTF", math.floor(row.size * 0.3), "THICKOUTLINE")
	f.rage:SetPoint("BOTTOM", f, "BOTTOM", 0, 2)
	f.rage:SetTextColor(0.6, 0.75, 1)
	f.badge = over:CreateTexture(nil, "OVERLAY") -- маленький значок в углу (например, нужная стойка)
	f.badge:SetWidth(math.floor(row.size * 0.45))
	f.badge:SetHeight(math.floor(row.size * 0.45))
	f.badge:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", -4, -4)
	f.badge:Hide()
	-- Удар героя / Рассекающий заряжен на следующий удар оружием — подсветка, как у нажатой кнопки панели
	f.queued = over:CreateTexture(nil, "OVERLAY")
	f.queued:SetTexture("Interface\\Buttons\\CheckButtonHilight")
	f.queued:SetBlendMode("ADD")
	f.queued:SetPoint("TOPLEFT", f.icon, "TOPLEFT", 0, 0)
	f.queued:SetPoint("BOTTOMRIGHT", f.icon, "BOTTOMRIGHT", 0, 0)
	f.queued:Hide()
	-- «ИМБА» — золотая рамка вокруг иконки, пульсирует
	f.glow = over:CreateTexture(nil, "OVERLAY")
	f.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
	f.glow:SetBlendMode("ADD")
	f.glow:SetVertexColor(1, 0.8, 0.2)
	f.glow:SetWidth(row.size * 1.9)
	f.glow:SetHeight(row.size * 1.9)
	f.glow:SetPoint("CENTER", f, "CENTER", 0, 0)
	f.glow:Hide()
	return f
end

local function ItemSize(row, f)
	return f.imba and math.max(row.size, IMBA_SIZE) or row.size
end

-- Внутри связки Размашистые удары + Вихрь клинков (ключи -12328 / -46924) значки ближе друг к другу
-- а от соседних срабатываний — дальше на COMBO_MARGIN: от рамки до соседа столько же, сколько между срабатываниями
local COMBO_GAP = 4
local COMBO_PAD = 9 -- на столько рамка связки выступает за значки
local COMBO_MARGIN = COMBO_PAD -- от рамки до соседнего срабатывания — обычный промежуток
-- Связка Кровавая ярость / Ярость берсерка + Безудержное восстановление (верхний ряд)
local ER_PAIR, ER_COMBO = -1002687, -1055694
local COMBO_KEYS = { [-12328] = true, [-46924] = true, [ER_PAIR] = true, [ER_COMBO] = true }
local function IsCombo(f) return f and COMBO_KEYS[f.spellID] end
local function PairGap(prev, f, gap)
	local a, b = IsCombo(prev), IsCombo(f)
	if a and b then return COMBO_GAP end
	if a or b then return gap + COMBO_MARGIN end
	return gap
end

local function Layout(row)
	if row.ordered then
		table.sort(row.items, function(a, b) return (regularOrder[a.spellID] or 0) < (regularOrder[b.spellID] or 0) end)
	end
	local gap, total, maxSize = GetGap(), 0, row.size
	for i, f in ipairs(row.items) do
		local size = ItemSize(row, f)
		total = total + size + (i > 1 and PairGap(row.items[i - 1], f, gap) or 0)
		if not f.removing and size > maxSize then maxSize = size end
	end
	row.width = total -- по ней цель справа и значок стойки слева отодвигаются от ряда
	row.maxSize = maxSize -- по нему ряд обычных ударов поднимается над срабатываниями
	local x = -total / 2
	for i, f in ipairs(row.items) do
		local size = ItemSize(row, f)
		if i > 1 then x = x + PairGap(row.items[i - 1], f, gap) end
		f.targetX = x + size / 2
		if not f.x then f.x = f.targetX end -- новая иконка сразу на своём месте
		x = x + size
	end
end

local function AddItem(row, spellID, name, texture, pop)
	local f = tremove(row.pool) or CreateItem(row)
	f.spellID = spellID
	f.spellName = name
	f.icon:SetTexture(texture)
	f.key:SetText(FindKey(name) or "")
	f.bornAt = GetTime()
	f.pop = pop
	f.alpha = 0
	f.x = nil
	f.removing = false
	f.noMana = false
	f.blocked = false
	f.cdStart = nil
	f.cdS, f.cdD = nil, nil
	f.cd:Hide()
	f.buffExpires = nil
	f.timer:SetText("")
	f.timerShown = nil
	f.overflow = nil
	f.rendAt, f.rendOn = nil, nil
	f.placedX, f.placedY, f.drawnBase, f.drawnSize = nil, nil, nil, nil
	f.rage:SetText("")
	f.badge:Hide()
	f.imba = nil
	f.glow:Hide()
	f.icon:SetAlpha(1)
	f.expiresAt = nil
	f.active = nil
	f.itemBuff = nil
	f:SetAlpha(0)
	f:Show()
	row.items[#row.items + 1] = f
	row.bySpell[spellID] = f
	Layout(row)
	if pop and SoundEnabled() then PlaySound("RaidWarning") end
	return f
end

local function RemoveItem(row, f)
	for i, v in ipairs(row.items) do
		if v == f then tremove(row.items, i) break end
	end
	if row.bySpell[f.spellID] == f then row.bySpell[f.spellID] = nil end
	f:Hide()
	row.pool[#row.pool + 1] = f
	Layout(row)
end

-- Есть ли в ряду иконки, которые не исчезают
local function HasVisible(row)
	for _, f in ipairs(row.items) do
		if not f.removing then return true end
	end
	return false
end

----------------------------------------------------------------------------------------------
-- Анимация: сдвиг рядов и иконок, «пульс», появление/исчезновение, вид при нехватке ярости
anchor:SetScript("OnUpdate", function(_, elapsed)
	local now = GetTime()
	local k = math.min(1, elapsed * SLIDE_SPEED)

	-- обычные удары поднимаются над сработавшими, если те есть
	procRow.targetY = 0
	kickRow.targetY = KICK_Y
	regularRow.targetY = HasVisible(procRow) and (PROC_SIZE / 2 + ROW_SPACING + (regularRow.maxSize or REGULAR_SIZE) / 2) or 0

	for _, row in ipairs(rows) do
		row.y = row.y + (row.targetY - row.y) * k
		if math.abs(row.targetY - row.y) < 0.05 then row.y = row.targetY end -- доехал — дальше не двигаем
		for i = #row.items, 1, -1 do
			local f = row.items[i]
			if f.expiresAt and now >= f.expiresAt then f.removing = true end

			f.x = f.x + (f.targetX - f.x) * k
			if math.abs(f.targetX - f.x) < 0.05 then f.x = f.targetX end
			if f.placedX ~= f.x or f.placedY ~= row.y then -- место не изменилось — точку не переставляем
				f.placedX, f.placedY = f.x, row.y
				f:ClearAllPoints()
				f:SetPoint("CENTER", anchor, "CENTER", f.x, row.y)
			end

			local base = ItemSize(row, f)
			local size = base
			local age = now - f.bornAt
			if f.pop and age < POP_TIME then
				size = base * (POP_SCALE - (POP_SCALE - 1) * (age / POP_TIME))
			end
			if f.drawnBase ~= base then
				f.drawnBase = base
				f:SetWidth(base)
				f:SetHeight(base)
				f.glow:SetWidth(base * 1.9)
				f.glow:SetHeight(base * 1.9)
			end
			if f.drawnSize ~= size then
				f.drawnSize = size
				f.icon:SetWidth(size)
				f.icon:SetHeight(size)
			end
			if f.imba then
				f.glow:SetAlpha(0.5 + 0.5 * math.abs(math.sin(now * 4)))
				f.glow:Show()
			else
				f.glow:Hide()
			end
			if DUMP_SPELLS[f.spellID] and f.spellName and IsCurrentSpell(f.spellName) then
				f.queued:Show()
			else
				f.queued:Hide()
			end

			local dim = f.cdStart or f.noMana or f.blocked
			local targetAlpha = f.removing and 0 or (dim and NO_RAGE_ALPHA or 1)
			local step = elapsed / (targetAlpha < f.alpha and FADE_OUT or FADE_IN)
			if f.alpha < targetAlpha then
				f.alpha = math.min(targetAlpha, f.alpha + step)
			else
				f.alpha = math.max(targetAlpha, f.alpha - step)
			end
			f:SetAlpha(f.alpha)
			-- Кровопускание забыли или оно не попало (уклонение, парирование, промах) — мигает
			-- (условие проверяем раз в CHECK_INTERVAL: в нём перебор ослаблений цели)
			if f.spellID == 772 and not f.removing and RendAlert then
				if not f.rendAt or now - f.rendAt >= CHECK_INTERVAL then f.rendAt, f.rendOn = now, RendAlert() end
				if f.rendOn then f:SetAlpha(f.alpha * (0.35 + 0.65 * math.abs(math.sin(now * 6)))) end
			end

			if f.cdStart or f.blocked then
				f.icon:SetVertexColor(0.4, 0.4, 0.4) -- на перезарядке: серая
			elseif f.noMana then
				f.icon:SetVertexColor(0.5, 0.5, 1) -- как кнопка на панели при нехватке ярости
			else
				f.icon:SetVertexColor(1, 1, 1)
			end

			-- отсчёт эффекта таланта и мигание в конце
			local left = f.buffExpires and f.buffExpires > 0 and (f.buffExpires - now)
			if left and left > 0 then
				-- текст меняем, только когда меняется число: от 2 с — целые секунды, меньше — десятые (со сдвигом в минус)
				local shown = left >= 2 and math.floor(left + 0.5) or (-1 - math.floor(left * 10 + 0.5))
				if f.timerShown ~= shown then
					f.timerShown = shown
					f.timer:SetText(shown > 0 and tostring(shown) or string.format("%.1f", (-1 - shown) / 10))
				end
				f.icon:SetAlpha(left < BLINK_TIME and (0.55 + 0.45 * math.abs(math.sin(now * 8))) or 1)
			else
				if f.timerShown then f.timerShown = nil f.timer:SetText("") end
				-- ярость почти полная: Удар героя пульсирует
				f.icon:SetAlpha(f.overflow and (0.45 + 0.55 * math.abs(math.sin(now * 6))) or 1)
			end

			if f.removing and f.alpha <= 0 then
				RemoveItem(row, f)
			end
		end
	end
end)

-- Подписи клавиш обновляются при смене назначений, панелей или стойки
local function RefreshKeys()
	for _, row in ipairs(rows) do
		for _, f in ipairs(row.items) do
			f.key:SetText(not f.active and FindKey(f.spellName) or "")
		end
	end
end
local keyWatcher = CreateFrame("Frame")
for _, event in ipairs({ "UPDATE_BINDINGS", "ACTIONBAR_SLOT_CHANGED", "UPDATE_BONUS_ACTIONBAR", "ACTIONBAR_PAGE_CHANGED" }) do
	keyWatcher:RegisterEvent(event)
end
keyWatcher:SetScript("OnEvent", RefreshKeys)

----------------------------------------------------------------------------------------------
-- Проверка доступности
local function HasEnemyTarget()
	return UnitExists("target") and not UnitIsDead("target") and UnitCanAttack("player", "target")
end

-- Текущая стойка воина: сравниваем название активной формы с названиями стоек из клиента
-- (номер формы зависит от того, какие стойки изучены, поэтому по номеру не определяем)
local stanceByName
local function CurrentStance()
	if not stanceByName then
		stanceByName = {}
		for key, spellID in pairs(STANCE_SPELLS) do
			local name = GetSpellInfo(spellID)
			if name then stanceByName[name] = key end
		end
	end
	local form = GetShapeshiftForm()
	if not form or form == 0 then return nil end
	local _, name = GetShapeshiftFormInfo(form)
	return name and stanceByName[name]
end

local function StanceAllows(stances)
	if not stances then return true end
	local current = CurrentStance()
	for _, s in ipairs(stances) do
		if s == current then return true end
	end
	return false
end

-- Сколько врагов рядом в ближнем бою: цель и те, кто за последние MELEE_WINDOW секунд бил вас
-- с руки или кого били вы (по журналу боя). Полоски над головами не годятся: видны и дальние мобы
local MELEE_WINDOW = 4
local MeleeEnemies
do
	local seen = {} -- GUID врага -> когда последний раз был в ближнем бою
	local HOSTILE = COMBATLOG_OBJECT_REACTION_HOSTILE or 0x40
	local RANGED = { [57755] = true, [64382] = true } -- Героический бросок, Сокрушающий бросок: попали — не значит, что враг рядом
	local f = CreateFrame("Frame")
	f:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
	f:RegisterEvent("PLAYER_REGEN_ENABLED")
	f:SetScript("OnEvent", function(_, event, _, sub, srcGUID, _, srcFlags, dstGUID, _, dstFlags, spellId)
		if event == "PLAYER_REGEN_ENABLED" then wipe(seen) return end
		if sub == "UNIT_DIED" then seen[dstGUID] = nil return end
		local me = UnitGUID("player")
		if dstGUID == me and (sub == "SWING_DAMAGE" or sub == "SWING_MISSED") then
			if srcFlags and bit.band(srcFlags, HOSTILE) > 0 then seen[srcGUID] = GetTime() end
		elseif srcGUID == me and (sub == "SWING_DAMAGE" or sub == "SWING_MISSED" or sub == "SPELL_DAMAGE" or sub == "SPELL_MISSED") then
			if dstFlags and bit.band(dstFlags, HOSTILE) > 0 and not RANGED[spellId] then seen[dstGUID] = GetTime() end
		end
	end)
	MeleeEnemies = function()
		local now, count = GetTime(), 0
		local target = UnitExists("target") and UnitCanAttack("player", "target") and UnitGUID("target")
		for guid, t in pairs(seen) do
			if now - t > MELEE_WINDOW then
				seen[guid] = nil
			elseif guid ~= target then
				count = count + 1
			end
		end
		return count + (target and 1 or 0)
	end
end


-- Любая текущая перезарядка способности, включая общую: начало и длительность или nil
local function AnyCooldownOf(name)
	local start, duration = GetSpellCooldown(name)
	if start and start > 0 and duration and duration > 0 then return start, duration end
end

-- Перезарядка способности (без общей): начало и длительность или nil
local function CooldownOf(name)
	local start, duration = AnyCooldownOf(name)
	if start and duration > GCD_MAX then return start, duration end
end

-- «Часы» на иконке: при общей перезарядке только «часы», при своей — ещё и серая иконка (f.cdStart)
local function SetItemCooldown(f, start, duration)
	if start == f.cdS and duration == f.cdD then return end -- без склейки строк: вызывается каждую проверку
	f.cdS, f.cdD = start, duration
	f.cdStart = start and duration > GCD_MAX and start or nil
	if start then
		f.cd:SetCooldown(start, duration)
		f.cd:Show()
	else
		f.cd:Hide()
	end
end

-- Эффекты на вас и ослабления на цели. За одну проверку (между AuraTick(true) и AuraTick(false))
-- каждый список перебирается один раз и запоминается; вне проверки — перебирается заново при каждом вызове
local MyBuff, HasMyDebuff, AuraTick
do
	local tickAt               -- время начала идущей проверки (GetTime в кадре) или nil
	local buffsDone, debuffsDone = false, false
	local buffExp = {}         -- номер в списке -> время окончания (false — нет)
	local buffByName, buffById = {}, {} -- название / номер заклинания -> первый номер в списке
	local myDebuff = {}        -- название -> время окончания вашего ослабления на цели (0 — бессрочное)
	local anyDebuff = {}       -- название -> номер первого ослабления с ним на цели (чьего угодно)
	local debuffCount, debuffExp = {}, {} -- номер в списке -> стаки и время окончания
	local function Live() return tickAt ~= nil and tickAt == GetTime() end
	local function ScanBuffs()
		local live = Live()
		if live and buffsDone then return end
		buffsDone = live
		wipe(buffExp) wipe(buffByName) wipe(buffById)
		for i = 1, 40 do
			local name, _, _, _, _, _, expires, _, _, _, id = UnitBuff("player", i)
			if not name then break end
			buffExp[i] = expires or false
			if not buffByName[name] then buffByName[name] = i end
			if id and not buffById[id] then buffById[id] = i end
		end
	end
	local function ScanDebuffs()
		local live = Live()
		if live and debuffsDone then return end
		debuffsDone = live
		wipe(myDebuff) wipe(anyDebuff) wipe(debuffCount) wipe(debuffExp)
		for i = 1, 40 do
			local name, _, _, count, _, _, expires, caster = UnitDebuff("target", i)
			if not name then break end
			if not anyDebuff[name] then
				anyDebuff[name] = i
				debuffCount[i], debuffExp[i] = count, expires
			end
			if caster == "player" and not myDebuff[name] then myDebuff[name] = expires or 0 end
		end
	end
	AuraTick = function(on)
		tickAt = on and GetTime() or nil
		buffsDone, debuffsDone = false, false
	end
	-- Ваш эффект с этим номером заклинания: true и время окончания (0 — бессрочный) или nil
	MyBuff = function(spellID)
		ScanBuffs()
		local buffName = GetSpellInfo(spellID)
		local i, j = buffById[spellID], buffName and buffByName[buffName]
		if j and (not i or j < i) then i = j end -- первый в списке, как при переборе
		if i then return true, buffExp[i] or 0 end
	end
	-- Ваш дебафф на цели: true и сколько секунд осталось (nil — бессрочный)
	HasMyDebuff = function(name)
		ScanDebuffs()
		local expires = myDebuff[name]
		if not expires then return false end
		return true, (expires > 0) and (expires - GetTime()) or nil
	end
end

-- Благословение могущества (обычное или великое): с ним Боевой крик не применяется
local function MightBlessed()
	return MyBuff(19740) or MyBuff(25782)
end

local function PlayerRage()
	return UnitPower and UnitPower("player", 1) or UnitMana("player")
end

-- Стоимость в ярости из клиента или nil
local function RageCost(name)
	local cost = select(4, GetSpellInfo(name))
	if cost and cost > 0 then return cost end
end

-- Сколько ярости есть из нужной: "3/5" или "" (если стоимость неизвестна)
local function RageText(name)
	local cost = RageCost(name)
	return cost and (PlayerRage() .. "/" .. cost) or ""
end

-- Условие способности выполнено (даже если не хватает ярости) и не хватает ли ярости.
-- Ярость проверяем и сами: IsUsableSpell на сервере может сообщать о нехватке неточно.
local function ProcState(name)
	local usable, noMana = IsUsableSpell(name)
	local ready = (usable or noMana) and true or false
	local cost = RageCost(name)
	if ready and cost and PlayerRage() < cost then noMana = true end
	return ready, noMana and true or false
end

-- Изучено ли заклинание: название и значок или nil. Вызывается десятки раз за проверку, поэтому
-- ответ запоминается до смены книги заклинаний (изучение, таланты, вход в мир)
local Known
do
	local cache = {} -- номер -> { название, значок } или false (не изучено)
	local watch = CreateFrame("Frame")
	watch:RegisterEvent("SPELLS_CHANGED")
	watch:RegisterEvent("LEARNED_SPELL_IN_TAB")
	watch:RegisterEvent("PLAYER_TALENT_UPDATE")
	watch:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED")
	watch:RegisterEvent("PLAYER_ENTERING_WORLD")
	watch:SetScript("OnEvent", function() wipe(cache) end)
	Known = function(spellID)
		local c = cache[spellID]
		if c == nil then
			local name, _, texture = GetSpellInfo(spellID)
			c = (name and GetSpellInfo(name)) and { name, texture } or false -- есть в книге заклинаний
			cache[spellID] = c
		end
		if c then return c[1], c[2] end
	end
end

----------------------------------------------------------------------------------------------
-- Особые условия показа (поле cond в PROCS и REGULAR)
local fearNames
local function InGroup()
	return (GetNumRaidMembers() or 0) > 0 or (GetNumPartyMembers() or 0) > 0
end
-- Метки участников группы или рейда, кроме вас: fn(unit); вернула true — перебор останавливается
local function EachGroupUnit(fn)
	local raid = GetNumRaidMembers() or 0
	if raid > 0 then
		for i = 1, raid do
			local u = "raid" .. i
			if UnitExists(u) and not UnitIsUnit(u, "player") and fn(u) then return true end
		end
	else
		for i = 1, GetNumPartyMembers() or 0 do
			if fn("party" .. i) then return true end
		end
	end
	return false
end
-- Готово и цель рядом (~10 м): для ударов по площади
local function ReadyNear(spellID)
	local n = Known(spellID)
	return n and not CooldownOf(n) and CheckInteractDistance("target", 3) and true or false
end
-- Короткий бой: обычная цель заметно ниже вас по уровню
local function LowTarget()
	local lvl = UnitLevel("target")
	local c = UnitClassification("target")
	return lvl and lvl > 0 and (c == "normal" or c == "trivial" or c == "minus")
		and UnitLevel("player") - lvl >= LOW_LEVEL_DIFF
end

local function TargetPct()
	local max = UnitHealthMax("target")
	return (max and max > 0) and (UnitHealth("target") / max * 100) or 100
end

do -- однократно: убрать из ProcAlertDB данные прежнего сбора для оценки Казни
	local f = CreateFrame("Frame")
	f:RegisterEvent("ADDON_LOADED")
	f:SetScript("OnEvent", function(self, _, addon)
		if addon ~= "ProcAlert" then return end
		self:UnregisterEvent("ADDON_LOADED")
		if ProcAlertDB then ProcAlertDB.mobPct, ProcAlertDB.exec, ProcAlertDB.rush, ProcAlertDB.mode, ProcAlertDB.minimapAngle = nil, nil, nil, nil, nil end
	end)
end

-- Щита нет: способности со щитом (needShield) показываем со значком щита — макрос сначала наденет сет
local function NoShield()
	local link = GetInventoryItemLink("player", 17)
	return not (link and select(9, GetItemInfo(link)) == "INVTYPE_SHIELD")
end

-- Ветка талантов: где больше всего очков (1 — Оружие, 2 — Неистовство, 3 — Защита) или nil.
-- Пересчитывается при смене талантов и спека
local SPEC_KEYS = { "arms", "fury", "prot" }
local Spec
do
	local cached
	local w = CreateFrame("Frame")
	for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED", "CHARACTER_POINTS_CHANGED" }) do
		w:RegisterEvent(ev)
	end
	w:SetScript("OnEvent", function() cached = nil end)
	Spec = function()
		if cached == nil then
			cached = false
			local best = 0
			for i = 1, 3 do
				local _, _, points = GetTalentTabInfo(i)
				if points and points > best then best, cached = points, SPEC_KEYS[i] end
			end
		end
		return cached or nil
	end
end

-- Ветки, в которых Кровопускание не показываем совсем
local NO_REND = { prot = true }
local function RendOff() return NO_REND[Spec() or ""] or false end

-- Дебаффы, которые держим на цели (по ветке): висят — на цели с отсчётом, меньше REND_REFRESH с —
-- мигают; нет на цели — иконка в срабатываниях
local TRACKED = {
	arms = { 772 }, -- Кровопускание
}
local function Tracking(spellID) -- держим ли этот дебафф сейчас
	local list = TRACKED[Spec() or ""]
	if not list then return false end
	for _, id in ipairs(list) do
		if id == spellID then return true end
	end
	return false
end
-- Названия отслеживаемых сейчас дебаффов (для мигания на цели) или nil, если для ветки не задано
local TrackedNames
do
	local sets = {}
	TrackedNames = function()
		local spec = Spec()
		local list = TRACKED[spec or ""]
		if not list then return nil end
		if not sets[spec] then
			local set = {}
			for _, id in ipairs(list) do
				local n = GetSpellInfo(id)
				if n then set[n] = true end
			end
			sets[spec] = set
		end
		return sets[spec]
	end
end

-- Связка Размашистые удары + Вихрь клинков: оба готовы, боевая / берсерка, в бою, рядом от COMBO_ENEMIES врагов
local COMBO_ENEMIES = 2
local function ComboReady()
	local ss, bs = Known(12328), Known(46924)
	if not (ss and bs) then return false end
	local st = CurrentStance()
	if st ~= BATTLE and st ~= BERSERKER then return false end
	if CooldownOf(ss) or CooldownOf(bs) or MyBuff(12328) or MyBuff(46924) then return false end
	return UnitAffectingCombat("player") and HasEnemyTarget() and MeleeEnemies() >= COMBO_ENEMIES or false
end

local CONDS = {
	KickOnCdCast = function() -- цель кастует, а Зуботычина или Удар щитом на перезарядке
		if not (UnitCastingInfo("target") or UnitChannelInfo("target")) then return false end
		for _, id in ipairs({ 6552, 72 }) do
			local n = Known(id)
			if n and CooldownOf(n) then return true end
		end
		return false
	end,
	SweepActive = function() return MyBuff(12328) and true or false end, -- висят Размашистые удары
	SwordBoard = function() return MyBuff(50227) and true or false end, -- «Щит и меч»: Мощный удар щитом бесплатно
	DevastateFill = function()
		if Spec() ~= "prot" or not Known(20243) then return false end
		local ss = Known(23922)
		if ss and not CooldownOf(ss) and IsUsableSpell(ss) then return false end -- Мощный удар щитом готов
		local rev = Known(6572)
		if rev and not CooldownOf(rev) and IsUsableSpell(rev) then return false end -- Реванш готов
		if ReadyNear(46968) then return false end -- Ударная волна готова (Удар грома не мешает)
		return true
	end,
	ThunderProc = function() return Spec() == "prot" and ReadyNear(6343) end,
	ShockwaveProc = function() return ReadyNear(46968) end,
	ShieldSlamProc = function()
		local ss = Known(23922)
		if not ss or CooldownOf(ss) then return false end
		if MyBuff(50227) then return IsUsableSpell(ss) and true or false end -- «Щит и меч»: ярость не нужна
		return IsUsableSpell(ss) and PlayerRage() >= (RageCost(ss) or 20) and true or false -- без щита клиент считает удар неприменимым
	end,
	BloodthirstProc = function()
		if Spec() ~= "arms" then return false end -- другие ветки пока не настроены
		local bt = Known(23881)
		return bt and not CooldownOf(bt) and true or false
	end,
	BladestormReady = function()
		local bs = Known(46924)
		return bs and not CooldownOf(bs) and not MyBuff(46924) and UnitAffectingCombat("player") and not ComboReady()
			and PlayerRage() >= (RageCost(bs) or 0) -- только когда ярости хватает
			and CheckInteractDistance("target", 3) and true or false -- цель рядом (~10 м)
	end,
	WhirlwindReady = function()
		local ww = Known(1680)
		return ww and not CooldownOf(ww) and true or false
	end,
	RendOk = function() return not RendOff() end,
	RendProc = function() -- на слабых мобах (LowTarget) Кровопускание не нужно
		if RendOff() then return false end
		local rend = Known(772)
		if not rend or HasMyDebuff(rend) then return false end
		local tracked = Tracking(772)
		if CurrentStance() == DEFENSIVE and not tracked then return false end
		return not LowTarget()
	end,
	MortalProc = function()
		local ms = Known(12294)
		if not ms then return false end
		if CooldownOf(ms) then return false end
		local cost = RageCost(ms)
		if cost and PlayerRage() < cost then return false end -- в любой стойке: только когда ярости хватает
		local stance = CurrentStance()
		if stance == BATTLE then
			-- Кровопускание нужно: Смертельный — только если ярости хватает на оба
			-- (то же условие, что RendProc: CONDS внутри своей же таблицы ещё не виден)
			local rend = not RendOff() and Known(772)
			if rend and not LowTarget() and not HasMyDebuff(rend) then
				return PlayerRage() >= (RageCost(ms) or 0) + (RageCost(rend) or 0)
			end
			return true
		end
		if stance ~= DEFENSIVE then return true end
		local rev = Known(6572) -- Реванш доступен — сначала он
		if rev and not CooldownOf(rev) and IsUsableSpell(rev) then return false end
		local ss = Known(23922)
		if ss then
			local usable, noMana = IsUsableSpell(ss) -- без щита Мощный удар щитом не применить
			if usable or noMana then
				local start, duration = CooldownOf(ss)
				if not start or start + duration - GetTime() <= SLAM_WAIT then return false end
			end
		end
		return true
	end,
	Feared = function()
		if not fearNames then
			fearNames = {}
			for _, id in ipairs(FEAR_SPELLS) do
				local n = GetSpellInfo(id)
				if n then fearNames[n] = true end
			end
		end
		for i = 1, 40 do
			local name = UnitDebuff("player", i)
			if not name then return false end
			if fearNames[name] then return true end
		end
		return false
	end,
	ShieldWallProc = function()
		local sw = Known(871)
		if not sw or CooldownOf(sw) or MyBuff(871) or not UnitAffectingCombat("player") then return false end
		local max = UnitHealthMax("player")
		if not max or max <= 0 or UnitIsDeadOrGhost("player") then return false end
		local hp = UnitHealth("player") / max
		return hp < DEF_HEALTH
	end,
	ShieldBlockProc = function()
		local sb = Known(2565)
		if not sb or CooldownOf(sb) or MyBuff(2565) then return false end
		return UnitAffectingCombat("player") and UnitExists("targettarget") and UnitIsUnit("targettarget", "player") and true or false
	end,
	RecklessProc = function()
		local r = Known(1719)
		if not r or CooldownOf(r) or MyBuff(1719) or not UnitAffectingCombat("player") then return false end
		local c = UnitClassification("target") -- элитка / босс — весь бой
		if c == "worldboss" or c == "elite" or c == "rareelite" then return true end
		local exec = Known(5308) -- иначе только в фазе Казни и при ярости на неё
		return exec and TargetPct() <= EXECUTE_PCT and PlayerRage() >= (RageCost(exec) or 0) and true or false
	end,
	NotOnMe = function()
		return InGroup() and UnitAffectingCombat("target") and UnitExists("targettarget")
			and not UnitIsUnit("targettarget", "player") and UnitIsFriend("player", "targettarget")
	end,
	InterveneProc = function()
		local iv = Known(3411)
		if not iv or CooldownOf(iv) then return false end
		if not (InGroup() and UnitAffectingCombat("target") and UnitExists("targettarget")
			and not UnitIsUnit("targettarget", "player") and UnitIsFriend("player", "targettarget")) then return false end
		local taunt = Known(355)
		if taunt and not CooldownOf(taunt) then return false end -- сначала Провокация
		return IsSpellInRange(iv, "targettarget") ~= 0
	end,
	NoVigilance = function()
		local vig = Known(50720)
		if not vig or CooldownOf(vig) or not InGroup() or UnitIsDeadOrGhost("player") then return false end
		return not EachGroupUnit(function(u)
			local name, _, _, _, _, _, _, caster = UnitBuff(u, vig)
			return name and caster == "player"
		end)
	end,
	NoShout = function()
		if not (UnitAffectingCombat("player") or HasEnemyTarget()) then return false end
		if MyBuff(469) then return false end
		-- под благословением могущества нужен только Командирский крик
		if MightBlessed() then return Known(469) and true or false end
		return not MyBuff(6673)
	end,
}

-- Сколько ярости нужно, чтобы показать удар-«сброс» name
local function DumpRage(name)
	if ProcAlertDB and ProcAlertDB.hsRage then return ProcAlertDB.hsRage end
	local reserve = 0
	for _, r in ipairs(RESERVE_SPELLS) do
		local n = StanceAllows(r.stances) and Known(r.id)
		if n and r.proc then
			local usable, noMana = IsUsableSpell(n) -- условие сработало (ярости может и не хватать)
			if not (usable or noMana) then n = nil end
		end
		if n and r.rend then
			local has, left = HasMyDebuff(n)
			if has and not (left and left < REND_RESERVE) then n = nil end -- висит — запас на него не нужен
			if LowTarget() or RendOff() then n = nil end -- на слабых мобах и в «Защите» не нужно
		end
		local cost = n and RageCost(n)
		if cost and cost > reserve then reserve = cost end
	end
	return (name and RageCost(name) or 0) + reserve
end

-- Обычный удар: можно применить прямо сейчас
local function RegularReady(name, r)
	if not StanceAllows(r.stances) then return false end
	if r.cond and not CONDS[r.cond]() then return false end
	local stance = CurrentStance()
	local saving = TargetPct() <= EXECUTE_PCT + SAVE_PCT and (stance == BATTLE or stance == BERSERKER)
		and Known(5308) and not LowTarget() -- скоро Казнь: ярость копим на неё (не на слабых мобах)
	if r.longFight and LowTarget() then return false end -- моб умрёт раньше, чем это отработает
	if r.saveExec and saving then return false end
	if DUMP_SPELLS[r.id] then
		if PlayerRage() < DumpRage(name) then return false end
		if saving then return false end
	end
	if not IsUsableSpell(name) and not (r.needShield and NoShield()) and not r.anyStance then return false end -- не хватает ярости
	if CooldownOf(name) then return false end
	if IsSpellInRange(name, "target") == 0 then return false end
	if r.skipDebuff and HasMyDebuff(name) then return false end
	return true
end

-- Какую способность показать для записи: без alts — саму; с alts — первую изученную и
-- готовую (без перезарядки и применимую), иначе первую изученную. "shout" — крик,
-- которым вы пользовались последним (по умолчанию Боевой); под благословением могущества — Командирский
local Resolve
do
	local MIGHT, BATTLE_FIRST, COMMAND_FIRST = { 469 }, { 6673, 469 }, { 469, 6673 } -- без новых таблиц на каждой проверке
	Resolve = function(e)
		if not e.alts then return Known(e.id) end
		local list = e.alts
		if list[1] == "shout" then
			if MightBlessed() then
				list = MIGHT
			else
				list = (ProcAlertDB and ProcAlertDB.shout == 469) and COMMAND_FIRST or BATTLE_FIRST
			end
		end
		local firstName, firstTex
		for _, id in ipairs(list) do
			local name, texture = Known(id)
			if name then
				local usable, noMana = IsUsableSpell(name)
				if not CooldownOf(name) and (usable or noMana) then return name, texture end
				firstName, firstTex = firstName or name, firstTex or texture
			end
		end
		return firstName, firstTex
	end
end

----------------------------------------------------------------------------------------------
-- Защитные способности: все изученные из DEFENSIVE_CDS — в ряду прерываний сверху, того же размера.
-- Яркая — можно применить, синеватая — не хватает ярости, серая с «часами» — перезарядка
-- или нельзя применить (например, нет щита)
local defTestUntil = 0

local function LowHealth()
	local max = UnitHealthMax("player")
	return max and max > 0 and not UnitIsDeadOrGhost("player") and UnitHealth("player") / max < DEF_HEALTH
end

local function UpdateDefensive()
	local test = GetTime() < defTestUntil
	local active = test or (DefEnabled() and CurrentStance() == DEFENSIVE and LowHealth())
	for _, spellID in ipairs(DEFENSIVE_CDS) do
		local name, texture = Known(spellID)
		local f = kickRow.bySpell[spellID]
		-- Глухая оборона на перезарядке не показывается
		local hidden = spellID == 871 and not test and name and CooldownOf(name)
		if name and active and not hidden then
			f = f or AddItem(kickRow, spellID, name, texture, true)
			f.removing = false
			SetItemCooldown(f, CooldownOf(name))
			local usable, noMana = IsUsableSpell(name)
			f.noMana = (noMana and not test) and true or false
			f.blocked = not test and not (usable or noMana)
		elseif f then
			f.removing = true
		end
	end
	-- Безудержное восстановление: при здоровье < ER_HEALTH в любой стойке, только когда его можно
	-- включить (вы в исступлении, ярости хватает) и оно не на перезарядке
	-- (в верхнем ряду, с защитными)
	local er, erTex = Known(55694)
	local f = kickRow.bySpell[55694]
	local max = UnitHealthMax("player")
	local erLow = max and max > 0 and not UnitIsDeadOrGhost("player") and UnitHealth("player") / max < ER_HEALTH
	local erUsable, erNoMana
	if er then erUsable, erNoMana = IsUsableSpell(er) end
	local erReady = er and (test or (DefEnabled() and erLow and (erUsable or erNoMana) and not CooldownOf(er)))
	if f and f.expiresAt then return end -- /pa test
	if erReady then
		f = f or AddItem(kickRow, 55694, er, erTex, true)
		f.removing = false
		local cost = RageCost(er) or 15
		f.noMana = not test and PlayerRage() < cost -- исступление есть, ярость ещё копится — синеватое
		f.rage:SetText(f.noMana and (PlayerRage() .. "/" .. cost) or "")
	elseif f then
		f.removing = true
	end
	-- Здоровье < DEF_HEALTH, исступления нет: связка Кровавая ярость + Безудержное восстановление,
	-- а если Кровавая ярость на перезарядке — Ярость берсерка + Безудержное восстановление
	local pair, pairTex, gain
	if er and not test and DefEnabled() and LowHealth() and not CooldownOf(er) then
		local usable, noMana = IsUsableSpell(er)
		if not (usable or noMana) then
			local br, brTex = Known(2687)
			if br and not CooldownOf(br) then pair, pairTex, gain = br, brTex, 10
			else
				local bz, bzTex = Known(18499)
				if bz and not CooldownOf(bz) then pair, pairTex, gain = bz, bzTex, 0 end
			end
		end
	end
	local a, b = kickRow.bySpell[ER_PAIR], kickRow.bySpell[ER_COMBO]
	if pair then
		a = a or AddItem(kickRow, ER_PAIR, pair, pairTex, true)
		a.removing = false
		if a.spellName ~= pair then a.spellName = pair a.icon:SetTexture(pairTex) a.key:SetText(FindKey(pair) or "") end
		b = b or AddItem(kickRow, ER_COMBO, er, erTex, true)
		b.removing = false
		local cost = RageCost(er) or 15
		b.noMana = PlayerRage() + gain < cost -- Кровавая ярость сразу даёт 10 ярости
		b.rage:SetText(b.noMana and (PlayerRage() .. "/" .. cost) or "")
	else
		if a then a.removing = true end
		if b then b.removing = true end
	end
end

-- Эффекты от вещей (аксессуары, «Использовать» и срабатывания при ударах, зелья): ваши эффекты на вас
-- длительностью до ITEM_BUFF_MAX с, которых нет в книге заклинаний и в талантах. В том же ряду, ключ — минус номер эффекта
local UpdateItemBuffs
do
	local ITEM_BUFF_MAX = 60
	-- эффекты талантов воина с названием не как у таланта: Победа, «Мощный удар!», Исступление
	-- («Разрушительная команда»), глифы Реванша и Блока щитом
	local NOT_ITEM = { [32216] = true, [46916] = true, [57518] = true, [57519] = true, [57520] = true,
		[57521] = true, [57522] = true, [58363] = true, [58374] = true }
	for _, id in ipairs(ACTIVE_BUFFS) do NOT_ITEM[id] = true end
	for _, p in ipairs(PROCS) do if p.buff then NOT_ITEM[p.buff] = true end end
	local talents -- названия талантов
	local w = CreateFrame("Frame")
	for _, e in ipairs({ "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_ENTERING_WORLD" }) do w:RegisterEvent(e) end
	w:SetScript("OnEvent", function() talents = nil end)
	local seen = {}
	UpdateItemBuffs = function()
		if not talents then
			talents = {}
			for tab = 1, GetNumTalentTabs() or 0 do
				for i = 1, GetNumTalents(tab) or 0 do
					local tn = GetTalentInfo(tab, i)
					if tn then talents[tn] = true end
				end
			end
		end
		local now = GetTime()
		wipe(seen)
		for i = 1, 40 do
			local name, _, icon, _, _, duration, expires, caster, _, _, spellId = UnitBuff("player", i)
			if not name then break end
			if spellId and caster == "player" and duration and duration > 0 and duration <= ITEM_BUFF_MAX
				and expires and expires > now and not NOT_ITEM[spellId] and not talents[name]
				and not GetSpellInfo(name) then -- GetSpellInfo(название) — только для заклинаний из книги
				local key = -spellId
				seen[key] = true
				local f = kickRow.bySpell[key]
				if not f then
					f = AddItem(kickRow, key, name, icon, true)
					f.active = true
					f.key:SetText("")
				end
				f.removing = false
				f.buffExpires = expires
			end
		end
		for key, f in pairs(kickRow.bySpell) do
			if f.itemBuff and not seen[key] then f.removing = true end
		end
		for key in pairs(seen) do kickRow.bySpell[key].itemBuff = true end
	end
end

-- Действующие эффекты (ACTIVE_BUFFS): в ряду прерываний, ключ — минус номер заклинания
-- (сама способность может стоять там же как защитная или прерывание)
local function UpdateActive()
	UpdateItemBuffs()
	for _, spellID in ipairs(ACTIVE_BUFFS) do
		local key = -spellID
		local f = kickRow.bySpell[key]
		local name, texture = Known(spellID)
		local has, expires
		if name then has, expires = MyBuff(spellID) end
		if has and expires > 0 then
			if not f then
				f = AddItem(kickRow, key, name, texture, true)
				f.active = true
				f.key:SetText("")
			end
			f.removing = false
			f.buffExpires = expires
		elseif f then
			f.removing = true
		end
	end
end

----------------------------------------------------------------------------------------------
-- Мои КД: колонка слева — ваши способности на перезарядке, у которых базовая
-- перезарядка (из подсказки, без талантов) от CD_MIN с и короче CD_MAX с; сверху те, что готовы раньше. Применили способность из рядов в центре — её значок
-- плавно улетает в колонку на своё место. Список — из книги заклинаний (по названию, без пассивных). /pa cds
local MyCdsDebug -- /pa cds ? — что колонка видит (задаётся ниже)
;(function()
local CD_MIN = 6       -- базовая перезарядка короче — не показываем (стойки, короткие удары)
local CD_MAX = 300     -- не короче — не показываем (Глухая оборона, Безрассудство, профессии)
-- базовая перезарядка способностей, которую таланты сокращают ниже CD_MIN (на случай, если подсказка
-- её не даёт или показывает уже с талантом)
local KNOWN_BASE = { [12294] = 6 } -- Смертельный удар: 6 с, «Улучшенный смертельный удар» — 5 с
-- ячейки надетых вещей, чьи перезарядки показываем (любой длины): шея, пояс, перчатки, кольца, аксессуары, плащ
local ITEM_SLOTS = { 13, 14, 2, 11, 12, 15, 10, 6 }
local SIZE, GAP = 44, 8 -- размер, расстояние между значками
local MAX = 10
local frame = CreateFrame("Frame", "ProcAlertMyCDs", UIParent) -- точка отсчёта колонки, не двигается
frame:SetWidth(1)
frame:SetHeight(1)
frame:SetPoint("CENTER", UIParent, "CENTER", DEF_X, DEF_Y)
frame:SetFrameStrata("LOW")

local book -- { { name, tex }, ... } — пересобирается при изменении книги заклинаний
local ev = CreateFrame("Frame")
for _, e in ipairs({ "SPELLS_CHANGED", "LEARNED_SPELL_IN_TAB", "PLAYER_ENTERING_WORLD" }) do ev:RegisterEvent(e) end
ev:SetScript("OnEvent", function() book = nil end)
-- Базовая перезарядка из подсказки заклинания («Восстановление: 6 сек.»): таланты её не меняют
local tip = CreateFrame("GameTooltip", "ProcAlertScanTip", nil, "GameTooltipTemplate")
local recast -- { { шаблон, множитель }, ... } по строкам клиента
local function BaseCooldown(i)
	if not recast then
		recast = {}
		for _, v in ipairs({ { SPELL_RECAST_TIME_SEC, 1 }, { SPELL_RECAST_TIME_MIN, 60 } }) do
			if v[1] then
				local pat = v[1]:gsub("%%[%d%.]*[gfds]", "\001"):gsub("[%(%)%.%+%-%*%?%[%]%^%$%%]", "%%%0"):gsub("\001", "([%%d%%.,]+)")
				recast[#recast + 1] = { "^" .. pat, v[2] }
			end
		end
	end
	tip:SetOwner(WorldFrame, "ANCHOR_NONE")
	tip:SetSpell(i, BOOKTYPE_SPELL)
	for line = 1, tip:NumLines() do
		for _, side in ipairs({ "Left", "Right" }) do
			local fs = _G["ProcAlertScanTipText" .. side .. line]
			local text = fs and fs:GetText()
			if text then
				for _, r in ipairs(recast) do
					local num = text:match(r[1])
					if num then
						tip:Hide()
						return (tonumber((num:gsub(",", "."))) or 0) * r[2]
					end
				end
			end
		end
	end
	tip:Hide()
end

local function Book()
	if book then return book end
	book = {}
	local seen = {}
	for tab = 1, GetNumSpellTabs() do
		local _, _, offset, num = GetSpellTabInfo(tab)
		for i = offset + 1, offset + num do
			local name = GetSpellName(i, BOOKTYPE_SPELL)
			if name and not seen[name] and not IsPassiveSpell(i, BOOKTYPE_SPELL) then
				seen[name] = true
				local base = BaseCooldown(i)
				for id, sec in pairs(KNOWN_BASE) do
					if GetSpellInfo(id) == name and (base or 0) < sec then base = sec end
				end
				book[#book + 1] = { name = name, tex = GetSpellTexture(i, BOOKTYPE_SPELL), base = base, tip = BaseCooldown(i) }
			end
		end
	end
	return book
end

MyCdsDebug = function()
	for _, s in ipairs(Book()) do
		local start, duration = GetSpellCooldown(s.name)
		if s.base or (duration and duration > GCD_MAX) then
			Print(string.format("%s: база %s (подсказка %s), сейчас %.1f/%.1f", s.name, tostring(s.base), tostring(s.tip),
				(start and start > 0) and (start + duration - GetTime()) or 0, duration or 0))
		end
	end
end

local icons, free = {}, {} -- icons: название -> значок в колонке
local function NewIcon()
	local f = tremove(free)
	if f then return f end
	f = CreateFrame("Frame", nil, frame)
	-- как значок срабатывания: иконка целиком (со своей рамкой), «часы», золотой отсчёт
	f.icon = f:CreateTexture(nil, "ARTWORK")
	f.icon:SetAllPoints(f)
	f.cd = CreateFrame("Cooldown", nil, f)
	f.cd:SetAllPoints(f)
	local over = CreateFrame("Frame", nil, f) -- секунды поверх «часов»
	over:SetAllPoints(f)
	over:SetFrameLevel(f.cd:GetFrameLevel() + 1)
	f.text = over:CreateFontString(nil, "OVERLAY")
	f.text:SetFont("Fonts\\FRIZQT__.TTF", math.floor(SIZE * 0.4), "THICKOUTLINE")
	f.text:SetPoint("CENTER", f, "CENTER", 0, 0)
	f.text:SetTextColor(1, 0.85, 0)
	return f
end

-- Значок бинта из сумок (первый, где в названии «бинт»); сумки перебираются при их изменении
local bandageTex, bagsChanged = nil, true
local bagWatch = CreateFrame("Frame")
bagWatch:RegisterEvent("BAG_UPDATE")
bagWatch:SetScript("OnEvent", function() bagsChanged = true end)
local function BandageTex()
	if bagsChanged then
		bagsChanged, bandageTex = false, nil
		for bag = 0, 4 do
			for slot = 1, GetContainerNumSlots(bag) or 0 do
				local link = GetContainerItemLink(bag, slot)
				local name = link and GetItemInfo(link)
				if name and (name:find("Бинт") or name:find("бинт")) then
					bandageTex = GetContainerItemInfo(bag, slot)
					return bandageTex
				end
			end
		end
	end
	return bandageTex
end

-- Значок этой способности в рядах в центре (срабатывания, удары, прерывания), если виден
local function Source(name)
	for _, row in ipairs(rows) do
		for _, it in ipairs(row.items) do
			if it.spellName == name and (it.alpha or 0) > 0.05 and not it.expiresAt and not it.active then return it end
		end
	end
end

local list, pool = {}, {} -- без новых таблиц на каждой проверке
local lastCd = {} -- название -> { начало, длительность } последней настоящей перезарядки
local function ByLeft(a, b) return a.left < b.left end
local TEST_LEFT = { 8, 25, 70, 190 }
local t = 0
local tick = CreateFrame("Frame")
tick:SetScript("OnUpdate", function(_, elapsed)
	-- каждый кадр: значки плывут к своим местам, размер — к SIZE, появление и исчезновение
	local k = math.min(1, elapsed * SLIDE_SPEED)
	for name, f in pairs(icons) do
		f.x = f.x + (f.tx - f.x) * k
		f.y = f.y + (f.ty - f.y) * k
		f.size = f.size + (SIZE - f.size) * k
		if math.abs(f.tx - f.x) < 0.05 then f.x = f.tx end -- доехал — дальше точку не трогаем:
		if math.abs(f.ty - f.y) < 0.05 then f.y = f.ty end -- «часы» при перестановке каждый кадр мерцают
		if math.abs(SIZE - f.size) < 0.05 then f.size = SIZE end
		if f.placedX ~= f.x or f.placedY ~= f.y then
			f.placedX, f.placedY = f.x, f.y
			f:ClearAllPoints()
			f:SetPoint("CENTER", frame, "CENTER", f.x, f.y)
		end
		if f.placedSize ~= f.size then
			f.placedSize = f.size
			f:SetWidth(f.size)
			f:SetHeight(f.size)
		end
		local target = f.gone and 0 or 1
		local step = elapsed / (f.gone and FADE_OUT or FADE_IN)
		f.alpha = f.alpha < target and math.min(target, f.alpha + step) or math.max(target, f.alpha - step)
		f:SetAlpha(f.alpha)
		-- отсчёт, как у срабатываний: только секунды: от 2 с — целые, меньше — десятые; в конце мигает
		local left = f.start and (f.start + f.duration - GetTime()) or 0
		local shown = left >= 2 and math.floor(left + 0.5)
			or (-1 - math.floor(math.max(left, 0) * 10 + 0.5))
		if f.shown ~= shown then
			f.shown = shown
			f.text:SetText(shown > 0 and tostring(shown)
				or string.format("%.1f", (-1 - shown) / 10))
		end
		f.icon:SetAlpha((not f.gone and left < BLINK_TIME) and (0.55 + 0.45 * math.abs(math.sin(GetTime() * 8))) or 1)
		if f.gone and f.alpha <= 0 then
			f:Hide()
			icons[name] = nil
			free[#free + 1] = f
		end
	end

	t = t + elapsed
	if t < CHECK_INTERVAL then return end
	t = 0
	local now = GetTime()
	local n = 0
	wipe(list)
	if not (ProcAlertDB and ProcAlertDB.cds == false) then
		local test = now < defTestUntil
		for _, s in ipairs(Book()) do
			local start, duration
			if test then
				-- пример: только способности, которые правда попадают в колонку (базовая перезарядка в пределах);
				-- время — от начала теста, не от «сейчас»: иначе «часы» перезапускаются каждую проверку
				local left = TEST_LEFT[n + 1]
				if left and s.base and s.base >= CD_MIN and s.base < CD_MAX then
					duration = s.base
					left = math.min(left, duration - 1)
					start = defTestUntil - TEST_TIME - 2 - (duration - left)
				end
			else
				local enable
				start, duration, enable = GetSpellCooldown(s.name)
				-- по базовой перезарядке (нет в подсказке — по текущей); общую (GCD) не считаем
				local base = s.base or duration
				if start and start > 0 and enable ~= 0 and duration > GCD_MAX and base and base >= CD_MIN and base < CD_MAX then
					lastCd[s.name] = lastCd[s.name] or {}
					lastCd[s.name][1], lastCd[s.name][2] = start, duration
				else
					-- в конце перезарядки игра может отдать вместо неё общую (GCD) — держим запомненную,
					-- иначе значок гаснет и появляется снова (мигает)
					local c = lastCd[s.name]
					if c and c[1] + c[2] > now and (start or 0) > 0 and (duration or 0) <= GCD_MAX then
						start, duration = c[1], c[2]
					else
						start = nil
						lastCd[s.name] = nil
					end
				end
			end
			if start then
				n = n + 1
				local e = pool[n] or {}
				pool[n] = e
				e.name, e.tex, e.start, e.duration, e.left = s.name, s.tex, start, duration, start + duration - now
				list[n] = e
			end
		end
		-- ваш бинт: по эффекту «Недавняя перевязка» на вас (пока висит — бинтоваться нельзя)
		local bn = not test and GetSpellInfo(11196)
		if bn then
			local _, _, dtex, _, _, dur, expires = UnitDebuff("player", bn)
			if dur and dur > 0 and expires and expires > now then
				n = n + 1
				local e = pool[n] or {}
				pool[n] = e
				e.name, e.tex, e.start, e.duration, e.left = bn, BandageTex() or dtex, expires - dur, dur, expires - now
				list[n] = e
			end
		end
		-- надетые вещи с «Использовать»: аксессуары (шея, кольца, аксессуары, плащ), а также пояс и перчатки
		if not test then
			for _, slot in ipairs(ITEM_SLOTS) do
				local start, duration, enable = GetInventoryItemCooldown("player", slot)
				local link = start and start > 0 and enable ~= 0 and duration > GCD_MAX and GetInventoryItemLink("player", slot)
				local name = link and GetItemInfo(link)
				if name and start + duration > now then
					n = n + 1
					local e = pool[n] or {}
					pool[n] = e
					e.name, e.tex, e.start, e.duration, e.left = name, GetInventoryItemTexture("player", slot), start, duration, start + duration - now
					list[n] = e
				end
			end
		end
		table.sort(list, ByLeft)
	end
	n = math.min(n, MAX)
	local h = n > 0 and (n * SIZE + (n - 1) * GAP) or 0

	local myY = 0 -- колонка по центру экрана по высоте

	for _, f in pairs(icons) do f.keep = false end
	for i = 1, n do
		local e = list[i]
		local ty = myY + h / 2 - SIZE / 2 - (i - 1) * (SIZE + GAP)
		local f = icons[e.name]
		if not f then
			f = NewIcon()
			icons[e.name] = f
			f.icon:SetTexture(e.tex)
			f.start, f.shown, f.placedX, f.placedY, f.placedSize = nil, nil, nil, nil, nil
			local src = Source(e.name)
			if src then -- улетает из центра: значок там гасим сразу, этот стартует с его места и размера
				local sx, sy = src:GetCenter()
				local fx, fy = frame:GetCenter()
				local scale = src:GetEffectiveScale() / frame:GetEffectiveScale()
				f.x, f.y, f.size, f.alpha = sx * scale - fx, sy * scale - fy, src:GetWidth() * scale, 1
				src.alpha = 0
				src:SetAlpha(0)
				src.removing = true
			else
				f.x, f.y, f.size, f.alpha = 0, ty, SIZE, 0
			end
			f:SetAlpha(f.alpha)
			f:Show()
		end
		f.keep, f.gone, f.tx, f.ty = true, false, 0, ty
		-- «часы» перезапускаем, только если перезарядка правда другая (не дрожание чисел)
		if not f.start or math.abs(f.start - e.start) > 0.05 or math.abs(f.duration - e.duration) > 0.05 then
			f.start, f.duration = e.start, e.duration
			f.cd:SetCooldown(e.start, e.duration)
		end
	end
	for _, f in pairs(icons) do
		if not f.keep then f.gone = true end -- перезарядка кончилась — гаснет на месте
	end
end)
end)()

----------------------------------------------------------------------------------------------
-- Уклонения цели (для Превосходства из стойки берсерка) и сколько ярости остаётся при смене стойки
local DODGE_WINDOW = 5 -- сколько секунд после уклонения цели доступно Превосходство
local dodgeAt = 0
local rendMissAt = 0 -- когда ваше Кровопускание по цели не попало
local swing = { at = 0, speed = 0 } -- таймер замаха основной руки
local stanceWatch = CreateFrame("Frame")
stanceWatch:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
stanceWatch:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
local lastRage, lastStance = 0, nil
stanceWatch:SetScript("OnEvent", function(_, event, ...)
	if event == "UPDATE_SHAPESHIFT_FORM" then
		local st = CurrentStance()
		if lastStance and st ~= lastStance then
			-- ярость после смены стойки меньше, чем была: столько и сохраняется
			local now = PlayerRage()
			if lastRage > now then
				ProcAlertDB = ProcAlertDB or {}
				ProcAlertDB.stanceKeep = math.max(ProcAlertDB.stanceKeep or 0, now)
			end
		end
		lastStance = st
		return
	end
	local _, sub, srcGUID, _, _, dstGUID = ...
	if srcGUID ~= UnitGUID("player") then return end
	if sub == "SWING_DAMAGE" or sub == "SWING_MISSED" then
		swing.at, swing.speed = GetTime(), UnitAttackSpeed("player") or 0
		if sub == "SWING_MISSED" and select(9, ...) == "DODGE" and dstGUID == UnitGUID("target") then dodgeAt = GetTime() end
	elseif sub == "SPELL_DAMAGE" or sub == "SPELL_MISSED" then
		local spellName = select(10, ...)
		-- Удар героя и Рассекающий заменяют замах — таймер начинается заново
		if spellName == GetSpellInfo(78) or spellName == GetSpellInfo(845) then
			swing.at, swing.speed = GetTime(), UnitAttackSpeed("player") or 0
		end
		if sub == "SPELL_MISSED" and select(12, ...) == "DODGE" and dstGUID == UnitGUID("target") then dodgeAt = GetTime() end
		if sub == "SPELL_MISSED" and spellName == GetSpellInfo(772) and dstGUID == UnitGUID("target") then rendMissAt = GetTime() end
	end
end)

-- Мигать ли значку Кровопускания: в бою с сильной целью вашего Кровопускания нет REND_FORGOT с
-- (или оно не попало) — отсчёт идёт с начала боя с целью или с момента, когда оно спало
local rendGuid, rendSince = nil, 0
RendAlert = function()
	local guid = UnitGUID("target")
	if not (guid and UnitCanAttack("player", "target") and not UnitIsDead("target") and UnitAffectingCombat("player")) then
		rendGuid = nil
		return false
	end
	local name = not RendOff() and Known(772)
	if not name or LowTarget() then return false end
	local now = GetTime()
	if HasMyDebuff(name) then
		rendGuid, rendSince = guid, now
		return false
	end
	if rendGuid ~= guid then rendGuid, rendSince = guid, now end
	return now - rendSince >= REND_FORGOT or rendMissAt > rendSince
end
local rageWatch = CreateFrame("Frame") -- ярость перед сменой стойки
rageWatch:SetScript("OnUpdate", function() lastRage = PlayerRage() end)

local function StanceKeep() -- сколько ярости сохраняется при смене стойки (по наблюдению; сначала 10)
	return (ProcAlertDB and ProcAlertDB.stanceKeep) or 10
end
local function RageCostOr(name, default) return RageCost(name) or default end

-- Полоска ярости: внизу, под персонажем — над панелью стоек; видна в бою или с враждебной целью.
-- Белая черта — сколько ярости нужно для Удара героя (порог /pa hs), цифра справа — ярость сейчас
local RAGE_W, RAGE_H = 220, 12
local rageBar = CreateFrame("StatusBar", "ProcAlertRageBar", UIParent)
rageBar:SetWidth(RAGE_W)
rageBar:SetHeight(RAGE_H)
rageBar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 200) -- до входа в игру; точное место — ниже
-- Над панелью стоек: нижний край полоски замаха (она под полоской ярости) на RAGE_GAP выше кнопок
-- стоек. Панель стоек может сдвигаться (вторая панель снизу) — ставим заново при входе и смене панелей
do
	local RAGE_GAP = 12
	local BELOW = 14 + 4 -- под полоской ярости: число порога и полоска замаха
	local function Place()
		local stance = ShapeshiftButton1
		local top = stance and stance:IsVisible() and stance:GetTop()
		if top then top = top * stance:GetEffectiveScale() / UIParent:GetEffectiveScale() end
		local y = (top or 120) + RAGE_GAP + BELOW
		rageBar:ClearAllPoints()
		rageBar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, y)
	end
	local f = CreateFrame("Frame")
	f:RegisterEvent("PLAYER_ENTERING_WORLD")
	f:RegisterEvent("UPDATE_SHAPESHIFT_FORMS")
	f:RegisterEvent("ACTIONBAR_SHOWGRID")
	f:RegisterEvent("ACTIONBAR_HIDEGRID")
	f:RegisterEvent("CVAR_UPDATE")
	f:SetScript("OnEvent", Place)
	if UIParent_ManageFramePositions then hooksecurefunc("UIParent_ManageFramePositions", Place) end
end
rageBar:SetFrameStrata("LOW") -- под окнами игры (карта, персонаж и т. п.)
rageBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
rageBar:SetStatusBarColor(0.85, 0.1, 0.1)
rageBar:SetMinMaxValues(0, 100)
rageBar:SetAlpha(0)
rageBar.bg = rageBar:CreateTexture(nil, "BACKGROUND")
rageBar.bg:SetAllPoints(rageBar)
rageBar.bg:SetTexture(0, 0, 0, 0.55)
rageBar.text = rageBar:CreateFontString(nil, "OVERLAY") -- число ярости едет вместе с краем заполнения
rageBar.text:SetFont("Fonts\\FRIZQT__.TTF", 11, "OUTLINE")
rageBar.mark = rageBar:CreateTexture(nil, "OVERLAY") -- порог Удара героя
rageBar.mark:SetWidth(2)
rageBar.mark:SetHeight(RAGE_H + 4)
rageBar.mark:SetTexture(1, 1, 1, 0.9)
rageBar.markText = rageBar:CreateFontString(nil, "OVERLAY") -- число порога под чертой (над полоской — ярость)
rageBar.markText:SetFont("Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
rageBar.markText:SetPoint("TOP", rageBar.mark, "BOTTOM", 0, -1)
rageBar:SetScript("OnUpdate", function(self, elapsed)
	local show = RageBarEnabled() and (UnitAffectingCombat("player") or HasEnemyTarget())
	local a = self:GetAlpha()
	local target = show and 1 or 0
	if a < target then self:SetAlpha(math.min(target, a + elapsed / FADE_IN))
	elseif a > target then self:SetAlpha(math.max(target, a - elapsed / FADE_OUT)) end
	if self:GetAlpha() == 0 then self.markWait = 0 return end
	local max = UnitPowerMax and UnitPowerMax("player", 1) or 100
	if not max or max <= 0 then max = 100 end
	local rage = PlayerRage()
	self:SetMinMaxValues(0, max)
	self:SetValue(rage)
	self.text:SetText(rage)
	-- над краем заполнения (у левого края — не выходит за полоску)
	local edge = math.max(8, RAGE_W * math.min(rage, max) / max)
	if self.textEdge ~= edge then
		self.textEdge = edge
		self.text:ClearAllPoints()
		self.text:SetPoint("BOTTOM", self, "TOPLEFT", edge, 1)
	end
	-- почти полная — полоска мигает красный ↔ жёлтый (ярость скоро начнёт пропадать)
	if rage >= OVERFLOW_RAGE then
		local k = math.abs(math.sin(GetTime() * 5))
		self:SetStatusBarColor(0.85 + 0.15 * k, 0.1 + 0.8 * k, 0.1 + 0.1 * k)
		self.text:SetTextColor(1, 1, 1 - k)
	else
		self:SetStatusBarColor(0.85, 0.1, 0.1)
		self.text:SetTextColor(1, 1, 1)
	end
	-- порог считаем раз в CHECK_INTERVAL: DumpRage перебирает удары, стойку и ослабления цели
	self.markWait = (self.markWait or 0) - elapsed
	if self.markWait > 0 then return end
	self.markWait = CHECK_INTERVAL
	local heroic = Known(78)
	local need = heroic and DumpRage(heroic)
	if need and need > 0 and need < max then
		self.mark:ClearAllPoints()
		self.mark:SetPoint("CENTER", self, "LEFT", RAGE_W * need / max, 0)
		self.mark:Show()
		self.markText:SetText(need)
		self.markText:Show()
	else
		self.mark:Hide()
		self.markText:Hide()
	end
end)

-- Таймер замаха: тонкая полоска под «Яростью» — сколько осталось до следующего удара оружием.
-- Оранжевая — Удар героя / Рассекающий заряжен на этот замах; мигает красным — заряжен, но ярости
-- на него уже не хватает (не пройдёт)
local swingBar = CreateFrame("StatusBar", "ProcAlertSwingBar", UIParent)
swingBar:SetWidth(RAGE_W)
swingBar:SetHeight(4)
swingBar:SetPoint("TOP", rageBar, "BOTTOM", 0, -14) -- под числом порога
swingBar:SetFrameStrata("LOW") -- под окнами игры (карта, персонаж и т. п.)
swingBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
swingBar:SetMinMaxValues(0, 1)
swingBar:SetAlpha(0)
swingBar.bg = swingBar:CreateTexture(nil, "BACKGROUND")
swingBar.bg:SetAllPoints(swingBar)
swingBar.bg:SetTexture(0, 0, 0, 0.55)
swingBar:SetScript("OnUpdate", function(self, elapsed)
	local show = RageBarEnabled() and UnitAffectingCombat("player") and swing.speed > 0
	local a = self:GetAlpha()
	local target = show and 1 or 0
	if a < target then self:SetAlpha(math.min(target, a + elapsed / FADE_IN))
	elseif a > target then self:SetAlpha(math.max(target, a - elapsed / FADE_OUT)) end
	if self:GetAlpha() == 0 then return end
	local p = swing.speed > 0 and math.min(1, (GetTime() - swing.at) / swing.speed) or 0
	self:SetValue(p)
	local queued
	local n = Known(78) -- Удар героя, затем Рассекающий (без таблицы на каждый кадр)
	if n and IsCurrentSpell(n) then queued = n end
	n = Known(845)
	if n and IsCurrentSpell(n) then queued = n end
	if queued then
		local cost = RageCost(queued)
		if cost and PlayerRage() < cost then
			local k = 0.5 + 0.5 * math.abs(math.sin(GetTime() * 8))
			self:SetStatusBarColor(1 * k, 0.1 * k, 0.1 * k)
		else
			self:SetStatusBarColor(1, 0.55, 0.1)
		end
	else
		self:SetStatusBarColor(0.85, 0.85, 0.85)
	end
end)

-- Какой крик вы применили последним — его и напоминать (Боевой или Командирский)
local shoutWatcher = CreateFrame("Frame")
shoutWatcher:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
local SHOUTS = { 6673, 469 } -- без новой таблицы на каждое заклинание
shoutWatcher:SetScript("OnEvent", function(_, _, unit, spellName)
	if unit ~= "player" then return end
	for _, id in ipairs(SHOUTS) do
		if spellName == GetSpellInfo(id) then
			ProcAlertDB = ProcAlertDB or {}
			ProcAlertDB.shout = id
		end
	end
end)

-- Связка от COMBO_ENEMIES врагов рядом: Размашистые удары + Вихрь клинков — два значка рядом в ряду
-- срабатываний под общей золотой пульсирующей рамкой с подложкой; только когда ярости хватает на оба. Отдельные функции: у checker предел на внешние переменные
local COMBO_SS, COMBO_BS = -12328, -46924
local function ComboItem(key, name, tex, need, ready)
	local f = procRow.bySpell[key]
	if f and f.expiresAt then return end -- /pa test
	if ready and name then
		f = f or AddItem(procRow, key, name, tex, true)
		f.removing = false
		f.icon:SetTexture(tex)
		f.noMana = PlayerRage() < need
		f.rage:SetText(f.noMana and (PlayerRage() .. "/" .. need) or "")
		f.badge:Hide()
	elseif f then
		f.removing = true
	end
end
local function ComboProc()
	local ss, ssTex = Known(12328)
	local bs, bsTex = Known(46924)
	local ssCost = ss and RageCost(ss) or 0
	local both = ssCost + (bs and RageCost(bs) or 0)
	local ready = ComboReady() and PlayerRage() >= both -- только когда ярости хватает на оба
	ComboItem(COMBO_SS, ss, ssTex, ssCost, ready)
	ComboItem(COMBO_BS, bs, bsTex, both, ready)
end

-- общая рамка связки: по положению двух значков, каждый кадр
local function ComboBox(row, size, keyA, keyB)
local PAD = COMBO_PAD
local box = CreateFrame("Frame", nil, anchor)
box:SetFrameLevel(anchor:GetFrameLevel())
box:Hide()
-- рамка с закруглёнными углами (как у подсказок), окрашена в золото; подложка — тёмно-золотая
box:SetBackdrop({
	bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 16,
	insets = { left = 4, right = 4, top = 4, bottom = 4 },
})
box:SetBackdropColor(1, 0.82, 0, 0.4) -- золотая подложка
box:SetScript("OnUpdate", function(self)
	local a, b = row.bySpell[keyA], row.bySpell[keyB]
	if not (a and b and a.x and b.x) then self:Hide() return end
	local l = math.min(a.x, b.x) - size / 2 - PAD
	local r = math.max(a.x, b.x) + size / 2 + PAD
	self:ClearAllPoints()
	self:SetPoint("CENTER", anchor, "CENTER", (l + r) / 2, row.y)
	self:SetWidth(r - l)
	self:SetHeight(size + PAD * 2)
	self:SetBackdropBorderColor(1, 0.82, 0, 1)
	self:SetAlpha(math.min(a.alpha or 0, b.alpha or 0))
end)
local watch = CreateFrame("Frame") -- показываем рамку, когда появились оба значка
watch:SetScript("OnUpdate", function()
	if row.bySpell[keyA] and row.bySpell[keyB] then box:Show() end
end)
end
ComboBox(procRow, PROC_SIZE, COMBO_SS, COMBO_BS)
ComboBox(kickRow, KICK_SIZE, ER_PAIR, ER_COMBO)

-- Ярость, которая останется после смены стойки: талант «Тактическое превосходство» (по 5 за ранг)
-- или сколько сохранялось по наблюдению (StanceKeep), что больше
local TacticalKeep
do
	local rank
	local w = CreateFrame("Frame")
	for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED", "CHARACTER_POINTS_CHANGED" }) do
		w:RegisterEvent(ev)
	end
	w:SetScript("OnEvent", function() rank = nil end)
	TacticalKeep = function()
		if not rank then
			rank = 0
			local want = GetSpellInfo(12295)
			for tab = 1, GetNumTalentTabs() do
				for i = 1, GetNumTalents(tab) do
					local name, _, _, _, r = GetTalentInfo(tab, i)
					if name and name == want then rank = r or 0 end
				end
			end
		end
		return math.max(rank * 5, (ProcAlertDB and ProcAlertDB.stanceKeep) or 0)
	end
end

-- Обезоруживание (только PvP — цель игрок): с оружием рядом, не обезоружена, готово. В оборонительной —
-- без значка, в другой стойке — со значком оборонительной (если ярости хватит после смены стойки).
-- Оружие — по осмотру (правая рука). Отдельная функция: у checker предел на внешние переменные
local DISARM_KEY = -676
local DisarmProc
do
	local inspected
	local w = CreateFrame("Frame")
	w:RegisterEvent("PLAYER_TARGET_CHANGED")
	w:SetScript("OnEvent", function() inspected = nil end)
	local function HasWeapon()
		if UnitIsPlayer("target") then
			if GetInventoryItemTexture("target", 16) then return true end
			local guid = UnitGUID("target")
			if inspected ~= guid and CanInspect("target") and CheckInteractDistance("target", 1)
				and not (InspectFrame and InspectFrame:IsShown()) then
				inspected = guid
				NotifyInspect("target")
			end
		end
		return false
	end
	DisarmProc = function(enemy)
		local f = procRow.bySpell[DISARM_KEY]
		if f and f.expiresAt then return end -- /pa test
		local name, texture = Known(676)
		local inDef = CurrentStance() == DEFENSIVE
		local cost = name and (RageCost(name) or 15) or 0
		local show = enemy and name and not CooldownOf(name) and not UnitDebuff("target", name)
			and (inDef or (Known(STANCE_SPELLS[DEFENSIVE]) and math.min(PlayerRage(), TacticalKeep()) >= cost))
			and CheckInteractDistance("target", 3) and HasWeapon()
		if not show then
			if f then f.removing = true end
			return
		end
		f = f or AddItem(procRow, DISARM_KEY, name, texture, true)
		f.removing = false
		f.blocked = false
		f.noMana = inDef and PlayerRage() < cost
		f.rage:SetText(f.noMana and RageText(name) or "")
		if inDef then
			f.badge:Hide()
		else
			f.badge:SetTexture(select(3, GetSpellInfo(STANCE_SPELLS[DEFENSIVE])))
			f.badge:Show()
		end
	end
end

-- Рывок / Перехват: всегда в ряду срабатываний при враждебной цели. В стойке берсерка — Перехват,
-- в остальных — Рывок; Рывок на перезарядке, а Перехват готов и ярости на него хватит после смены
-- стойки (TacticalKeep) — Перехват со значком стойки берсерка (макрос сменит). Серый — нельзя сейчас
-- (далеко, ближе 8 м, перезарядка, бой, стойка); можно — золотая пульсирующая рамка; не хватает
-- ярости — синеватый. Отдельная функция: у checker предел на внешние переменные
local GAP_KEY = -100
-- Сокрушающий бросок против Божественного щита и Ледяной глыбы: в боевой — без значка, иначе значок боевой стойки
local SHATTER_KEY = -64382
local SHATTER_BUFFS = { (GetSpellInfo(642)), (GetSpellInfo(45438)) } -- Божественный щит, Ледяная глыба
local function ShatterTarget()
	for _, b in ipairs(SHATTER_BUFFS) do if UnitBuff("target", b) then return true end end
	return false
end
local function ShatterProc(enemy)
	local f = procRow.bySpell[SHATTER_KEY]
	if f and f.expiresAt then return end
	local name, texture = Known(64382)
	local inBattle = CurrentStance() == BATTLE
	local cost = name and (RageCost(name) or 25) or 0
	local show = enemy and name and ShatterTarget() and not CooldownOf(name)
		and IsSpellInRange(name, "target") ~= 0
		and (inBattle or (Known(STANCE_SPELLS[BATTLE]) and math.min(PlayerRage(), TacticalKeep()) >= cost))
	if not show then if f then f.removing = true end return end
	f = f or AddItem(procRow, SHATTER_KEY, name, texture, true)
	f.removing = false
	f.blocked = false
	f.imba = true
	f.noMana = inBattle and PlayerRage() < cost
	f.rage:SetText(f.noMana and RageText(name) or "")
	if inBattle then f.badge:Hide() else
		f.badge:SetTexture(select(3, GetSpellInfo(STANCE_SPELLS[BATTLE]))) f.badge:Show() end
end

local function GapProc(enemy)
	local f = procRow.bySpell[GAP_KEY]
	if f and f.expiresAt then return end -- /pa test
	local name, texture, swap
	local intercept, interceptTex = Known(20252)
	if CurrentStance() == BERSERKER then
		name, texture = intercept, interceptTex
	else
		name, texture = Known(100)
		if (not name or CooldownOf(name)) and intercept and Known(STANCE_SPELLS[BERSERKER]) and not CooldownOf(intercept)
			and math.min(PlayerRage(), TacticalKeep()) >= (RageCost(intercept) or 10) then
			name, texture, swap = intercept, interceptTex, true
		end
	end
	if not (enemy and name) then
		if f then f.removing = true end
		return
	end
	f = f or AddItem(procRow, GAP_KEY, name, texture, true)
	f.removing = false
	f.icon:SetTexture(texture)
	if f.spellName ~= name then f.spellName = name f.key:SetText(FindKey(name) or "") end
	SetItemCooldown(f, CooldownOf(name))
	local usable, noMana = IsUsableSpell(name)
	if swap then usable, noMana = true, false end -- в чужой стойке игра скажет «нельзя»; ярость уже проверена
	local cost = RageCost(name)
	if usable and not swap and cost and PlayerRage() < cost then usable, noMana = false, true end
	local inRange = IsSpellInRange(name, "target") == 1
	local ready = inRange and not f.cdStart
	f.noMana = (ready and noMana) and true or false
	f.blocked = not (ready and (usable or noMana))
	f.imba = (ready and usable) and true or nil
	f.rage:SetText(f.noMana and RageText(name) or "")
	if swap then
		f.badge:SetTexture(select(3, GetSpellInfo(STANCE_SPELLS[BERSERKER])))
		f.badge:Show()
	else
		f.badge:Hide()
	end
	ShatterProc(enemy) -- Сокрушающий бросок против Божественного щита и Ледяной глыбы
	DisarmProc(enemy) -- Обезоруживание (отсюда: у checker предел на внешние переменные)
end

local checker = CreateFrame("Frame")
local elapsedTotal = 0
checker:SetScript("OnUpdate", function(_, elapsed)
	elapsedTotal = elapsedTotal + elapsed
	if elapsedTotal < CHECK_INTERVAL then return end
	elapsedTotal = 0
	AuraTick(true) -- эффекты и ослабления перебираются один раз за проверку
	local enemy = HasEnemyTarget()
	UpdateDefensive()
	UpdateActive()

	-- Казнь и Превосходство показываются по своим срабатываниям, оба сразу (яркие или синеватые — по ярости)
	for _, p in ipairs(PROCS) do
		local spellID = p.id
		local name, texture = Resolve(p)
		if name then
			local ready, noMana, shieldOnly = false, false, false
			local hasBuff, buffExpires
			if p.buff then hasBuff, buffExpires = MyBuff(p.buff) end
			if (enemy or p.anyTarget) and StanceAllows(p.stances) and (hasBuff or not p.buffOnly)
				and (not p.cond or CONDS[p.cond]()) then
				ready, noMana = ProcState(name)
				if p.freeBuff and hasBuff then noMana = false end -- под эффектом удар бесплатный
				if not ready and p.needShield and NoShield() then ready, noMana, shieldOnly = true, false, true end
			end
			local f = procRow.bySpell[spellID]
			if f and f.expiresAt then
				-- иконка из /pa test: не трогаем
			elseif ready then
				if not f and p.sound and (hasBuff or not p.soundBuff)
					and AlertEnabled() and not SoundEnabled() then
					PlaySound("RaidWarning")
				end
				f = f or AddItem(procRow, spellID, name, texture, true)
				f.icon:SetTexture(texture) -- у записей с alts иконка может смениться
				if f.spellName ~= name then f.spellName = name f.key:SetText(FindKey(name) or "") end
				f.removing = false
				f.noMana = noMana
				f.blocked = false
				f.imba = p.glow and CONDS[p.glow]() or nil -- золотая пульсирующая рамка
				f.rage:SetText(noMana and RageText(name) or "")
				if shieldOnly then f.badge:SetTexture(SHIELD_TEX) f.badge:Show() else f.badge:Hide() end
				f.buffExpires = hasBuff and buffExpires or nil
				SetItemCooldown(f, AnyCooldownOf(name))
			elseif f then
				f.removing = true
			end
		end
	end

	GapProc(enemy) -- Рывок / Перехват: всегда, светится, когда можно
	ComboProc() -- связка Размашистые удары + Вихрь клинков от 2 врагов

	-- Превосходство из стойки берсерка: цель уклонилась (5 с) или «Вкус крови» — значок боевой стойки
	-- в углу: перейдите в боевую и бейте. Только если при смене стойки почти не потеряете ярость
	do
		local key = -7384
		local opName, opTex = Known(7384)
		local ready = false
		if enemy and opName and Known(STANCE_SPELLS[BATTLE]) and CurrentStance() == BERSERKER
			and not CooldownOf(opName) and (GetTime() - dodgeAt < DODGE_WINDOW or MyBuff(60503))
			and PlayerRage() <= StanceKeep() + RageCostOr(opName, 5) then
			ready = true
		end
		local f = procRow.bySpell[key]
		if f and f.expiresAt then
			-- /pa test
		elseif ready then
			f = f or AddItem(procRow, key, opName, opTex, true)
			f.removing = false
			f.imba = CONDS.KickOnCdCast() or nil
			f.badge:SetTexture(select(3, GetSpellInfo(STANCE_SPELLS[BATTLE])))
			f.badge:Show()
			local tfb, tfbExp = MyBuff(60503)
			f.buffExpires = tfb and tfbExp or (dodgeAt + DODGE_WINDOW)
		elseif f then
			f.removing = true
		end
	end

	-- Прерывания: чьё заклинание сбивать — цели, иначе фокуса
	local castUnit, castEnds
	for u = 1, 2 do
		local unit = (u == 1) and "target" or "focus"
		if UnitExists(unit) and UnitCanAttack("player", unit) and not UnitIsDead(unit) then
			local name, _, _, _, _, endTime, _, _, notInterruptible = UnitCastingInfo(unit)
			if not name then
				name, _, _, _, _, endTime, _, notInterruptible = UnitChannelInfo(unit)
			end
			if name and not notInterruptible then
				castUnit, castEnds = unit, endTime / 1000
				break
			end
		end
	end
	for _, kk in ipairs(KICKS) do
		local name, texture = Known(kk.id)
		if name then
			local wrongStance = not StanceAllows(kk.stances)
			local ready = castUnit and (kk.anyStance or not wrongStance)
				and (not kk.reflect or UnitIsUnit(castUnit .. "target", "player"))
			local f = kickRow.bySpell[kk.id]
			if f and f.expiresAt then
				-- иконка из /pa test: не трогаем
			elseif ready then
				local usable, noMana = IsUsableSpell(name)
				local cost = RageCost(name)
				if (usable or noMana) and cost and PlayerRage() < cost then usable, noMana = false, true end
				f = f or AddItem(kickRow, kk.id, name, texture, true)
				f.removing = false
				f.noMana = noMana and true or false
				f.rage:SetText(noMana and RageText(name) or "")
				-- серая: нельзя применить (нет щита) или цель далеко
				local shieldOnly = kk.needShield and NoShield()
				local stanceOnly = kk.anyStance and wrongStance
				f.blocked = (not (usable or noMana) and not shieldOnly and not stanceOnly)
					or (not kk.reflect and IsSpellInRange(name, castUnit) == 0)
				if stanceOnly then f.badge:SetTexture(select(3, GetSpellInfo(STANCE_SPELLS[DEFENSIVE]))) f.badge:Show()
				elseif shieldOnly then f.badge:SetTexture(SHIELD_TEX) f.badge:Show() else f.badge:Hide() end
				f.buffExpires = castEnds -- отсчёт: сколько осталось до конца заклинания врага
				SetItemCooldown(f, AnyCooldownOf(name))
			elseif f then
				f.removing = true
			end
		end
	end

	for _, r in ipairs(REGULAR) do
		local name, texture = Resolve(r)
		if name then
			local proc = procRow.bySpell[r.id] -- уже показан крупно в нижнем ряду
			local ready = (enemy or r.anyTarget) and RegularEnabled() and not (proc and not proc.removing) and RegularReady(name, r)
			local f = regularRow.bySpell[r.id]
			if f and f.expiresAt then
				-- иконка из /pa test: не трогаем
			elseif ready then
				f = f or AddItem(regularRow, r.id, name, texture, false)
				local imba = r.imba == true or (type(r.imba) == "string" and CONDS[r.imba]()) or nil
				if imba ~= f.imba then f.imba = imba Layout(regularRow) end -- «ИМБА» крупнее — ряд перестраивается
				if r.needShield and NoShield() then f.badge:SetTexture(SHIELD_TEX) f.badge:Show() else f.badge:Hide() end
				f.icon:SetTexture(texture)
				if f.spellName ~= name then f.spellName = name f.key:SetText(FindKey(name) or "") end -- alts: другая способность — другая клавиша
				f.overflow = DUMP_SPELLS[r.id] and PlayerRage() >= OVERFLOW_RAGE or nil
				f.removing = false
			elseif f then
				f.removing = true
			end
		end
	end
	AuraTick(false)
end)

----------------------------------------------------------------------------------------------
-- Команды
local function Test()
	-- сначала обычные удары, затем по очереди сработавшие — видно, как обычные уезжают вверх
	-- только изученные способности (с alts — первая изученная)
	for _, r in ipairs(REGULAR) do
		local name, texture = Resolve(r)
		if name and not regularRow.bySpell[r.id] then
			AddItem(regularRow, r.id, name, texture, false).expiresAt = GetTime() + TEST_TIME + 2
		end
	end
	defTestUntil = GetTime() + TEST_TIME + 2
	for _, kk in ipairs(KICKS) do
		local name, texture = Known(kk.id)
		if name and not kickRow.bySpell[kk.id] then
			local f = AddItem(kickRow, kk.id, name, texture, true)
			f.expiresAt = GetTime() + TEST_TIME + 2
			f.buffExpires = f.expiresAt
		end
	end
	-- связка Размашистые удары + Вихрь клинков (общая золотая рамка), если оба изучены
	local ss, ssTex = Known(12328)
	local bs, bsTex = Known(46924)
	if ss and bs and not procRow.bySpell[COMBO_SS] and not procRow.bySpell[COMBO_BS] then
		local f1 = AddItem(procRow, COMBO_SS, ss, ssTex, true)
		local f2 = AddItem(procRow, COMBO_BS, bs, bsTex, true)
		f1.expiresAt, f2.expiresAt = GetTime() + TEST_TIME + 2, GetTime() + TEST_TIME + 2
	end
	local delay, shown = 1, 0
	for _, p in ipairs(PROCS) do
		local spellID = p.id
		local name, texture = Resolve(p)
		if name then
			shown = shown + 1
			local i = shown
			local startAt = GetTime() + delay
			local timer = p.testTimer or CreateFrame("Frame") -- один кадр на запись: повторный /pa test новых не создаёт
			p.testTimer = timer
			timer:SetScript("OnUpdate", function(self)
				if GetTime() < startAt then return end
				self:SetScript("OnUpdate", nil)
				if procRow.bySpell[spellID] then return end
				local f = AddItem(procRow, spellID, name, texture, true)
				f.expiresAt = GetTime() + TEST_TIME
				f.noMana = (i == 2)
				if f.noMana then f.rage:SetText("3/5") end
				if p.buff then f.buffExpires = f.expiresAt end
			end)
			delay = delay + 0.6
		end
	end
end

-- /pa — справка; /pa test, /pa sound, /pa keys, /pa normal
SLASH_PROCALERT1 = "/pa"
SlashCmdList["PROCALERT"] = function(msg)
	msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	ProcAlertDB = ProcAlertDB or {}
	local function onoff(v) return v and "вкл" or "выкл" end
	if msg == "sound" then
		ProcAlertDB.sound = not SoundEnabled() and true or false
		Print("звук: " .. onoff(ProcAlertDB.sound) .. ".")
	elseif msg == "keys" then
		ProcAlertDB.showKeys = not KeysEnabled() and true or false
		RefreshKeys()
		Print("подписи клавиш: " .. onoff(ProcAlertDB.showKeys) .. ".")
	elseif msg == "normal" then
		ProcAlertDB.regular = not RegularEnabled()
		Print("ряд обычных ударов: " .. onoff(ProcAlertDB.regular) .. ".")
	elseif msg == "debug" then
		-- что аддон видит по сработавшим способностям прямо сейчас
		Print("стойка: " .. tostring(CurrentStance()) .. ", ярость: " .. PlayerRage())
		for _, p in ipairs(PROCS) do
			local name = Known(p.id)
			if name then
				local usable, noMana = IsUsableSpell(name)
				local start, duration = GetSpellCooldown(name)
				Print(string.format("%s: usable=%s noMana=%s cd=%.1f/%.1f стоимость=%s стойка=%s",
					name, tostring(usable), tostring(noMana),
					(start and start > 0) and (start + duration - GetTime()) or 0, duration or 0,
					tostring(RageCost(name)), tostring(StanceAllows(p.stances))))
			end
		end
		local ss = Known(23922)
		if ss then
			local link = GetInventoryItemLink("player", 17)
			Print(string.format("%s: условие=%s враг=%s usable=%s щит=%s",
				ss, tostring(CONDS.ShieldSlamProc()), tostring(HasEnemyTarget()),
				tostring((IsUsableSpell(ss))), tostring(link and select(9, GetItemInfo(link)))))
		end
	elseif msg:match("^hs") then
		local n = tonumber(msg:match("^hs%s+(%d+)$"))
		local heroic = Known(78)
		if msg:match("^hs%s+auto$") then
			ProcAlertDB.hsRage = nil
			Print("Удар героя — при ярости на него и ещё на самый дорогой из ваших главных ударов в этой стойке; Казнь, Превосходство и Реванш — только когда сработали (сейчас от " .. DumpRage(heroic) .. ").")
		elseif n and n <= 100 then
			ProcAlertDB.hsRage = n
			Print("Удар героя — при ярости от " .. n .. ". Вернуть авто: /pa hs auto.")
		else
			Print("/pa hs <0-100> — свой порог, /pa hs auto — авто (сейчас: от " .. DumpRage(heroic) .. ").")
		end
	elseif msg == "rage" then
		ProcAlertDB.rageBar = not RageBarEnabled()
		Print("полоска ярости: " .. onoff(ProcAlertDB.rageBar) .. ".")
	elseif msg == "alert" then
		ProcAlertDB.alert = not AlertEnabled()
		Print("звук «Внезапной смерти» и «Мощного удара!»: " .. onoff(ProcAlertDB.alert) .. ".")
	elseif msg == "def" then
		ProcAlertDB.def = not DefEnabled()
		Print("защитные способности при здоровье ниже " .. (DEF_HEALTH * 100) .. "%: " .. onoff(ProcAlertDB.def) .. ".")
	elseif msg == "cds ?" then
		MyCdsDebug()
	elseif msg == "cds" then
		ProcAlertDB.cds = ProcAlertDB.cds == false
		Print("мои КД слева (базовая перезарядка от 6 с до 5 мин): " .. onoff(ProcAlertDB.cds) .. ".")
	elseif msg == "enemies" then
		ProcAlertDB.enemies = ProcAlertDB.enemies == false
		Print("список врагов справа: " .. onoff(ProcAlertDB.enemies) .. ".")
	elseif msg == "stance" then
		ProcAlertDB.stanceLine = ProcAlertDB.stanceLine == false
		Print("значок стойки слева от срабатываний: " .. onoff(ProcAlertDB.stanceLine) .. ".")
	elseif msg == "test" then
		Test()
	else
		Print("/pa test — пример, /pa normal — ряд обычных ударов (" .. onoff(RegularEnabled()) .. "); /pa def — защитные (" .. onoff(DefEnabled()) .. "); /pa cds — мои КД (" .. onoff(ProcAlertDB.cds ~= false) .. "); /pa enemies — список врагов справа (" .. onoff(ProcAlertDB.enemies ~= false) .. "); /pa stance — значок стойки (" .. onoff(ProcAlertDB.stanceLine ~= false) .. "); /pa hs <число> или auto — ярость для Удара героя; /pa alert — звук важных срабатываний (" .. onoff(AlertEnabled()) .. "); /pa rage — полоска ярости (" .. onoff(RageBarEnabled()) .. "); /pa keys — клавиши ("
			.. onoff(KeysEnabled()) .. "); /pa sound — звук (" .. onoff(SoundEnabled()) .. ").")
	end
end

----------------------------------------------------------------------------------------------
-- Враги рядом: список справа от центра — кто бьёт вас или кого бьёте вы, их здоровье и ваши
-- ослабления с отсчётом. Можно выключить полоски над головами. Точное здоровье и ослабления игра
-- даёт для цели, фокуса, моба под курсором и (новые полоски Sirus) мобов с видимой полоской над
-- головой; для остальных — по журналу боя: что и когда
-- вы наложили, длительность — по прошлому разу (выучена с цели) или по таблице. /pa enemies
;(function()
local X, Y = 240, 90         -- левый верхний угол столбика остальных врагов от центра экрана
-- строка вашей цели: справа от «Срабатываний», на их высоте — перед глазами и не на головах мобов.
-- Место постоянное (не ездит, когда срабатываний становится больше или меньше)
local TARGET_X = 190         -- левый край от центра ряда срабатываний; при широком ряде — правее него
local TARGET_GAP = 80        -- от края широкого ряда срабатываний до цели
local TARGET_Y = PROC_SIZE / 2 -- верх строки: значки ослаблений — на одной линии со срабатываниями, их размера
local MAX_ROWS = 6
local ROW_H = 60              -- портрет + здоровье + каст
local FACE = 40              -- портрет моба (вместо имени)
local TARGET_FACE = 64       -- портрет вашей цели (строка по центру)
local TARGET_HP_W, TARGET_HP_H = 128, 8 -- полоска здоровья цели под портретом
local CAST_H, TARGET_CAST_H = 12, 26 -- полоска каста под здоровьем: у мобов справа и у цели (с названием)
local TARGET_CAST_W = 220 -- у цели полоска каста шире полоски здоровья
local TARGET_CAST_ICON = 32  -- значок заклинания цели слева от полоски
-- прерывания для подсветки каста: Зуботычина, Удар щитом, Оглушающий удар (стойку и щит сменит макрос)
local KICK_IDS = { 6552, 72, 12809 }
local function KickReady()
	for _, id in ipairs(KICK_IDS) do
		local name = Known(id)
		if name and not CooldownOf(name) then return true end
	end
	return false
end
local ICON = 34
local TARGET_DEBUFF_GAP = 6 -- промежуток между вашими ослаблениями в строке цели
local TARGET_DEBUFF_SIZE = 64 -- ослабления цели крупнее срабатываний, в два ряда
local OTHER_SIZE, OTHER_GAP = 30, 3 -- чужие ослабления на цели — мелкие, под вашими
-- Главные ослабления — первыми (все значки одного размера ICON): замедление — моб не убежит,
-- Кровопускание — от него «Вкус крови» и Превосходство, Раскол брони — стаки
local PRIORITY = {
	[GetSpellInfo(1715) or "?"] = 4,  -- Подрезать сухожилия
	[GetSpellInfo(12323) or "?"] = 4, -- Пронзительный вой
	[GetSpellInfo(772) or "?"] = 3,   -- Кровопускание
	[GetSpellInfo(7386) or "?"] = 2,  -- Раскол брони
}
-- «Оружие»: всегда первые три — Кровопускание, Подрезать сухожилия, Смертельный удар; затем остальные по PRIORITY
local ARMS_PRIORITY = {
	[GetSpellInfo(772) or "?"] = 13,   -- Кровопускание
	[GetSpellInfo(1715) or "?"] = 12,  -- Подрезать сухожилия
	[GetSpellInfo(12294) or "?"] = 11, -- Смертельный удар (ослабление исцеления)
}
-- «Оружие», цель — игрок: Смертельный удар, Подрезать сухожилия, Кровопускание
local ARMS_PVP_PRIORITY = {
	[GetSpellInfo(12294) or "?"] = 13, -- Смертельный удар
	[GetSpellInfo(1715) or "?"] = 12,  -- Подрезать сухожилия
	[GetSpellInfo(772) or "?"] = 11,   -- Кровопускание
}
local ROUND = "Interface\\CharacterFrame\\TempPortraitAlphaMask" -- белый круг
-- Кровопускание и Подрезать сухожилия: у мобов справа, когда кончаются, — крупнее и мигают
local ENDING_ALERT = { [GetSpellInfo(772) or "?"] = true, [GetSpellInfo(1715) or "?"] = true }
local REND_BIG = 46
local UNKNOWN_FACE = "Interface\\Icons\\INV_Misc_QuestionMark" -- портрет ещё не видели
local TIMEOUT = 8            -- столько секунд без ударов — враг пропадает (если нет ваших ослаблений)
local HOSTILE = COMBATLOG_OBJECT_REACTION_HOSTILE or 0x40
local UNITS = { "target", "focus", "mouseover" }
-- длительность, пока не выучена с цели (по названию заклинания)
local FALLBACK = {
	[GetSpellInfo(772) or "?"] = 15,   -- Кровопускание
	[GetSpellInfo(7386) or "?"] = 30,  -- Раскол брони
	[GetSpellInfo(1715) or "?"] = 15,  -- Подрезать сухожилия
	[GetSpellInfo(12721) or "?"] = 6,  -- Глубокие раны
	[GetSpellInfo(6343) or "?"] = 30,  -- Удар грома
	[GetSpellInfo(1160) or "?"] = 30,  -- Деморализующий крик
}

local function Enabled() return not (ProcAlertDB and ProcAlertDB.enemies == false) end
local function Learned()
	ProcAlertDB = ProcAlertDB or {}
	ProcAlertDB.debuffDur = ProcAlertDB.debuffDur or {}
	return ProcAlertDB.debuffDur
end

local enemies = {} -- GUID -> { name, seen, hp (%), debuffs = { [название] = { icon, count, expires } } }

local function Enemy(guid, name)
	local e = enemies[guid]
	if not e then
		e = { name = name or "?", debuffs = {} }
		enemies[guid] = e
	end
	if name then e.name = name end
	e.seen = GetTime()
	return e
end

-- кадры портретов (см. Face ниже): убранный враг возвращает свой в запас
local facePool = {}
local function FreeFace(e)
	if e.face then
		e.face:Hide()
		tinsert(facePool, e.face)
		e.face = nil
	end
end
local function Remove(guid)
	local e = enemies[guid]
	if e then FreeFace(e) end
	enemies[guid] = nil
end

local log = CreateFrame("Frame")
log:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
log:RegisterEvent("PLAYER_REGEN_ENABLED")
log:SetScript("OnEvent", function(_, event, ...)
	if event == "PLAYER_REGEN_ENABLED" then
		for guid in pairs(enemies) do Remove(guid) end
		return
	end
	local _, sub, srcGUID, srcName, srcFlags, dstGUID, dstName, dstFlags = ...
	if sub == "UNIT_DIED" or sub == "PARTY_KILL" then Remove(dstGUID) return end
	-- каст врага из списка (для мобов без метки; у цели/фокуса/под курсором — точный из Sync)
	if sub == "SPELL_CAST_START" then
		local e = enemies[srcGUID]
		if e then
			local name, _, icon, _, _, _, castTime = GetSpellInfo((select(9, ...)))
			if name and castTime and castTime > 0 then
				local now = GetTime()
				-- unknown: журнал боя не говорит, можно ли сбить, — без красной подсветки
				e.cast = { name = name, icon = icon, start = now, ends = now + castTime / 1000, unknown = true }
			end
		end
	elseif sub == "SPELL_CAST_SUCCESS" or sub == "SPELL_CAST_FAILED" then
		local e = enemies[srcGUID]
		if e then e.cast = nil end
	elseif sub == "SPELL_INTERRUPT" then
		local e = enemies[dstGUID]
		if e then e.cast = nil end
	end
	local me = UnitGUID("player")
	if dstGUID == me and srcGUID ~= me then
		-- бьют вас
		if srcFlags and bit.band(srcFlags, HOSTILE) > 0 and (sub:find("_DAMAGE$") or sub:find("_MISSED$")) then
			Enemy(srcGUID, srcName)
		end
		return
	end
	if srcGUID ~= me or not (dstFlags and bit.band(dstFlags, HOSTILE) > 0) then return end
	-- ваши действия по врагу
	if sub:find("_DAMAGE$") or sub:find("_MISSED$") then
		Enemy(dstGUID, dstName)
	elseif sub:find("^SPELL_AURA") then
		local spellId, spellName, _, auraType, amount = select(9, ...)
		if sub == "SPELL_AURA_BROKEN_SPELL" then auraType = select(15, ...) end -- перед ним ещё заклинание, которое сбило
		if auraType ~= "DEBUFF" then return end
		-- сбитое уроном (BROKEN) — тоже снято, а не наложено заново
		if sub == "SPELL_AURA_REMOVED" or sub == "SPELL_AURA_BROKEN" or sub == "SPELL_AURA_BROKEN_SPELL" then
			-- снятие не добавляет врага в список (иначе после боя он появился бы снова)
			local e = enemies[dstGUID]
			if e then e.debuffs[spellName] = nil end
			return
		end
		local e = Enemy(dstGUID, dstName)
		do
			local d = e.debuffs[spellName] or {}
			d.icon = select(3, GetSpellInfo(spellId))
			d.spellId = spellId
			if sub == "SPELL_AURA_APPLIED_DOSE" or sub == "SPELL_AURA_REMOVED_DOSE" then
				d.count = amount
			elseif sub == "SPELL_AURA_APPLIED" then
				d.count = 1
			end
			if sub ~= "SPELL_AURA_REMOVED_DOSE" then
				local dur = Learned()[spellName] or FALLBACK[spellName]
				d.expires = dur and (GetTime() + dur) or nil
			end
			e.debuffs[spellName] = d
		end
	end
end)

-- Цель, фокус, моб под курсором: точные здоровье и ослабления, заодно выучить длительности.
-- Вызывается каждые 0,1 с для нескольких меток — таблицы каста и ослаблений переиспользуются
local syncN = 0 -- номер прохода: ослабления, не встреченные в этом проходе, убираются
local function Sync(unit)
	local guid = UnitGUID(unit)
	local e = guid and enemies[guid]
	if not e then return end
	local max = UnitHealthMax(unit)
	if max and max > 0 then e.hp = UnitHealth(unit) / max * 100 end
	-- каст: по метке точно (обычный или поток, можно ли сбить)
	local cn, _, _, cicon, cst, cen, _, _, cni = UnitCastingInfo(unit)
	local chan = false
	if not cn then
		cn, _, _, cicon, cst, cen, _, cni = UnitChannelInfo(unit)
		chan = cn ~= nil
	end
	if cn and cst and cen then
		local c = e.cast or {}
		c.name, c.icon, c.start, c.ends, c.locked, c.channel = cn, cicon, cst / 1000, cen / 1000, cni, chan
		c.unknown = nil
		e.cast = c
	else
		e.cast = nil
	end
	-- в бою с вами (в списке угрозы), но бьёт не вас — красная рамка (кого провоцировать)
	local tanking, status = UnitDetailedThreatSituation("player", unit)
	if status ~= nil then e.notOnMe = not tanking else e.notOnMe = nil end
	-- бьёт вас, но кто-то из группы почти перехватил угрозу — оранжевая рамка
	e.threatClose = tanking and InGroup() and EachGroupUnit(function(u)
		local _, _, pct = UnitDetailedThreatSituation(u, unit)
		return pct and pct >= THREAT_WARN
	end) or nil
	e.player = UnitIsPlayer(unit) and true or nil -- игрок — порядок ослаблений для PvP
	e.faceUnit = e.faceUnit or unit -- портрет снять при отрисовке, пока моб доступен по этой метке
	syncN = syncN + 1
	local debuffs = e.debuffs
	local others = e.others or {}
	e.others, e.othersAt = others, GetTime()
	local on = 0
	for i = 1, 40 do
		local name, _, icon, count, _, duration, expires, caster, _, _, spellId = UnitDebuff(unit, i)
		if not name then break end
		if caster == "player" then
			local d = debuffs[name]
			if not d then d = {} debuffs[name] = d end
			d.icon, d.count, d.expires, d.spellId = icon, count, (expires and expires > 0) and expires or nil, spellId
			d.sync = syncN
			if duration and duration > 0 then Learned()[name] = duration end
		elseif caster == nil and debuffs[name] then
			-- сервер не сообщил, чьё ослабление, а журнал боя записал его как ваше — не убираем
			local d = debuffs[name]
			d.count, d.sync = count, syncN
			if expires and expires > 0 then d.expires = expires end
		else -- чужое (другие игроки, сам моб) — показываем мельче
			on = on + 1
			local o = others[on] or {}
			others[on] = o
			o.name, o.icon, o.count, o.spellId = name, icon, count, spellId
			o.expires = (expires and expires > 0) and expires or nil
		end
	end
	for k = on + 1, #others do others[k] = nil end
	for name, d in pairs(debuffs) do -- остальные (из журнала боя) на метке уже не висят
		if d.sync ~= syncN then debuffs[name] = nil end
	end
end

----------------------------------------------------------------------------------------------
local frame = CreateFrame("Frame", "ProcAlertEnemies", UIParent)
frame:SetWidth(FACE + 6 + 6 * (ICON + 2))
frame:SetHeight(MAX_ROWS * ROW_H)
frame:SetPoint("TOPLEFT", UIParent, "CENTER", X, Y)
frame:SetFrameStrata("LOW") -- под окнами игры (карта, персонаж и т. п.)

local rows = {}
local function Row(i)
	local r = rows[i]
	if r then return r end
	r = CreateFrame("Frame", nil, frame)
	r:SetWidth(frame:GetWidth())
	r:SetHeight(ROW_H)
	if i > 0 then r:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(i - 1) * ROW_H) end
	r.border = r:CreateTexture(nil, "BORDER") -- жёлтая рамка — ваша цель
	-- портрет круглый, поэтому и рамки — круги (белый круг-маска, перекрашенный)
	r.border:SetWidth(FACE + 6)
	r.border:SetHeight(FACE + 6)
	r.border:SetTexture(ROUND)
	r.border:SetVertexColor(1, 0.82, 0, 1)
	r.warn = r:CreateTexture(nil, "BACKGROUND") -- красная рамка шире (под жёлтой) — бьёт не вас
	r.warn:SetPoint("CENTER", r.border, "CENTER", 0, 0)
	r.warn:SetWidth(FACE + 12)
	r.warn:SetHeight(FACE + 12)
	r.warn:SetTexture(ROUND)
	r.warn:SetVertexColor(1, 0.1, 0.1, 1)
	r.alarm = r:CreateTexture(nil, "BACKGROUND") -- красное кольцо ещё шире — кастует, можно сбить
	r.alarm:SetPoint("CENTER", r.border, "CENTER", 0, 0)
	r.alarm:SetTexture(ROUND)
	r.alarm:SetVertexColor(1, 0, 0, 1)
	r.alarm:Hide()
	r.castOv = CreateFrame("Frame", nil, r) -- значок заклинания и секунды поверх портрета (мобы справа)
	r.castOv:SetFrameLevel(frame:GetFrameLevel() + 5)
	r.castOv.tex = r.castOv:CreateTexture(nil, "ARTWORK")
	r.castOv.tex:SetAllPoints(r.castOv)
	r.castOv.text = r.castOv:CreateFontString(nil, "OVERLAY")
	r.castOv.text:SetFont("Fonts\\FRIZQT__.TTF", 16, "THICKOUTLINE")
	r.castOv.text:SetPoint("CENTER", r.castOv, "CENTER", 0, 0)
	r.castOv:Hide()
	r.hp = CreateFrame("StatusBar", nil, r)
	r.hp:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -(FACE + 4))
	r.hp:SetWidth(FACE)
	r.hp:SetHeight(5)
	r.hp:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	r.hp:SetStatusBarColor(0.9, 0.15, 0.15)
	r.hp:SetMinMaxValues(0, 100)
	r.hp.bg = r.hp:CreateTexture(nil, "BACKGROUND")
	r.hp.bg:SetAllPoints(r.hp)
	r.hp.bg:SetTexture(0, 0, 0, 0.6)
	r.cast = CreateFrame("StatusBar", nil, r) -- каст под здоровьем
	r.cast:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	r.cast:SetMinMaxValues(0, 1)
	r.cast.bg = r.cast:CreateTexture(nil, "BACKGROUND")
	r.cast.bg:SetAllPoints(r.cast)
	r.cast.bg:SetTexture(0, 0, 0, 0.6)
	r.cast.icon = r.cast:CreateTexture(nil, "OVERLAY")
	r.cast.icon:SetPoint("RIGHT", r.cast, "LEFT", -2, 0)
	r.cast.text = r.cast:CreateFontString(nil, "OVERLAY")
	r.cast.text:SetFont("Fonts\\FRIZQT__.TTF", 14, "OUTLINE") -- название и секунды у цели (у мобов справа текста нет)
	r.cast.text:SetPoint("CENTER", r.cast, "CENTER", 0, 0)
	r.cast:Hide()
	r.icons = {}
	r.oicons = {} -- чужие ослабления (только у цели)
	rows[i] = r
	return r
end

-- Подсказка к значку ослабления — как у стандартных: если моб сейчас доступен по метке (цель, фокус,
-- под курсором, полоска над головой) — точная (SetUnitDebuff), иначе — описание заклинания и остаток
local function TipUnit(guid)
	for _, unit in ipairs(UNITS) do
		if UnitGUID(unit) == guid then return unit end
	end
	if C_NamePlate and C_NamePlate.GetNamePlates then
		for _, plate in pairs(C_NamePlate.GetNamePlates() or {}) do
			local unit = plate.namePlateUnitToken
			if unit and UnitGUID(unit) == guid then return unit end
		end
	end
end
local function DebuffTooltip(f)
	if not f.guid or not f.debuffName then return end
	GameTooltip:SetOwner(f, "ANCHOR_BOTTOMRIGHT")
	local unit = TipUnit(f.guid)
	if unit then
		for i = 1, 40 do
			local name, _, _, _, _, _, _, caster = UnitDebuff(unit, i)
			if not name then break end
			if name == f.debuffName and (caster == "player") ~= (f.other ~= nil) then
				GameTooltip:SetUnitDebuff(unit, i)
				return
			end
		end
	end
	if f.spellId then
		GameTooltip:SetHyperlink("spell:" .. f.spellId)
	else
		GameTooltip:AddLine(f.debuffName, 1, 0.82, 0)
	end
	local e = enemies[f.guid]
	local d = f.other or (e and e.debuffs[f.debuffName])
	if d and d.expires then
		GameTooltip:AddLine(string.format("Осталось: %d с", math.max(0, math.ceil(d.expires - GetTime()))), 1, 1, 1)
	end
	GameTooltip:Show()
end

local function Icon(r, k, pool)
	pool = pool or r.icons
	local f = pool[k]
	if f then return f end
	f = CreateFrame("Frame", nil, r)
	f:EnableMouse(true)
	f:SetScript("OnEnter", DebuffTooltip)
	f:SetScript("OnLeave", function() GameTooltip:Hide() end)
	f.tex = f:CreateTexture(nil, "ARTWORK")
	f.tex:SetAllPoints(f)
	f.time = f:CreateFontString(nil, "OVERLAY")
	f.time:SetFont("Fonts\\FRIZQT__.TTF", 12, "OUTLINE")
	f.time:SetPoint("TOP", f, "BOTTOM", 0, 1)
	f.count = f:CreateFontString(nil, "OVERLAY")
	f.count:SetFont("Fonts\\FRIZQT__.TTF", 12, "OUTLINE")
	f.count:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 1, 0)
	pool[k] = f
	return f
end

-- Портрет живёт на своём кадре у врага (картинку из SetPortraitTexture потом не получить заново)
local function Face(e)
	if e.face then return e.face end
	local f = tremove(facePool)
	if not f then
		f = CreateFrame("Frame", nil, frame)
		f:SetWidth(FACE)
		f:SetHeight(FACE)
		f:SetFrameLevel(frame:GetFrameLevel() + 3)
		f.tex = f:CreateTexture(nil, "ARTWORK")
		f.tex:SetAllPoints(f)
	end
	SetPortraitToTexture(f.tex, UNKNOWN_FACE) -- знак вопроса тоже круглый, как портрет
	f.tex:SetTexCoord(0, 1, 0, 1)
	f.real = false
	e.face = f
	return f
end

-- сравнения для сортировки — один раз, а не на каждом проходе
local function BySeen(a, b) return a.seen > b.seen end
local sortPvP -- строка, которую сейчас сортируем, — игрок
local function ByPriority(a, b)
	local arms = Spec() == "arms" and (sortPvP and ARMS_PVP_PRIORITY or ARMS_PRIORITY) or nil
	local sa = arms and arms[a] or PRIORITY[a] or 0
	local sb = arms and arms[b] or PRIORITY[b] or 0
	if sa ~= sb then return sa > sb end
	return a < b
end
-- Кровопускание / Подрезать сухожилия кончается (меньше REND_REFRESH с) — значок мигает; у мобов справа ещё и крупнее
-- (у цели размер не меняем: значки в одну линию со срабатываниями)
local function Ending(e, name, now)
	local d = e.debuffs[name]
	local set = TrackedNames() or ENDING_ALERT -- для ветки задан набор — мигает он
	return set[name] and d.expires and (d.expires - now) < REND_REFRESH
end
local names = {} -- названия ослаблений строки (переиспользуется в Draw)

local elapsedSum = 0
frame:SetScript("OnUpdate", function(_, elapsed)
	elapsedSum = elapsedSum + elapsed
	if elapsedSum < 0.1 then return end
	elapsedSum = 0
	local now = GetTime()
	-- живая враждебная цель — в списке всегда, ещё до первого удара (таймер TIMEOUT её не убирает)
	if UnitExists("target") and not UnitIsDead("target") and UnitCanAttack("player", "target") then
		Enemy(UnitGUID("target"), UnitName("target"))
	end
	for _, unit in ipairs(UNITS) do Sync(unit) end
	-- новые полоски Sirus (C_NamePlate): у каждой своя метка «nameplateN» — точные здоровье,
	-- ослабления и портрет для мобов с видимой полоской. Нужно только для столбика справа:
	-- враг один (только цель) — полоски не перебираем, цель и так читается напрямую
	local count = 0
	for _ in pairs(enemies) do
		count = count + 1
		if count > 1 then break end
	end
	if count > 1 and C_NamePlate and C_NamePlate.GetNamePlates then
		for _, plate in pairs(C_NamePlate.GetNamePlates() or {}) do
			if plate.namePlateUnitToken then Sync(plate.namePlateUnitToken) end
		end
	end

	local list = {}
	local target = UnitGUID("target")
	for guid, e in pairs(enemies) do
		for name, d in pairs(e.debuffs) do
			if d.expires and d.expires <= now then e.debuffs[name] = nil end
		end
		if now - e.seen > TIMEOUT and not next(e.debuffs) then
			Remove(guid)
		else
			e.guid = guid
			list[#list + 1] = e
		end
	end
	-- вне боя список не нужен: прячем (данные остаются до конца боя, после него — очищаются)
	-- вне боя — только цель
	if not Enabled() or not UnitAffectingCombat("player") then
		local keep = {}
		for _, e in ipairs(list) do
			if Enabled() and e.guid == target then keep[1] = e
			elseif e.face then e.face:Hide() end
		end
		list = keep
	end
	table.sort(list, BySeen)

	-- ваша цель — отдельной строкой по центру под срабатываниями, остальные — столбиком справа
	local targetEntry
	for i, e in ipairs(list) do
		if e.guid == target then targetEntry = tremove(list, i) break end
	end
	-- vertical — строка цели в центре: крупный портрет сверху, под ним здоровье и ряд ослаблений
	local function Draw(r, e, vertical)
		if not e then
			if r then r:Hide() end
			return
		end
		local fs = vertical and TARGET_FACE or FACE
		local face = Face(e)
		if not face.real and e.faceUnit and UnitGUID(e.faceUnit) == e.guid then
			SetPortraitTexture(face.tex, e.faceUnit)
			face.tex:SetTexCoord(0, 1, 0, 1)
			face.real = true
		end
		e.faceUnit = nil
		face:SetWidth(fs)
		face:SetHeight(fs)

		for k = #names, 1, -1 do names[k] = nil end
		for name in pairs(e.debuffs) do names[#names + 1] = name end
		sortPvP = e.player
		table.sort(names, ByPriority)
		-- у цели значки размером со срабатывания, промежуток TARGET_DEBUFF_GAP
		local base = vertical and TARGET_DEBUFF_SIZE or ICON
		local gap = vertical and TARGET_DEBUFF_GAP or 3
		local iconsW = 0
		for k, name in ipairs(names) do
			local size = (Ending(e, name, now) and not vertical) and REND_BIG or base
			iconsW = iconsW + size + (k > 1 and gap or 0)
		end

		-- ширина строки и место портрета
		local width, x, iconsTop, iconsH, perRow
		local othersTop, othersPer, othersN = 0, 1, 0
		if vertical then -- цель: без портрета — ослабления в два ряда (от 4 в ряд, первый длиннее), под ними здоровье
			local n = #names
			perRow = math.max(4, math.ceil(n / 2)) -- не меньше 4 в ряд: до 4 — один ряд
			local rowsN = n > perRow and 2 or (n > 0 and 1 or 0)
			width = math.max(perRow * (base + gap) - gap, TARGET_HP_W)
			x = 0
			iconsTop = 0
			local myH = rowsN > 0 and (rowsN * (base + gap) - gap) or 0
			othersTop = myH > 0 and (myH + 8) or 0
			othersPer = math.max(1, math.floor((width + OTHER_GAP) / (OTHER_SIZE + OTHER_GAP)))
			local on = (e.others and e.othersAt and now - e.othersAt < 1) and #e.others or 0
			othersN = on
			local oRows = math.ceil(on / othersPer)
			local oH = oRows > 0 and (oRows * (OTHER_SIZE + OTHER_GAP) - OTHER_GAP) or 0
			iconsH = math.max(PROC_SIZE, (oRows > 0 and othersTop or myH) + oH)
		else
			width = fs + 6 + iconsW
			face:ClearAllPoints()
			face:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -2)
			x = fs + 6
		end
		if vertical then face:Hide() else face:Show() end
		r.border:SetWidth(fs + 6)
		r.border:SetHeight(fs + 6)
		r.border:ClearAllPoints()
		r.border:SetPoint("CENTER", face, "CENTER", 0, 0)
		r.warn:SetWidth(fs + 12)
		r.warn:SetHeight(fs + 12)
		if e.guid == target and not vertical then r.border:Show() else r.border:Hide() end
		if (e.notOnMe or e.threatClose) and not vertical then
			if e.notOnMe then r.warn:SetVertexColor(1, 0.1, 0.1, 1) else r.warn:SetVertexColor(1, 0.5, 0, 1) end
			r.warn:Show()
		else
			r.warn:Hide()
		end
		r.hp:SetWidth(vertical and TARGET_HP_W or fs)
		r.hp:SetHeight(vertical and TARGET_HP_H or 5)
		r.hp:ClearAllPoints()
		if vertical then
			r.hp:SetPoint("TOP", r, "TOPLEFT", width / 2, -(iconsH + 8))
		else
			r.hp:SetPoint("TOP", face, "BOTTOM", 0, -2)
		end
		if e.hp then
			r.hp:SetValue(e.hp)
			r.hp:Show()
		else
			r.hp:Hide()
		end
		-- каст под здоровьем: можно сбить и прерывание готово — красный, мигает (у мобов справа ещё кольцо);
		-- можно сбить, прерывания на перезарядке — оранжевый; нельзя — серый.
		-- у цели — крупный значок, название и остаток; у мобов справа — значок и секунды поверх портрета
		local c = e.cast
		local pulse = 0.35 + 0.65 * math.abs(math.sin(now * 8))
		if c and c.ends > now then
			local ch = vertical and TARGET_CAST_H or CAST_H
			r.cast:SetWidth(vertical and TARGET_CAST_W or fs)
			r.cast:SetHeight(ch)
			r.cast:ClearAllPoints()
			r.cast:SetPoint("TOP", r.hp, "BOTTOM", 0, -2)
			local p = (now - c.start) / math.max(0.01, c.ends - c.start)
			if p < 0 then p = 0 elseif p > 1 then p = 1 end
			r.cast:SetValue(c.channel and (1 - p) or p)
			local hot = not c.locked and not c.unknown and KickReady()
			if c.locked then
				r.cast:SetStatusBarColor(0.55, 0.55, 0.55)
			elseif c.unknown then -- из журнала боя: можно ли сбить, неизвестно
				r.cast:SetStatusBarColor(0.9, 0.8, 0.3)
			elseif hot then
				r.cast:SetStatusBarColor(1, 0.1 * pulse, 0.05)
			else
				r.cast:SetStatusBarColor(1, 0.6, 0)
			end
			r.cast:SetAlpha(hot and (0.5 + 0.5 * pulse) or 1)
			if vertical then
				r.cast.icon:SetTexture(c.icon)
				r.cast.icon:SetWidth(TARGET_CAST_ICON)
				r.cast.icon:SetHeight(TARGET_CAST_ICON)
				r.cast.icon:Show()
				local castLeft = math.max(0, c.ends - now) -- от 2 с — целые, меньше — десятые
				r.cast.text:SetText(c.name .. "  " .. (castLeft >= 2 and tostring(math.floor(castLeft + 0.5)) or string.format("%.1f", castLeft)))
				r.castOv:Hide()
				r.alarm:Hide()
			else
				r.cast.icon:Hide()
				r.cast.text:SetText("")
				r.castOv:ClearAllPoints()
				r.castOv:SetPoint("CENTER", face, "CENTER", 0, 0)
				r.castOv:SetWidth(fs - 6)
				r.castOv:SetHeight(fs - 6)
				SetPortraitToTexture(r.castOv.tex, c.icon or UNKNOWN_FACE) -- круглый, как портрет
				local castLeft = math.max(0, c.ends - now)
				r.castOv.text:SetText(castLeft >= 2 and tostring(math.floor(castLeft + 0.5)) or string.format("%.1f", castLeft))
				r.castOv:Show()
				if c.locked or c.unknown then
					r.alarm:Hide()
				else
					r.alarm:SetWidth(fs + 20)
					r.alarm:SetHeight(fs + 20)
					r.alarm:SetAlpha(hot and pulse or 0.45)
					r.alarm:Show()
				end
			end
			r.cast:Show()
		else
			e.cast = nil
			r.cast:Hide()
			r.castOv:Hide()
			r.alarm:Hide()
		end

		for k, name in ipairs(names) do
			local d = e.debuffs[name]
			local f = Icon(r, k)
			local ending = Ending(e, name, now)
			local size = (ending and not vertical) and REND_BIG or base
			if f.size ~= size or f.vertical ~= vertical then
				f.size, f.vertical = size, vertical
				f:SetWidth(size)
				f:SetHeight(size)
				f.time:ClearAllPoints()
				if vertical then -- как у срабатываний: отсчёт крупно по центру значка
					f.time:SetFont("Fonts\\FRIZQT__.TTF", math.floor(size * 0.4), "THICKOUTLINE")
					f.time:SetPoint("CENTER", f, "CENTER", 0, 0)
					f.count:SetFont("Fonts\\FRIZQT__.TTF", math.floor(size * 0.3), "OUTLINE")
				else
					local font = ending and 18 or 14
					f.time:SetFont("Fonts\\FRIZQT__.TTF", font, "OUTLINE")
					f.time:SetPoint("TOP", f, "BOTTOM", 0, 1)
					f.count:SetFont("Fonts\\FRIZQT__.TTF", font, "OUTLINE")
				end
			end
			f:ClearAllPoints()
			if vertical then -- два ряда, каждый по центру строки
				local second = k > perRow
				local cnt = second and (#names - perRow) or perRow
				local idx = second and (k - perRow - 1) or (k - 1)
				local left = (width - (cnt * (size + gap) - gap)) / 2
				f:SetPoint("TOPLEFT", r, "TOPLEFT", left + idx * (size + gap), iconsTop - (second and (size + gap) or 0))
			else -- справа от портрета, по центру портрета по высоте
				f:SetPoint("TOPLEFT", r, "TOPLEFT", x, -2 - fs / 2 + size / 2)
			end
			x = x + size + gap
			f.guid, f.debuffName, f.spellId = e.guid, name, d.spellId
			f.tex:SetTexture(d.icon)
			local left = d.expires and (d.expires - now)
			f.time:SetText(left and string.format("%d", math.ceil(left)) or "")
			if left and left < 3 then
				f.time:SetTextColor(1, 0.3, 0.3)
			elseif vertical then
				f.time:SetTextColor(1, 0.85, 0) -- жёлтый, как отсчёт у срабатываний
			else
				f.time:SetTextColor(1, 1, 1)
			end
			f.count:SetText((d.count and d.count > 1) and d.count or "")
			f:SetAlpha(ending and (0.35 + 0.65 * math.abs(math.sin(now * 6))) or 1)
			f:Show()
		end
		for k = #names + 1, #r.icons do r.icons[k]:Hide() end
		-- чужие ослабления на цели: мелкие, рядами под вашими, по центру
		for k = 1, othersN do
			local o = e.others[k]
			local f = Icon(r, k, r.oicons)
			if not f.small then
				f.small = true
				f:SetWidth(OTHER_SIZE)
				f:SetHeight(OTHER_SIZE)
				f.time:ClearAllPoints()
				f.time:SetPoint("CENTER", f, "CENTER", 0, 0)
				f.time:SetFont("Fonts\\FRIZQT__.TTF", 12, "OUTLINE")
				f.count:SetFont("Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
			end
			local row, col = math.floor((k - 1) / othersPer), (k - 1) % othersPer
			local cnt = math.min(othersPer, othersN - row * othersPer)
			local left = (width - (cnt * (OTHER_SIZE + OTHER_GAP) - OTHER_GAP)) / 2
			f:ClearAllPoints()
			f:SetPoint("TOPLEFT", r, "TOPLEFT", left + col * (OTHER_SIZE + OTHER_GAP), -othersTop - row * (OTHER_SIZE + OTHER_GAP))
			f.guid, f.debuffName, f.spellId, f.other = e.guid, o.name, o.spellId, o
			f.tex:SetTexture(o.icon)
			local left2 = o.expires and (o.expires - now)
			f.time:SetText(left2 and string.format("%d", math.ceil(left2)) or "")
			f.time:SetTextColor(1, 1, 1)
			f.count:SetText((o.count and o.count > 1) and o.count or "")
			f:SetAlpha(1)
			f:Show()
		end
		for k = othersN + 1, #r.oicons do r.oicons[k]:Hide() end
		r:Show()
		return width
	end

	local tr = targetEntry and Row(0) or rows[0]
	local width = Draw(tr, targetEntry, true)
	if width then
		tr:ClearAllPoints()
		tr:SetPoint("TOPLEFT", anchor, "CENTER", math.max(TARGET_X, (procRow.width or 0) / 2 + TARGET_GAP), TARGET_Y)
	end
	for i = 1, MAX_ROWS do
		local e = list[i]
		Draw(e and Row(i) or rows[i], e)
	end
	for i = MAX_ROWS + 1, #list do -- не влезли в список — их портреты не показываем
		if list[i].face then list[i].face:Hide() end
	end
end)
end)()

----------------------------------------------------------------------------------------------
-- Слева от срабатываний: значок текущей стойки.
-- Рамка мигает красным, если стойка и щит не сходятся: в оборонительной нет щита или щит в боевой / берсерка
;(function()
local SIZE = 40
local RIGHT_X = -120 -- правый край значка от центра ряда срабатываний (цель с ослаблениями — справа, на 130)

local function NewIcon(x)
	local f = CreateFrame("Frame", nil, anchor)
	f:SetWidth(SIZE)
	f:SetHeight(SIZE)
	f:SetPoint("RIGHT", anchor, "CENTER", x, 0)
	f.border = f:CreateTexture(nil, "BACKGROUND") -- рамка: чёрная, при несовпадении — красная
	f.border:SetPoint("TOPLEFT", f, "TOPLEFT", -2, 2)
	f.border:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 2, -2)
	f.border:SetTexture(0, 0, 0)
	f.icon = f:CreateTexture(nil, "ARTWORK")
	f.icon:SetAllPoints(f)
	f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	f:Hide()
	return f
end
local stanceIcon = NewIcon(RIGHT_X)

local function HasShield()
	local link = GetInventoryItemLink("player", 17)
	return link and select(9, GetItemInfo(link)) == "INVTYPE_SHIELD"
end

local elapsedSum, wrong = 0, false
local holder = CreateFrame("Frame", nil, anchor)
holder:SetScript("OnUpdate", function(_, elapsed)
	if wrong then -- мигание рамки, как у кончающихся ослаблений
		local a = 0.35 + 0.65 * math.abs(math.sin(GetTime() * 6))
		stanceIcon.border:SetTexture(a, 0.1 * a, 0.1 * a)
	end
	elapsedSum = elapsedSum + elapsed
	if elapsedSum < 0.2 then return end
	elapsedSum = 0
	local stance = CurrentStance()
	local form = GetShapeshiftForm()
	local stanceTex = form and form > 0 and GetShapeshiftFormInfo(form)
	if (ProcAlertDB and ProcAlertDB.stanceLine == false) or not stance or not stanceTex or UnitIsDeadOrGhost("player")
		or not (UnitAffectingCombat("player") or HasEnemyTarget()) then -- только в бою или с враждебной целью
		stanceIcon:Hide()
		wrong = false
		return
	end
	wrong = (stance == DEFENSIVE) ~= (HasShield() and true or false)
	if not wrong then
		stanceIcon.border:SetTexture(0, 0, 0)
	end
	stanceIcon.icon:SetTexture(stanceTex)
	stanceIcon:ClearAllPoints() -- широкий ряд срабатываний — значок левее, чтобы не налезал
	stanceIcon:SetPoint("RIGHT", anchor, "CENTER", math.min(RIGHT_X, -(procRow.width or 0) / 2 - 20), 0)
	stanceIcon:Show()
end)
end)()

----------------------------------------------------------------------------------------------
-- Ярость сгорает: в бою ярость дошла до OVERFLOW_RAGE — один звук (/pa alert); снова — после спада на 10
;(function()
local warned, t = false, 0
local f = CreateFrame("Frame")
f:SetScript("OnUpdate", function(_, elapsed)
	t = t + elapsed
	if t < 0.2 then return end
	t = 0
	local rage = PlayerRage()
	if not UnitAffectingCombat("player") or rage < OVERFLOW_RAGE - 10 then
		warned = false
	elseif rage >= OVERFLOW_RAGE and not warned then
		warned = true
		if AlertEnabled() then PlaySound("RaidWarning") end
	end
end)
end)()

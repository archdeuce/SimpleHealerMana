local frame = CreateFrame("Frame", "SimpleHealerManaFrame", UIParent)
local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)

-- Регистрация наших звуков в LSM, если она доступна
if LSM then
    LSM:Register("sound", "SHM: Beware",
                 "Interface\\AddOns\\SimpleHealerMana\\Sounds\\beware.ogg")
    LSM:Register("sound", "SHM: Air Horn",
                 "Interface\\AddOns\\SimpleHealerMana\\Sounds\\AirHorn.ogg")
    LSM:Register("sound", "SHM: Alarm",
                 "Interface\\AddOns\\SimpleHealerMana\\Sounds\\alarm1.wav")
    LSM:Register("sound", "PvP Flag", "Sound\\Spells\\PVPFlagTaken.wav")
    LSM:Register("sound", "Level Up", "Sound\\Interface\\LevelUp.wav")
end
local UpdateMana -- Предварительное объявление для использования в скриптах выше
frame:SetSize(200, 100)
frame:SetPoint("CENTER", UIParent, "CENTER", 100, -100)
frame:SetMovable(true)

frame:SetFrameStrata("BACKGROUND")

-- Создаем скрытую кнопку для перетаскивания (как в Decursive)
local dragHandle = CreateFrame("Button", nil, frame)
dragHandle:SetSize(16, 16)
dragHandle:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", 0, 2)
dragHandle:SetFrameLevel(frame:GetFrameLevel() + 10)
dragHandle:EnableMouse(true)
dragHandle:RegisterForDrag("LeftButton")
dragHandle:RegisterForClicks("RightButtonUp")
dragHandle:SetScript("OnClick", function(self, button)
    if button == "RightButton" then
        InterfaceOptionsFrame_OpenToCategory(SimpleHealerManaOptionsPanel)
    end
end)

-- Текстура наполнения центра (чтобы не был пустым)
local bg = dragHandle:CreateTexture(nil, "BACKGROUND")
bg:SetPoint("TOPLEFT", 1, -1)
bg:SetPoint("BOTTOMRIGHT", -1, 1)
bg:SetTexture("Interface\\Buttons\\WHITE8X8")
bg:SetVertexColor(0, 0.4, 0.7, 0.4) -- Более прозрачный внутри

-- Внешнее свечение (блюр)
local glow = dragHandle:CreateTexture(nil, "OVERLAY")
glow:SetAllPoints()
glow:SetTexture("Interface\\Buttons\\CheckButtonHilight")
glow:SetBlendMode("ADD")
glow:SetVertexColor(0, 0.6, 1, 0.6) -- Более прозрачное свечение

dragHandle:SetAlpha(0)

dragHandle:SetScript("OnEnter", function(self)
    if SimpleHealerManaDB and SimpleHealerManaDB.disabled then return end
    self:SetAlpha(1)
    UpdateMana()
end)
dragHandle:SetScript("OnLeave", function(self)
    if not self.isLocked then self:SetAlpha(0) end
    UpdateMana()
end)

dragHandle:SetScript("OnDragStart", function(self)
    if IsAltKeyDown() then frame:StartMoving() end
end)
dragHandle:SetScript("OnDragStop", function(self)
    frame:StopMovingOrSizing()
    local point, _, relativePoint, xOfs, yOfs = frame:GetPoint()
    SimpleHealerManaDB = SimpleHealerManaDB or {}
    SimpleHealerManaDB.point = point
    SimpleHealerManaDB.relativePoint = relativePoint
    SimpleHealerManaDB.x = xOfs
    SimpleHealerManaDB.y = yOfs
end)

-- Невидимая область для обнаружения аддона при наведении (увеличенная)
local invisibleFrame = CreateFrame("Frame", nil, frame)
invisibleFrame:SetSize(220, 120)
invisibleFrame:SetPoint("CENTER", frame, "CENTER", 0, 0)
invisibleFrame:EnableMouse(true)
invisibleFrame:SetFrameLevel(frame:GetFrameLevel() + 1)
local invTex = invisibleFrame:CreateTexture(nil, "BACKGROUND")
invTex:SetAllPoints()
invTex:SetTexture(0, 0, 0, 0.01) -- Почти прозрачная, но делает фрейм "осязаемым" для мыши
invisibleFrame:SetScript("OnEnter", function()
    if SimpleHealerManaDB and SimpleHealerManaDB.disabled then return end
    dragHandle:SetAlpha(1)
    UpdateMana()
end)
invisibleFrame:SetScript("OnLeave", function()
    if not dragHandle.isLocked then dragHandle:SetAlpha(0) end
    UpdateMana()
end)

-- Команда для поиска аддона
SLASH_SIMPLEHEALERMANA1 = "/shm"
SlashCmdList["SIMPLEHEALERMANA"] = function(msg)
    if dragHandle:GetAlpha() == 0 then
        dragHandle:SetAlpha(1)
        dragHandle.isLocked = true
        print(
            "[SimpleHealerMana]: Хандл подсвечен. Зажмите Alt для перемещения. Введите /shm снова, чтобы скрыть.")
    else
        dragHandle:SetAlpha(0)
        dragHandle.isLocked = false
    end
end

local rows = {}
local lastAlerts = {} -- Для отслеживания времени последнего уведомления (по unit)
local alertTimer = 0 -- Для интервала проверки

-- Функция создания новой строки текста
local function CreateRow(i)
    local row = frame:CreateFontString(nil, "OVERLAY")
    row:SetFont("Fonts\\FRIZQT__.TTF", 14, "OUTLINE")
    row:SetShadowOffset(1, -1)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(i - 1) * 18)
    return row
end

-- Функция определения, является ли единица хилом
local function IsHealer(unit)
    if not UnitExists(unit) then return false end

    -- 1. Детекция роли через backport API Sirus (UnitGroupRolesAssigned возвращает 3 значения)
    local isTank, isHealer, isDamage = UnitGroupRolesAssigned(unit)
    if isHealer then return true end
    if isTank or isDamage then return false end

    -- 2. Если роли нет, проверяем таланты игрока (самый надежный метод для себя)
    if UnitIsUnit(unit, "player") then
        local _, class = UnitClass("player")
        local specGroup = GetActiveTalentGroup()
        local _, _, t1 = GetTalentTabInfo(1, nil, nil, specGroup)
        local _, _, t2 = GetTalentTabInfo(2, nil, nil, specGroup)
        local _, _, t3 = GetTalentTabInfo(3, nil, nil, specGroup)
        t1, t2, t3 = t1 or 0, t2 or 0, t3 or 0

        -- Паладин: 1-Свет, 2-Прот, 3-Ретри. Прист: 1-ДК, 2-Холи, 3-ШП. Шам/Дру: 3-Ресто.
        if class == "PALADIN" then
            return t1 > t2 and t1 > t3
        elseif class == "PRIEST" then
            return t1 > t3 or t2 > t3
        elseif class == "SHAMAN" or class == "DRUID" then
            return t3 > t1 and t3 > t2
        end
    end

    -- 3. Поддержка LibGroupTalents-1.0 (используется в ElvUI и других аддонах на Sirus)
    -- Это позволяет видеть роли других игроков, даже если сервер их не передает.
    local LibStub = _G.LibStub
    local LGT = LibStub and LibStub("LibGroupTalents-1.0", true)
    if LGT then
        local role = LGT:GetUnitRole(unit)
        if role == "healer" then return true end
        if role and role ~= "unknown" then return false end
    end

    return false
end

-- Функция поиска хилов и обновления данных
local lastAlerts = {}
local lastKnownMana = {} -- Кеш маны: [UnitName] = {cur, max}

-- Умная функция получения маны
local function GetUnitMana(unit)
    -- Сначала пробуем получить данные напрямую
    local max = UnitPowerMax(unit, 0)
    if max == 0 then return 0, 0 end

    local cur = UnitPower(unit, 0)
    local name = UnitName(unit)

    -- Если сервер отдает данные (мана > 0) или юнит прямо сейчас использует ману как основной ресурс
    if cur > 0 or UnitPowerType(unit) == 0 then
        lastKnownMana[name] = {cur = cur, max = max}
        return cur, max
    end

    -- Если данных нет (сервер шлет 0 для формы медведя/кота), берем из памяти
    if lastKnownMana[name] then
        return lastKnownMana[name].cur, lastKnownMana[name].max
    end

    -- Если истории нет (друид зашел в игру сразу в медведе), придется показать 0
    return 0, max
end

UpdateMana = function()
    local db = SimpleHealerManaDB
    if not db then return end

    local visibility = db.visibility or "group"
    local alertMode = db.alertMode or "off"
    local alertThreshold = db.alertThreshold or 10
    local alertInterval = db.alertInterval or 30
    local alertMsg = db.alertMsg or "off"
    local alertSound = db.alertSound or "None"

    -- Если открыто окно настроек, используем значения из UI для предпросмотра
    if SimpleHealerManaOptionsPanel and SimpleHealerManaOptionsPanel:IsVisible() then
        visibility = UIDropDownMenu_GetSelectedValue(
                         SimpleHealerManaVisibilityDropdown) or visibility
        alertMode = UIDropDownMenu_GetSelectedValue(SHMAlertMode) or alertMode
        alertThreshold = UIDropDownMenu_GetSelectedValue(SHMAlertThreshold) or
                             alertThreshold
        alertInterval = UIDropDownMenu_GetSelectedValue(SHMAlertInterval) or
                            alertInterval
        alertMsg = UIDropDownMenu_GetSelectedValue(SHMAlertMsg) or alertMsg
        alertSound = UIDropDownMenu_GetSelectedValue(SHMAlertSound) or
                         alertSound
    end

    local inGroup = (GetNumRaidMembers() > 0) or (GetNumPartyMembers() > 0)
    -- Проверка наведения теперь зависит только от прозрачности хандла (который активируется через OnEnter)
    local isHovered = (dragHandle:GetAlpha() > 0)

    -- Если аддон выключен ИЛИ выставлен режим "В группе" и мы не в группе (и при этом не навели мышкой)
    if db.disabled or (visibility == "group" and not inGroup and not isHovered) then
        for _, row in ipairs(rows) do row:Hide() end
        return
    end

    -- Принудительно скрываем все строки перед отрисовкой нового списка
    for _, row in ipairs(rows) do row:Hide() end

    local units = {}
    if GetNumRaidMembers() > 0 then
        for i = 1, GetNumRaidMembers() do
            table.insert(units, "raid" .. i)
        end
    elseif GetNumPartyMembers() > 0 then
        for i = 1, GetNumPartyMembers() do
            table.insert(units, "party" .. i)
        end
        table.insert(units, "player")
    else
        table.insert(units, "player")
    end

    local healerCount = 0
    for _, unit in ipairs(units) do
        if IsHealer(unit) then
            healerCount = healerCount + 1
            if not rows[healerCount] then
                rows[healerCount] = CreateRow(healerCount)
            end

            local curMana, maxPower = GetUnitMana(unit)
            local mana = 0
            if maxPower > 0 then
                mana = math.floor((curMana / maxPower) * 100)
            end

            local name = UnitName(unit)
            local _, class = UnitClass(unit)
            local color = RAID_CLASS_COLORS[class] or {r = 1, g = 1, b = 1}

            local hasDrink, hasInerv, hasPlea, hasHymn
            local drinkIcon, inervIcon, pleaIcon, hymnIcon
            for j = 1, 40 do
                local bName, _, icon = UnitBuff(unit, j)
                if not bName then break end

                if bName == "Питье" or bName ==
                    "Восполнение маны" then
                    hasDrink = true
                    drinkIcon = icon
                elseif bName == "Озарение" then
                    hasInerv = true
                    inervIcon = icon
                elseif bName == "Святая клятва" then
                    hasPlea = true
                    pleaIcon = icon
                elseif bName == "Гимн надежды" then
                    hasHymn = true
                    hymnIcon = icon
                end
            end

            local regenStatus = ""
            if hasDrink then
                regenStatus = string.format(
                                  " |T%s:14:14:0:0|t|cffFFD100Пьет|r",
                                  drinkIcon)
            elseif hasInerv then
                regenStatus = string.format(
                                  " |T%s:14:14:0:0|t|cff00ff00Озарение|r",
                                  inervIcon)
            elseif hasPlea then
                regenStatus = string.format(
                                  " |T%s:14:14:0:0|t|cff00ccffКлятва|r",
                                  pleaIcon)
            elseif hasHymn then
                regenStatus = string.format(
                                  " |T%s:14:14:0:0|t|cffddbbffГимн|r",
                                  hymnIcon)
            end

            if UnitIsDeadOrGhost(unit) then
                rows[healerCount]:SetText(string.format(
                                              "|cff%02x%02x%02x%s|r: |TInterface\\TargetingFrame\\UI-TargetingFrame-Skull:14:14:0:0|t |cffFF7F7FМертв|r",
                                              color.r * 255, color.g * 255,
                                              color.b * 255, name))
            else
                rows[healerCount]:SetText(string.format(
                                              "|cff%02x%02x%02x%s|r: %d%s",
                                              color.r * 255, color.g * 255,
                                              color.b * 255, name, mana,
                                              regenStatus))
            end
            rows[healerCount]:Show()
        end
    end

    -- Возвращаем сообщение об ожидании только при наведении (если хандл активен), если хилов нет
    if healerCount == 0 then
        if dragHandle:GetAlpha() > 0 then
            if not rows[1] then rows[1] = CreateRow(1) end
            rows[1]:SetText("|cffffff00Ожидание хилов...|r")
            rows[1]:Show()
            healerCount = 1
        end
    end

    -- Система уведомлений
    if alertMode ~= "off" then
        local inCombat = UnitAffectingCombat("player")
        if alertMode == "always" or (alertMode == "combat" and inCombat) then
            for _, unit in ipairs(units) do
                if IsHealer(unit) and not UnitIsDeadOrGhost(unit) then
                    local curMana, maxPower = GetUnitMana(unit)
                    if maxPower > 0 then
                        local mana = (curMana / maxPower) * 100
                        local name = UnitName(unit)

                        if mana <= alertThreshold then
                            local canAlert = false
                            if alertInterval == "off" then
                                if not lastAlerts[name] then
                                    canAlert = true
                                end
                            else
                                if not lastAlerts[name] or
                                    (GetTime() - lastAlerts[name] >
                                        alertInterval) then
                                    canAlert = true
                                end
                            end

                            if canAlert then
                                lastAlerts[name] = GetTime()
                                if alertSound and alertSound ~= "None" then
                                    local path = alertSound
                                    if LSM then
                                        path =
                                            LSM:Fetch("sound", alertSound) or
                                                alertSound
                                    end
                                    PlaySoundFile(path, "Master")
                                end

                                local _, class = UnitClass(unit)
                                local color =
                                    RAID_CLASS_COLORS[class] or
                                        {r = 1, g = 1, b = 1}
                                -- Берем системные цвета из массива RAID_CLASS_COLORS
                                local r, g, b = math.floor(color.r * 255),
                                                math.floor(color.g * 255),
                                                math.floor(color.b * 255)
                                local msg = string.format(
                                                "|cff00ccffУ игрока |cff%02x%02x%02x%s|cff00ccff мало маны (|cffffffff%d%%|cff00ccff)!|r",
                                                r, g, b, name, math.floor(mana))

                                if alertMsg == "chat" or alertMsg == "all" then
                                    DEFAULT_CHAT_FRAME:AddMessage(
                                        "|cff00ccff[SHM]:|r " .. msg)
                                end
                                if alertMsg == "center" or alertMsg == "all" then
                                    RaidNotice_AddMessage(RaidWarningFrame, msg,
                                                          ChatTypeInfo["RAID_WARNING"])
                                end
                            end
                        else
                            -- Сбрасываем флаг уведомления, если мана поднялась выше порога + 5%
                            -- (Для порога 90% это будет 95%, для 95% - 100%)
                            local resetThreshold = math.min(100,
                                                            alertThreshold + 5)
                            if mana > resetThreshold then
                                lastAlerts[name] = nil
                            end
                        end
                    end
                end
            end
        end
    end

    for i = healerCount + 1, #rows do rows[i]:Hide() end
end

-- Иконка у миникарты
local function CreateMinimapButton()
    local btn = CreateFrame("Button", "SimpleHealerManaMinimapButton", Minimap)
    btn:SetSize(31, 31)
    btn:SetFrameLevel(8)
    btn:SetHighlightTexture(
        "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local background = btn:CreateTexture(nil, "BACKGROUND")
    background:SetSize(20, 20)
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetPoint("CENTER")

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetTexture("Interface\\Icons\\Spell_Holy_GreaterHeal")
    icon:SetPoint("CENTER")

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")

    local function UpdatePosition()
        local angle = SimpleHealerManaDB.minimapPos or 45
        local x = math.cos(math.rad(angle)) * 80
        local y = math.sin(math.rad(angle)) * 80
        btn:SetPoint("CENTER", Minimap, "CENTER", x, y)
    end

    btn:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function(self)
            local x, y = GetCursorPosition()
            local mx, my = Minimap:GetCenter()
            local scale = Minimap:GetEffectiveScale()
            local angle = math.deg(math.atan2(y / scale - my, x / scale - mx))
            SimpleHealerManaDB.minimapPos = angle
            UpdatePosition()
        end)
    end)

    btn:SetScript("OnDragStop",
                  function(self) self:SetScript("OnUpdate", nil) end)
    btn:RegisterForDrag("LeftButton")
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    btn:SetScript("OnClick", function(self, button)
        if button == "LeftButton" then
            SimpleHealerManaDB.disabled = not SimpleHealerManaDB.disabled
            if SimpleHealerManaDB.disabled then
                icon:SetVertexColor(0.4, 0.4, 0.4) -- Серый цвет
                print(
                    "|cffFFFF00[SimpleHealerMana]:|r |cffFF7F7FОтключен.|r")
            else
                icon:SetVertexColor(1, 1, 1) -- Обычный цвет
                print(
                    "|cffFFFF00[SimpleHealerMana]:|r |cff7FFF7FВключен.|r")
            end
            UpdateMana()
        elseif button == "RightButton" then
            InterfaceOptionsFrame_OpenToCategory(SimpleHealerManaOptionsPanel)
        end
    end)

    -- Установка начального цвета иконки
    if SimpleHealerManaDB.disabled then
        icon:SetVertexColor(0.4, 0.4, 0.4)
    else
        icon:SetVertexColor(1, 1, 1)
    end

    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("SimpleHealerMana")
        GameTooltip:AddLine(
            "|cffFFFFFFЛКМ:|r Вкл/Выкл отображение", 1, 1,
            1)
        GameTooltip:AddLine("|cffFFFFFFПКМ:|r Настройки", 1, 1, 1)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    UpdatePosition()
end

-- Хелпер для создания выпадающих списков
local function CreateLabeledDropdown(parent, labelText, name, width, options,
                                     point, relative, x, y, onSelect, isSound)
    local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint(point, relative, point, x, y)
    label:SetText(labelText)

    local dropdown =
        CreateFrame("Frame", name, parent, "UIDropDownMenuTemplate")
    dropdown:SetPoint("LEFT", label, "LEFT", 200, -2)
    UIDropDownMenu_SetWidth(dropdown, width)

    UIDropDownMenu_Initialize(dropdown, function(self)
        for i, opt in ipairs(options) do
            local info = UIDropDownMenu_CreateInfo()
            info.text = opt.text
            info.value = opt.value
            info.func = function(button)
                if isSound then
                    -- Проверка: кликнули по динамику в начале текста
                    local mouseX = GetCursorPosition()
                    local scale = button:GetEffectiveScale()
                    local btnLeft = button:GetLeft() * scale
                    local clickX = mouseX - btnLeft

                    -- Динамик стоит первым (20 пикселей) + отступ. 
                    -- Зона превью примерно до 55 пикселей.
                    if clickX < (55 * scale) then
                        if opt.value ~= "None" then
                            local soundPath = opt.value
                            if LSM then
                                soundPath =
                                    LSM:Fetch("sound", opt.value) or opt.value
                            end
                            PlaySoundFile(soundPath, "Master")
                        end
                        return -- Не закрываем меню и не выбираем
                    end
                end

                -- При выборе устанавливаем текст БЕЗ иконки и без длинного пути
                local cleanText = opt.text:gsub("|T.-|t%s*", "")
                cleanText = cleanText:match("([^\\/]+)$") or cleanText
                UIDropDownMenu_SetSelectedValue(dropdown, opt.value)
                UIDropDownMenu_SetText(dropdown, cleanText)
                UpdateMana()
                if onSelect then onSelect(opt.value) end
                CloseDropDownMenus()
            end
            info.notCheckable = true
            info.keepShownOnClick = isSound
            UIDropDownMenu_AddButton(info)
        end
    end)

    -- Выравнивание текста в самом выпадающем списке (когда он закрыт)
    local text = _G[name .. "Text"]
    if text then
        text:SetJustifyH("LEFT")
        text:ClearAllPoints()
        text:SetPoint("LEFT", dropdown, "LEFT", 25, 2)
    end

    return dropdown, label
end

-- Настройки в интерфейсе
local function CreateOptions()
    local panel = CreateFrame("Frame", "SimpleHealerManaOptionsPanel", UIParent)
    panel.name = "SimpleHealerMana"

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("SimpleHealerMana")

    -- Заголовок отображения
    local displayTitle =
        panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    displayTitle:SetPoint("TOPLEFT", 16, -50)
    displayTitle:SetText("Настройки фрейма")

    -- 1. Видимость
    local visibilityDropdown = CreateLabeledDropdown(panel,
                                                     "Видимость:",
                                                     "SimpleHealerManaVisibilityDropdown",
                                                     150, {
        {text = "Всегда", value = "always"},
        {text = "В группе", value = "group"}
    }, "TOPLEFT", panel, 20, -80)

    -- 2. Масштаб
    local scaleLabel = panel:CreateFontString(nil, "ARTWORK",
                                              "GameFontHighlight")
    scaleLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 20, -115)
    scaleLabel:SetText("Масштаб:")

    local scaleSlider = CreateFrame("Slider", "SimpleHealerManaScaleSlider",
                                    panel, "OptionsSliderTemplate")
    scaleSlider:SetPoint("LEFT", scaleLabel, "LEFT", 218, 0)
    scaleSlider:SetMinMaxValues(0.5, 2.0)
    scaleSlider:SetValueStep(0.05)
    scaleSlider:SetWidth(150)
    _G[scaleSlider:GetName() .. "Low"]:SetText("0.5")
    _G[scaleSlider:GetName() .. "High"]:SetText("2.0")
    scaleSlider:SetScript("OnValueChanged", function(self, value)
        value = math.floor(value * 20 + 0.5) / 20
        frame:SetScale(value)
        _G[self:GetName() .. "Text"]:SetText(string.format("%.2f", value))
    end)

    -- 3. Кнопка позиции
    local showPosBtn =
        CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    showPosBtn:SetSize(140, 24)
    showPosBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 20, -150)
    showPosBtn:SetText("Показать позицию")
    showPosBtn:SetScript("OnClick", function(self)
        if dragHandle:GetAlpha() == 0 then
            dragHandle:SetAlpha(1)
            dragHandle.isLocked = true
            self:SetText("Скрыть позицию")
        else
            dragHandle:SetAlpha(0)
            dragHandle.isLocked = false
            self:SetText("Показать позицию")
        end
        UpdateMana()
    end)

    -- Заголовок уведомлений
    local alertTitle = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    alertTitle:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -200)
    alertTitle:SetText("Уведомления о мане хилов")

    -- 4. Предупреждение (Режим)
    local modeDropdown = CreateLabeledDropdown(panel,
                                               "Предупреждение:",
                                               "SHMAlertMode", 150, {
        {text = "Выкл", value = "off"},
        {text = "В бою", value = "combat"},
        {text = "Всегда", value = "always"}
    }, "TOPLEFT", panel, 20, -230)

    -- 5. Интервал
    local intervals = {{text = "Выкл", value = "off"}}
    for i = 10, 60, 10 do
        table.insert(intervals, {text = i .. " сек", value = i})
    end
    local intervalDropdown = CreateLabeledDropdown(panel,
                                                   "Интервал уведомлений:",
                                                   "SHMAlertInterval", 150,
                                                   intervals, "TOPLEFT", panel,
                                                   20, -265)

    -- 5.5 Напоминать
    local remindDropdown = CreateLabeledDropdown(panel, "Напоминать:",
                                                 "SHMAlertRemind", 150, {
        {text = "Выкл", value = "off"},
        {text = "После боя", value = "after_combat"},
        {text = "В начале боя", value = "on_pull"},
        {text = "Всегда", value = "always"}
    }, "TOPLEFT", panel, 20, -300)

    -- 6. Порог
    local thresholds = {}
    for i = 0, 90, 10 do
        table.insert(thresholds, {text = i .. "%", value = i})
    end
    local thresholdDropdown = CreateLabeledDropdown(panel,
                                                    "Порог срабатывания:",
                                                    "SHMAlertThreshold", 150,
                                                    thresholds, "TOPLEFT",
                                                    panel, 20, -335)

    -- 7. Сообщение
    local msgDropdown = CreateLabeledDropdown(panel, "Сообщение:",
                                              "SHMAlertMsg", 150, {
        {text = "Выкл", value = "off"},
        {text = "В чате", value = "chat"},
        {text = "По центру", value = "center"},
        {text = "Везде", value = "all"}
    }, "TOPLEFT", panel, 20, -370)

    -- 8. Выбор звука
    local sIcon = "|TInterface\\Common\\VoiceChat-Speaker:16:16:0:0|t  "
    local sounds = {}
    table.insert(sounds, {text = "Нет", value = "None"})

    if LSM then
        -- Если есть LSM, берем список звуков оттуда
        local lsmSounds = LSM:List("sound")
        for _, name in ipairs(lsmSounds) do
            local n = name:lower()
            if n ~= "none" and n ~= "stop running" then
                table.insert(sounds, {text = sIcon .. name, value = name})
            end
        end
    else
        -- Fallback: наш проверенный хардкод
        local fallback = {
            {
                "SHM: Beware",
                "Interface\\AddOns\\SimpleHealerMana\\Sounds\\beware.ogg"
            },
            {
                "SHM: Air Horn",
                "Interface\\AddOns\\SimpleHealerMana\\Sounds\\AirHorn.ogg"
            },
            {
                "SHM: Alarm",
                "Interface\\AddOns\\SimpleHealerMana\\Sounds\\alarm1.wav"
            }, {"Level Up", "Sound\\Interface\\LevelUp.wav"},
            {"PvP Flag", "Sound\\Spells\\PVPFlagTaken.wav"},
            {"PvP Flag Horde", "Sound\\Spells\\PVPFlagTakenHorde.wav"},
            {"Bell Toll", "Sound\\Doodad\\BellTollHorde.wav"},
            {"Alarm Clock", "Sound\\Interface\\AlarmClockWarning3.wav"},
            {"Auction Open", "Sound\\Interface\\AuctionWindowOpen.wav"}
        }
        for _, item in ipairs(fallback) do
            table.insert(sounds, {text = sIcon .. item[1], value = item[2]})
        end
    end

    local soundDropdown = CreateLabeledDropdown(panel, "Звук:",
                                                "SHMAlertSound", 150, sounds,
                                                "TOPLEFT", panel, 20, -405,
                                                function(val)
        local path = val
        if LSM and val ~= "None" then
            path = LSM:Fetch("sound", val) or val
        end
        if path ~= "None" then PlaySoundFile(path, "Master") end
    end, true)
    -- Меню будет закрываться автоматически

    -- Кнопка Теста
    local testBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    testBtn:SetSize(140, 24)
    testBtn:SetPoint("TOPLEFT", alertTitle, "TOPLEFT", 0, -245)
    testBtn:SetText("Тест уведомления")
    testBtn:SetScript("OnClick", function()
        local sound = UIDropDownMenu_GetSelectedValue(soundDropdown)
        local msgType = UIDropDownMenu_GetSelectedValue(SHMAlertMsg)

        -- Звук
        if sound and sound ~= "None" then
            local path = sound
            if LSM then path = LSM:Fetch("sound", sound) or sound end
            PlaySoundFile(path, "Master")
        end

        -- Сообщение (выбор случайного цвета класса для разнообразия в тесте)
        local classes = {}
        for c in pairs(RAID_CLASS_COLORS) do table.insert(classes, c) end
        local rndClass = classes[math.random(1, #classes)]
        local color = RAID_CLASS_COLORS[rndClass]
        local r, g, b = math.floor(color.r * 255), math.floor(color.g * 255),
                        math.floor(color.b * 255)

        local msg = string.format(
                        "|cff00ccffТЕСТОВОЕ: У игрока |cff%02x%02x%02xТЕСТ|cff00ccff мало маны (|cffffffff15%%|cff00ccff)!|r",
                        r, g, b)

        if msgType == "chat" or msgType == "all" then
            DEFAULT_CHAT_FRAME:AddMessage("|cff00ccff[SHM]:|r " .. msg)
        end
        if msgType == "center" or msgType == "all" then
            RaidNotice_AddMessage(RaidWarningFrame, msg,
                                  ChatTypeInfo["RAID_WARNING"])
        end
    end)

    -- Колбэки
    panel.okay = function(self)
        SimpleHealerManaDB.visibility = UIDropDownMenu_GetSelectedValue(
                                            SimpleHealerManaVisibilityDropdown)
        SimpleHealerManaDB.scale = scaleSlider:GetValue()
        SimpleHealerManaDB.alertMode = UIDropDownMenu_GetSelectedValue(
                                           SHMAlertMode)
        SimpleHealerManaDB.alertInterval =
            UIDropDownMenu_GetSelectedValue(SHMAlertInterval)
        SimpleHealerManaDB.alertRemind =
            UIDropDownMenu_GetSelectedValue(SHMAlertRemind)
        SimpleHealerManaDB.alertThreshold =
            UIDropDownMenu_GetSelectedValue(SHMAlertThreshold)
        SimpleHealerManaDB.alertMsg = UIDropDownMenu_GetSelectedValue(
                                          SHMAlertMsg)
        SimpleHealerManaDB.alertSound = UIDropDownMenu_GetSelectedValue(
                                            SHMAlertSound)
    end

    panel.cancel = function(self)
        frame:SetScale(SimpleHealerManaDB.scale or 1.0)
        UpdateMana()
    end

    panel.refresh = function(self)
        local db = SimpleHealerManaDB
        UIDropDownMenu_SetSelectedValue(SimpleHealerManaVisibilityDropdown,
                                        db.visibility or "group")
        UIDropDownMenu_SetText(SimpleHealerManaVisibilityDropdown,
                               (db.visibility == "always") and "Всегда" or
                                   "В группе")

        scaleSlider:SetValue(db.scale or 1.0)

        UIDropDownMenu_SetSelectedValue(SHMAlertMode, db.alertMode or "off")
        UIDropDownMenu_SetSelectedValue(SHMAlertInterval, db.alertInterval or 30)
        UIDropDownMenu_SetSelectedValue(SHMAlertRemind, db.alertRemind or "off")
        UIDropDownMenu_SetSelectedValue(SHMAlertThreshold,
                                        db.alertThreshold or 10)
        UIDropDownMenu_SetSelectedValue(SHMAlertMsg, db.alertMsg or "off")
        UIDropDownMenu_SetSelectedValue(SHMAlertSound, db.alertSound or "None")

        -- Обновление текста в списках
        UIDropDownMenu_SetText(SHMAlertMode,
                               db.alertMode == "off" and "Выкл" or
                                   (db.alertMode == "combat" and "В бою" or
                                       "Всегда"))
        UIDropDownMenu_SetText(SHMAlertInterval,
                               db.alertInterval == "off" and "Выкл" or
                                   (db.alertInterval or 30) .. " сек")
        UIDropDownMenu_SetText(SHMAlertRemind,
                               db.alertRemind == "off" and "Выкл" or
                                   (db.alertRemind == "after_combat" and
                                       "После боя" or
                                       (db.alertRemind == "on_pull" and
                                           "В начале боя" or
                                           "Всегда")))
        UIDropDownMenu_SetText(SHMAlertThreshold,
                               (db.alertThreshold or 10) .. "%")
        UIDropDownMenu_SetText(SHMAlertMsg,
                               db.alertMsg == "off" and "Выкл" or
                                   (db.alertMsg == "chat" and "В чате" or
                                       (db.alertMsg == "center" and
                                           "По центру" or "Везде")))

        -- Поиск имени звука (чистое название без иконки)
        local soundName = "Нет"
        if db.alertSound and db.alertSound ~= "None" then
            -- Если это путь к файлу, берем только имя файла
            soundName = tostring(db.alertSound):match("([^\\/]+)$") or
                            tostring(db.alertSound)
        end
        UIDropDownMenu_SetText(SHMAlertSound, soundName)
    end

    InterfaceOptions_AddCategory(panel)
end

-- События для обновления
frame:RegisterEvent("UNIT_POWER")
frame:RegisterEvent("UNIT_MAXPOWER")
frame:RegisterEvent("UNIT_DISPLAYPOWER")
frame:RegisterEvent("UNIT_AURA")
frame:RegisterEvent("PARTY_MEMBERS_CHANGED")
frame:RegisterEvent("RAID_ROSTER_UPDATE")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("ADDON_LOADED")

frame:SetScript("OnEvent", function(self, event, arg1)
    if event == "PLAYER_REGEN_DISABLED" then
        if SimpleHealerManaDB and not SimpleHealerManaDB.disabled then
            -- Если включено напоминание "В начале боя" или "Всегда"
            if SimpleHealerManaDB.alertRemind == "on_pull" or
                SimpleHealerManaDB.alertRemind == "always" then

                -- Сбрасываем историю для чистоты эксперимента
                lastAlerts = {}

                -- Принудительная проверка маны (как в main loop, но одноразово)
                local units = {}
                if GetNumRaidMembers() > 0 then
                    for i = 1, GetNumRaidMembers() do
                        table.insert(units, "raid" .. i)
                    end
                elseif GetNumPartyMembers() > 0 then
                    for i = 1, GetNumPartyMembers() do
                        table.insert(units, "party" .. i)
                    end
                    table.insert(units, "player")
                else
                    table.insert(units, "player")
                end

                local threshold = SimpleHealerManaDB.alertThreshold or 10
                for _, unit in ipairs(units) do
                    if IsHealer(unit) then
                        local curMana, maxPower = GetUnitMana(unit)
                        if maxPower > 0 then
                            local mana = (curMana / maxPower) * 100
                            if mana <= threshold then
                                local name = UnitName(unit)
                                local _, class = UnitClass(unit)
                                local color =
                                    RAID_CLASS_COLORS[class] or
                                        {r = 1, g = 1, b = 1}
                                local r, g, b = math.floor(color.r * 255),
                                                math.floor(color.g * 255),
                                                math.floor(color.b * 255)
                                local msg = string.format(
                                                "|cff00ccffУ игрока |cff%02x%02x%02x%s|cff00ccff мало маны (|cffffffff%d%%|cff00ccff)!|r",
                                                r, g, b, name, math.floor(mana))

                                if SimpleHealerManaDB.alertSound and
                                    SimpleHealerManaDB.alertSound ~= "None" then
                                    local path = SimpleHealerManaDB.alertSound
                                    if LSM then
                                        path = LSM:Fetch("sound", path) or path
                                    end
                                    PlaySoundFile(path, "Master")
                                end

                                if SimpleHealerManaDB.alertMsg == "chat" or
                                    SimpleHealerManaDB.alertMsg == "all" then
                                    DEFAULT_CHAT_FRAME:AddMessage(
                                        "|cff00ccff[SHM]:|r " .. msg)
                                end
                                if SimpleHealerManaDB.alertMsg == "center" or
                                    SimpleHealerManaDB.alertMsg == "all" then
                                    RaidNotice_AddMessage(RaidWarningFrame, msg,
                                                          ChatTypeInfo["RAID_WARNING"])
                                end
                            end
                        end
                    end
                end
            elseif SimpleHealerManaDB.alertMode == "combat" or
                SimpleHealerManaDB.alertMode == "always" then
                -- Если напоминалка выключена, но включен основной режим - просто сбрасываем историю
                lastAlerts = {}
            end
        end
        UpdateMana()
    end

    if event == "PLAYER_REGEN_ENABLED" then
        if SimpleHealerManaDB and not SimpleHealerManaDB.disabled and
            (SimpleHealerManaDB.alertRemind == "after_combat" or
                SimpleHealerManaDB.alertRemind == "always") then
            local units = {}
            if GetNumRaidMembers() > 0 then
                for i = 1, GetNumRaidMembers() do
                    table.insert(units, "raid" .. i)
                end
            elseif GetNumPartyMembers() > 0 then
                for i = 1, GetNumPartyMembers() do
                    table.insert(units, "party" .. i)
                end
                table.insert(units, "player")
            else
                table.insert(units, "player")
            end

            local threshold = SimpleHealerManaDB.alertThreshold or 30
            for _, unit in ipairs(units) do
                if IsHealer(unit) then
                    local curMana, maxPower = GetUnitMana(unit)
                    if maxPower > 0 then
                        local mana = (curMana / maxPower) * 100
                        if mana <= threshold then
                            local name = UnitName(unit)
                            local _, class = UnitClass(unit)
                            local color =
                                RAID_CLASS_COLORS[class] or
                                    {r = 1, g = 1, b = 1}
                            local r, g, b = math.floor(color.r * 255),
                                            math.floor(color.g * 255),
                                            math.floor(color.b * 255)
                            local msg = string.format(
                                            "|cff00ccffУ игрока |cff%02x%02x%02x%s|cff00ccff мало маны (|cffffffff%d%%|cff00ccff)!|r",
                                            r, g, b, name, math.floor(mana))

                            if SimpleHealerManaDB.alertSound and
                                SimpleHealerManaDB.alertSound ~= "None" then
                                local path = SimpleHealerManaDB.alertSound
                                if LSM then
                                    path = LSM:Fetch("sound", path) or path
                                end
                                PlaySoundFile(path, "Master")
                            end

                            if SimpleHealerManaDB.alertMsg == "chat" or
                                SimpleHealerManaDB.alertMsg == "all" then
                                DEFAULT_CHAT_FRAME:AddMessage(
                                    "|cff00ccff[SHM]:|r " .. msg)
                            end
                            if SimpleHealerManaDB.alertMsg == "center" or
                                SimpleHealerManaDB.alertMsg == "all" then
                                RaidNotice_AddMessage(RaidWarningFrame, msg,
                                                      ChatTypeInfo["RAID_WARNING"])
                            end
                        end
                    end
                end
            end
        end
    end

    if event == "ADDON_LOADED" and arg1 == "SimpleHealerMana" then
        SimpleHealerManaDB = SimpleHealerManaDB or {}
        SimpleHealerManaDB.visibility = SimpleHealerManaDB.visibility or "group"
        SimpleHealerManaDB.disabled = SimpleHealerManaDB.disabled or false
        SimpleHealerManaDB.scale = SimpleHealerManaDB.scale or 1.0

        -- Дефолты уведомлений
        SimpleHealerManaDB.alertMode = SimpleHealerManaDB.alertMode or "off"
        SimpleHealerManaDB.alertInterval =
            SimpleHealerManaDB.alertInterval or "off"
        SimpleHealerManaDB.alertRemind = SimpleHealerManaDB.alertRemind or "off"
        SimpleHealerManaDB.alertThreshold =
            SimpleHealerManaDB.alertThreshold or 10
        SimpleHealerManaDB.alertMsg = SimpleHealerManaDB.alertMsg or "off"
        SimpleHealerManaDB.alertSound = SimpleHealerManaDB.alertSound or "None"

        if SimpleHealerManaDB.x then
            self:ClearAllPoints()
            self:SetPoint(SimpleHealerManaDB.point, UIParent,
                          SimpleHealerManaDB.relativePoint,
                          SimpleHealerManaDB.x, SimpleHealerManaDB.y)
        end

        self:SetScale(SimpleHealerManaDB.scale)

        CreateOptions()
        CreateMinimapButton()
    else
        UpdateMana()
    end
end)

-- Принудительное обновление каждые 0.05 секунды для моментальной реакции
local totalElapsed = 0
frame:SetScript("OnUpdate", function(self, elapsed)
    totalElapsed = totalElapsed + elapsed
    if totalElapsed > 0.05 then
        UpdateMana()
        totalElapsed = 0
    end
end)

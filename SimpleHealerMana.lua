local frame = CreateFrame("Frame", "SimpleHealerManaFrame", UIParent)
local UpdateMana -- Предварительное объявление для использования в скриптах выше
frame:SetSize(200, 100)
frame:SetPoint("CENTER", UIParent, "CENTER", 100, -100)
frame:SetMovable(true)

frame:SetFrameStrata("BACKGROUND")

-- Невидимая область для обнаружения аддона при наведении (увеличенная)
local invisibleFrame = CreateFrame("Frame", nil, frame)
invisibleFrame:SetSize(220, 120)
invisibleFrame:SetPoint("CENTER", frame, "CENTER", 0, 0)
invisibleFrame:EnableMouse(true)
invisibleFrame:SetFrameLevel(frame:GetFrameLevel() + 1)
invisibleFrame:SetScript("OnEnter", function() UpdateMana() end)
invisibleFrame:SetScript("OnLeave", function() UpdateMana() end)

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

-- Команда для поиска аддона
SLASH_SIMPLEHEALERMANA1 = "/shm"
SlashCmdList["SIMPLEHEALERMANA"] = function(msg)
    if dragHandle:GetAlpha() == 0 then
        dragHandle:SetAlpha(1)
        dragHandle.isLocked = true
        print(
            "|cff00ff00SHM:|r Хандл подсвечен. Зажмите Alt для перемещения. Введите /shm снова, чтобы скрыть.")
    else
        dragHandle:SetAlpha(0)
        dragHandle.isLocked = false
    end
end

local rows = {}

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
UpdateMana = function()
    local visibility = SimpleHealerManaDB and SimpleHealerManaDB.visibility or
                           "group"

    -- Если открыто окно настроек, используем значение из UI для предпросмотра
    if SimpleHealerManaOptionsPanel and SimpleHealerManaOptionsPanel:IsVisible() then
        local selectedID = UIDropDownMenu_GetSelectedID(
                               SimpleHealerManaVisibilityDropdown)
        if selectedID == 1 then
            visibility = "always"
        elseif selectedID == 2 then
            visibility = "group"
        end
    end

    local inGroup = (GetNumRaidMembers() > 0) or (GetNumPartyMembers() > 0)

    if (SimpleHealerManaDB and SimpleHealerManaDB.disabled) or
        (visibility == "group" and not inGroup) then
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

            local maxPower = UnitPowerMax(unit)
            local mana = 0
            if maxPower > 0 then
                mana = math.floor((UnitPower(unit) / maxPower) * 100)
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
                    hasDrink = true;
                    drinkIcon = icon
                elseif bName == "Озарение" then
                    hasInerv = true;
                    inervIcon = icon
                elseif bName == "Святая клятва" then
                    hasPlea = true;
                    pleaIcon = icon
                elseif bName == "Гимн надежды" then
                    hasHymn = true;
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
                                  " |T%s:14:14:0:0|t|cff00ff00Инер|r",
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

            rows[healerCount]:SetText(string.format(
                                          "|cff%02x%02x%02x%s|r: %d%s",
                                          color.r * 255, color.g * 255,
                                          color.b * 255, name, mana, regenStatus))
            rows[healerCount]:Show()
        end
    end

    -- Если включен режим "Всегда", показываем заполнитель при наведении на область аддона или квадратик
    local isHovered = dragHandle:IsMouseOver() or
                          (invisibleFrame and invisibleFrame:IsMouseOver())
    if visibility == "always" and healerCount == 0 and
        (isHovered or dragHandle.isLocked) then
        healerCount = 1
        if not rows[1] then rows[1] = CreateRow(1) end
        rows[1]:SetText("|cffFFD100Ожидание хилов...|r")
        rows[1]:Show()
        dragHandle:SetAlpha(1) -- Также подсвечиваем квадратик для удобства
    elseif healerCount == 0 and not dragHandle.isLocked then
        dragHandle:SetAlpha(0)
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
                    "|cffFFFF00[SimpleHealerMana]:|r |cffFF7F7FОтображение отключено.|r")
            else
                icon:SetVertexColor(1, 1, 1) -- Обычный цвет
                print(
                    "|cffFFFF00[SimpleHealerMana]:|r |cff7FFF7FОтображение включено.|r")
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

-- Настройки в интерфейсе
local function CreateOptions()
    local panel = CreateFrame("Frame", "SimpleHealerManaOptionsPanel", UIParent)
    panel.name = "SimpleHealerMana"

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("SimpleHealerMana Настройки")

    -- Выпадающий список "Отображение"
    local dropdownLabel = panel:CreateFontString(nil, "ARTWORK",
                                                 "GameFontHighlight")
    dropdownLabel:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -30)
    dropdownLabel:SetText("Отображение:")

    local dropdown = CreateFrame("Frame", "SimpleHealerManaVisibilityDropdown",
                                 panel, "UIDropDownMenuTemplate")
    dropdown:SetPoint("LEFT", dropdownLabel, "RIGHT", 10, -2)
    UIDropDownMenu_SetWidth(dropdown, 120)

    -- Слайдер масштаба (объявляем заранее для использования в колбэках)
    local scaleSlider = CreateFrame("Slider", "SimpleHealerManaScaleSlider",
                                    panel, "OptionsSliderTemplate")

    local function OnVisibilityClick(self)
        UIDropDownMenu_SetSelectedID(dropdown, self:GetID())
        UpdateMana() -- Предпросмотр
    end

    local function Initialize(self, level)
        local info = UIDropDownMenu_CreateInfo()
        info.func = OnVisibilityClick

        info.text = "Всегда"
        info.checked = (UIDropDownMenu_GetSelectedID(dropdown) == 1)
        UIDropDownMenu_AddButton(info)

        info.text = "В группе"
        info.checked = (UIDropDownMenu_GetSelectedID(dropdown) == 2)
        UIDropDownMenu_AddButton(info)
    end

    UIDropDownMenu_Initialize(dropdown, Initialize)

    -- Кнопка "Показать позицию"
    local showPosBtn =
        CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    showPosBtn:SetSize(160, 26)
    showPosBtn:SetPoint("TOPLEFT", dropdownLabel, "BOTTOMLEFT", 0, -20)
    showPosBtn:SetText(dragHandle.isLocked and "Скрыть позицию" or
                           "Показать позицию")

    showPosBtn:SetScript("OnClick", function()
        if dragHandle:GetAlpha() == 0 then
            dragHandle:SetAlpha(1)
            dragHandle.isLocked = true
            showPosBtn:SetText("Скрыть позицию")
        else
            dragHandle:SetAlpha(0)
            dragHandle.isLocked = false
            showPosBtn:SetText("Показать позицию")
        end
        UpdateMana()
    end)

    -- Слайдер масштаба (настройка свойств)
    local scaleLabel = panel:CreateFontString(nil, "ARTWORK",
                                              "GameFontHighlight")
    scaleLabel:SetPoint("TOPLEFT", showPosBtn, "BOTTOMLEFT", 0, -30)
    scaleLabel:SetText("Масштаб:")

    scaleSlider:SetPoint("TOPLEFT", scaleLabel, "BOTTOMLEFT", 0, -10)
    scaleSlider:SetMinMaxValues(0.5, 2.0)
    scaleSlider:SetValueStep(0.05)
    scaleSlider:SetWidth(200)

    _G[scaleSlider:GetName() .. "Low"]:SetText("0.5")
    _G[scaleSlider:GetName() .. "High"]:SetText("2.0")

    scaleSlider:SetScript("OnValueChanged", function(self, value)
        value = math.floor(value * 20 + 0.5) / 20 -- Округление до 0.05
        frame:SetScale(value) -- Предпросмотр
        _G[self:GetName() .. "Text"]:SetText(string.format("%.2f", value))
    end)

    -- Колбэки панели настроек
    panel.okay = function(self)
        SimpleHealerManaDB.visibility =
            (UIDropDownMenu_GetSelectedID(dropdown) == 1) and "always" or
                "group"
        SimpleHealerManaDB.scale = scaleSlider:GetValue()
    end

    panel.cancel = function(self)
        -- Возвращаем всё как было в БД
        frame:SetScale(SimpleHealerManaDB.scale or 1.0)
        UpdateMana()
    end

    panel.refresh = function(self)
        -- Синхронизируем UI с текущей БД
        local vis = SimpleHealerManaDB.visibility or "group"
        UIDropDownMenu_SetSelectedID(dropdown, (vis == "always") and 1 or 2)
        UIDropDownMenu_SetText(dropdown, (vis == "always") and "Всегда" or
                                   "В группе")

        local scale = SimpleHealerManaDB.scale or 1.0
        scaleSlider:SetValue(scale)
        _G[scaleSlider:GetName() .. "Text"]:SetText(string.format("%.2f", scale))
    end

    InterfaceOptions_AddCategory(panel)
end

-- События для обновления
frame:RegisterEvent("UNIT_POWER")
frame:RegisterEvent("UNIT_AURA")
frame:RegisterEvent("PARTY_MEMBERS_CHANGED")
frame:RegisterEvent("RAID_ROSTER_UPDATE")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("ADDON_LOADED")

frame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == "SimpleHealerMana" then
        SimpleHealerManaDB = SimpleHealerManaDB or {}
        SimpleHealerManaDB.visibility = SimpleHealerManaDB.visibility or "group"
        SimpleHealerManaDB.disabled = SimpleHealerManaDB.disabled or false
        SimpleHealerManaDB.scale = SimpleHealerManaDB.scale or 1.0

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

-- Принудительное обновление каждые 0.3 секунды для плавности маны
local totalElapsed = 0
frame:SetScript("OnUpdate", function(self, elapsed)
    totalElapsed = totalElapsed + elapsed
    if totalElapsed > 1 then
        UpdateMana()
        totalElapsed = 0
    end
end)

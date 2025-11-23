include("shared.lua")

surface.CreateFont("SW_Obj_Title",      {font="Roboto", size=20, weight=900, extended=true})
surface.CreateFont("SW_Obj_Desc",       {font="Roboto", size=16, weight=500, extended=true})
surface.CreateFont("SW_Obj_Icon",       {font="Roboto", size=18, weight=600, extended=true})
surface.CreateFont("SW_Obj_Banner",     {font="Roboto", size=40, weight=900, extended=true})
surface.CreateFont("SW_Obj_BannerSub",  {font="Roboto", size=20, weight=600, extended=true})

local STATE_ACTIVE = 0
local STATE_DONE   = 1
local STATE_FAILED = 2

Objectives = Objectives or {}
LastObjectives = LastObjectives or {}
local IconMaterials  = {}

-- баннер в центре экрана
local CurrentBanner = nil

local function GetIconMaterial(path)
    if not path or path == "" then return nil end
    if IconMaterials[path] then return IconMaterials[path] end

    local base = path

    -- если путь без расширения – сначала пробуем .png
    local candidate = base
    if not string.find(candidate, "%.") then
        candidate = candidate .. ".png"
    end

    -- если нет папки в пути – считаем, что это иконка sw_objective_console
    if not string.find(candidate, "/", 1, true) then
        candidate = "sw_objective_console/" .. candidate
    end

    local mat = Material(candidate, "smooth")
    if mat:IsError() then
        -- запасной вариант – пробуем как есть
        mat = Material(path, "smooth")
    end

    IconMaterials[path] = mat
    return mat
end

local function TriggerBanner(mainText, subText, color)
    CurrentBanner = {
        main   = mainText or "",
        sub    = subText or "",
        color  = color or Color(255, 180, 0),
        start  = CurTime(),
        life   = 3.5,   -- общее время жизни
    }
end

local function DrawBanner()
    local b = CurrentBanner
    if not b then return end

    local now = CurTime()
    local dt  = now - b.start
    if dt >= b.life then
        CurrentBanner = nil
        return
    end

    local frac = dt / b.life
    local alpha
    if frac < 0.2 then          -- плавный вход
        alpha = frac / 0.2
    elseif frac > 0.8 then      -- плавный выход
        alpha = (1 - frac) / 0.2
    else
        alpha = 1
    end
    alpha = math.Clamp(alpha, 0, 1)

    local sw, sh = ScrW(), ScrH()
    local barW   = math.min(sw * 0.7, 900)
    local barH   = 64
    local x      = (sw - barW) / 2
    local y      = sh * 0.18

    local bgCol = Color(20, 20, 40, math.floor(220 * alpha))
    local brCol = Color(b.color.r, b.color.g, b.color.b, math.floor(255 * alpha))
    local txtCol= Color(255, 230, 180, math.floor(255 * alpha))
    local subCol= Color(220, 220, 220, math.floor(255 * alpha))

    surface.SetDrawColor(bgCol)
    surface.DrawRect(x, y, barW, barH)

    surface.SetDrawColor(brCol)
    surface.DrawOutlinedRect(x, y, barW, barH, 2)

    -- «крылышки» по бокам
    local wingW, wingH = 70, 8
    local wy = y + barH/2 - wingH/2
    surface.DrawRect(x + 18, wy, wingW, wingH)
    surface.DrawRect(x + barW - 18 - wingW, wy, wingW, wingH)

    draw.SimpleText(
        b.main,
        "SW_Obj_Banner",
        sw / 2, y + barH/2 - 6,
        txtCol,
        TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER
    )

    if b.sub ~= "" then
        draw.SimpleText(
            b.sub,
            "SW_Obj_BannerSub",
            sw / 2, y + barH + 12,
            subCol,
            TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP
        )
    end
end

-- =========================
-- Синхронизация целей
-- =========================

net.Receive("SW_Obj_Sync", function()
    local newObjectives = {}

    local count = net.ReadUInt(8)
    for i = 1, count do
        local id    = net.ReadUInt(16)
        local title = net.ReadString()
        local desc  = net.ReadString()
        local icon  = net.ReadString()
        local state = net.ReadUInt(2)
        local order = net.ReadUInt(16)

        newObjectives[id] = {
            id    = id,
            title = title,
            desc  = desc,
            icon  = icon,
            state = state,
            order = order
        }
    end

    -- отлавливаем переходы состояний для баннера
    for id, obj in pairs(newObjectives) do
        local prev = LastObjectives[id]
        if prev and prev.state ~= obj.state then
            if obj.state == STATE_DONE then
                -- выполнено
                TriggerBanner("ЗАДАНИЕ ВЫПОЛНЕНО", obj.title or "", Color(250, 104, 0))
            elseif obj.state == STATE_FAILED then
                -- провалено
                TriggerBanner("ЗАДАНИЕ ПРОВАЛЕНО", obj.title or "", Color(255, 70, 70))
			-- elseif obj.state == STATE_FAILED then
                -- зона зачищена
            --    TriggerBanner("ЗОНА ЗАЧИЩЕНА", obj.title or "", Color(250, 104, 0))
            end
        end
    end

    Objectives     = newObjectives
    LastObjectives = {}

    for id, obj in pairs(Objectives) do
        LastObjectives[id] = { state = obj.state, title = obj.title }
    end

    hook.Run("SW_Obj_RefreshList")
end)

timer.Simple(2, function()
    if not IsValid(LocalPlayer()) then return end
    net.Start("SW_Obj_RequestSync")
    net.SendToServer()
end)

-- =========================
-- Рисование одной строки цели
-- =========================


-- Рисование строки цели внутри общего списка (без собственной панели)
local function DrawObjectiveRowInline(x, y, title, desc, state, iconPath)
    local isActive = (state == STATE_ACTIVE)

    -- базовые цвета для всех целей
    local baseTitleCol = Color(220, 245, 255)
    local baseDescCol  = Color(180, 220, 240)

    -- выполненные / проваленные делаем тусклыми
    local brightness = 1
    if state == STATE_DONE or state == STATE_FAILED then
        brightness = 0.4
    end

    local function Dim(c, f)
        return Color(c.r, c.g, c.b, math.floor(c.a * f))
    end

    local titleCol = Dim(baseTitleCol, brightness)
    local descCol  = Dim(baseDescCol,  brightness)

    local lineH = isActive and 46 or 30

    local boxSize = 14
    local bx = x + 10
    local by = y + 4

    -- чекбокс
    surface.SetDrawColor(40, 120, 160, math.floor(180 * brightness))
    surface.DrawRect(bx, by, boxSize, boxSize)
    surface.SetDrawColor(120, 200, 240, math.floor(220 * brightness))
    surface.DrawOutlinedRect(bx, by, boxSize, boxSize, 1)

    if state == STATE_DONE or state == STATE_FAILED then
        surface.SetDrawColor(120, 200, 240, math.floor(220 * brightness))
        surface.DrawRect(bx + 3, by + 3, boxSize - 6, boxSize - 6)
    end

    local textX = bx + boxSize + 8

    -- иконка
    local iconMat = GetIconMaterial(iconPath)
    if iconMat then
        local s = 16
        surface.SetMaterial(iconMat)
        surface.SetDrawColor(255,255,255, math.floor(220 * brightness))
        surface.DrawTexturedRect(textX, y + 2, s, s)
        textX = textX + s + 4
    end

    draw.SimpleText(
        title or "",
        "SW_Obj_Title",
        textX, y,
        titleCol,
        TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP
    )

    if isActive and desc and desc ~= "" then
        draw.SimpleText(
            desc,
            "SW_Obj_Desc",
            textX, y + 18,
            descCol,
            TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP
        )
    end

    return y + lineH + 2
end

-- =========================
-- Состояние эвакуации (таймер-консоль)
-- =========================

local lastEvacState = nil

local function GetEvacState()
    local bestEnt, bestRemain
    local anyFinished = false

    for _, ent in ipairs(ents.FindByClass("sw_miniconsole_timer")) do
        if IsValid(ent) then
            local active   = ent:GetNWBool("SW_TimerActive",   false)
            local finished = ent:GetNWBool("SW_TimerFinished", false)
            local remain   = ent:GetNWInt("SW_TimerRemain",    0)

            if active then
                if not bestEnt or remain < bestRemain then
                    bestEnt, bestRemain = ent, remain
                end
            end

            if finished then
                anyFinished = true
            end
        end
    end

    if bestEnt then
        return STATE_ACTIVE, bestRemain
    elseif anyFinished then
        return STATE_DONE, 0
    else
        return nil, 0
    end
end

-- =========================
-- HUD
-- =========================

hook.Add("HUDPaint", "SW_Objectives_HUD", function()
    if not Objectives then return end

    local evacState, evacRemain = GetEvacState()

    -- баннер для эвакуации (AREA SECURED при завершении)
    if lastEvacState ~= evacState then
        if lastEvacState == STATE_ACTIVE and evacState == STATE_DONE then
            TriggerBanner("МИССИЯ ВЫПОЛНЕНА", "Эвакуация завершена", Color(255, 180, 0))
        elseif lastEvacState == STATE_ACTIVE and evacState == STATE_FAILED then
            TriggerBanner("МИССИЯ ПРОВАЛЕНА", "Эвакуация провалена", Color(255, 70, 70))
        end
        lastEvacState = evacState
    end

    local list = {}
    for _, obj in pairs(Objectives) do
        list[#list+1] = obj
    end
    table.SortByMember(list, "order", true)

    local sw, sh = ScrW(), ScrH()
    local x = sw - 380
    local y = sh * 0.25

    -- проверяем, что все цели выполнены (есть хотя бы одна, и нет активных)
    local anyObjective = false
    local anyActive    = false
    for _, obj in ipairs(list) do
        anyObjective = true
        if obj.state == STATE_ACTIVE then
            anyActive = true
            break
        end
    end
    local allDone = anyObjective and (not anyActive)

    -- считаем, сколько места займёт список
    local totalHeight = 0
    for _, obj in ipairs(list) do
        local state = obj.state or STATE_ACTIVE
        local isActive = (state == STATE_ACTIVE)
        totalHeight = totalHeight + (isActive and 46 or 30) + 4
    end

    if evacState then
        totalHeight = totalHeight + 30 + 4
    elseif allDone then
        totalHeight = totalHeight + 30 + 4
    end

    if totalHeight <= 0 then
        DrawBanner()
        return
    end

    local pad = 10
    local w = 360
    local h = totalHeight + pad * 2

    -- общий фон под все цели
    surface.SetDrawColor(8, 16, 32, 230)
    surface.DrawRect(x, y, w, h)

    surface.SetDrawColor(80, 210, 255, 255)
    surface.DrawRect(x, y, w, 2)

    local yy = y + pad

    -- сами цели
    for _, obj in ipairs(list) do
        local title = obj.title or "Без названия"
        local desc  = obj.desc or ""
        local state = obj.state or STATE_ACTIVE
        local icon  = obj.icon

        yy = DrawObjectiveRowInline(x, yy, title, desc, state, icon)
    end

    -- эвакуация как отдельная строка внизу списка
    if evacState then
        local title = "Эвакуация"
        local desc  = ""

        if evacState == STATE_ACTIVE and evacRemain and evacRemain > 0 then
            local m = math.floor(evacRemain / 60)
            local s = evacRemain % 60
            local t = string.format("%02d:%02d", m, s)
            desc = "Удержите зону эвакуации [" .. t .. "]"
        elseif evacState == STATE_DONE then
            title = "Эвакуация завершена."
            desc  = "Зона безопасна."
        elseif evacState == STATE_FAILED then
            title = "Эвакуация провалена."
            desc  = "Транспорта не будет."
        end

        yy = DrawObjectiveRowInline(x, yy, title, desc, evacState, "sw_objective_console/evac_256")
    elseif allDone then
        -- все цели закрыты, но эвакуация ещё не активирована
        yy = DrawObjectiveRowInline(
            x, yy,
            "Доступна эвакуация.",
            "Активируйте консоль эвакуации.",
            STATE_ACTIVE,
            "sw_objective_console/evac_256"
        )
    end

    -- поверх всего рисуем баннер
    DrawBanner()
end)

-- =========================
-- Derma-редактор
-- =========================

local editorFrame

local function OpenObjectiveEditor(ent)
    if IsValid(editorFrame) then editorFrame:Close() end

    editorFrame = vgui.Create("DFrame")
    editorFrame:SetSize(560, 460)
    editorFrame:Center()
    editorFrame:SetTitle("")
    editorFrame:MakePopup()

    editorFrame.Paint = function(self,w,h)
        draw.RoundedBox(8,0,0,w,h,Color(15,20,40,240))
        surface.SetDrawColor(120,190,255,255)
        surface.DrawOutlinedRect(0,0,w,h,2)
        draw.SimpleText("OBJECTIVE CONSOLE","SW_Obj_Title",20,10,Color(200,220,255),TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
    end

    local titleEntry = vgui.Create("DTextEntry", editorFrame)
    titleEntry:SetPos(20, 50)
    titleEntry:SetSize(340, 24)
    titleEntry:SetPlaceholderText("Краткое название цели")

    local iconCombo = vgui.Create("DComboBox", editorFrame)
    iconCombo:SetPos(370, 50)
    iconCombo:SetSize(170, 24)
    iconCombo:SetValue("Иконка из папки")

    local files,_ = file.Find("materials/sw_objective_console/*.png", "GAME")
    for _,f in ipairs(files or {}) do
        local base = "sw_objective_console/" .. string.StripExtension(f)
        iconCombo:AddChoice(f, base)
    end

    local descEntry = vgui.Create("DTextEntry", editorFrame)
    descEntry:SetPos(20, 80)
    descEntry:SetSize(520, 80)
    descEntry:SetMultiline(true)
    descEntry:SetPlaceholderText("Описание, что нужно сделать")

    local addButton = vgui.Create("DButton", editorFrame)
    addButton:SetPos(20, 170)
    addButton:SetSize(200, 30)
    addButton:SetText("Добавить цель")

    local list = vgui.Create("DListView", editorFrame)
    list:SetPos(20, 210)
    list:SetSize(520, 190)
    list:AddColumn("ID"):SetFixedWidth(40)
    list:AddColumn("Название")
    list:AddColumn("Статус"):SetFixedWidth(110)

    local function RefreshList()
        if not IsValid(list) then return end
        list:Clear()

        local temp = {}
        for _, obj in pairs(Objectives) do
            temp[#temp+1] = obj
        end
        table.SortByMember(temp, "order", true)

        for _, obj in ipairs(temp) do
            local st = obj.state == STATE_ACTIVE and "Активна"
                   or obj.state == STATE_DONE   and "Выполнено"
                   or "Провалено"
            list:AddLine(obj.id, obj.title, st)
        end
    end

    RefreshList()

    addButton.DoClick = function()
        local t = string.Trim(titleEntry:GetValue() or "")
        local d = string.Trim(descEntry:GetValue() or "")
        local _, iconPath = iconCombo:GetSelected()
        iconPath = iconPath or ""

        if t == "" then return end

        net.Start("SW_Obj_Add")
            net.WriteString(t)
            net.WriteString(d)
            net.WriteString(iconPath)
        net.SendToServer()

        titleEntry:SetText("")
        descEntry:SetText("")
    end

    local completeBtn = vgui.Create("DButton", editorFrame)
    completeBtn:SetPos(20, 410)
    completeBtn:SetSize(110, 30)
    completeBtn:SetText("Выполнено")

    local failBtn = vgui.Create("DButton", editorFrame)
    failBtn:SetPos(140, 410)
    failBtn:SetSize(110, 30)
    failBtn:SetText("Провалено")

    local activeBtn = vgui.Create("DButton", editorFrame)
    activeBtn:SetPos(260, 410)
    activeBtn:SetSize(110, 30)
    activeBtn:SetText("Активировать")

    local removeBtn = vgui.Create("DButton", editorFrame)
    removeBtn:SetPos(380, 410)
    removeBtn:SetSize(110, 30)
    removeBtn:SetText("Удалить")

    local function GetSelectedID()
        local line = list:GetSelectedLine()
        if not line then return nil end
        local lineObj = list:GetLine(line)
        if not lineObj then return nil end
        return tonumber(lineObj:GetValue(1))
    end

    local function SendState(state)
        local id = GetSelectedID()
        if not id then return end
        net.Start("SW_Obj_UpdateState")
            net.WriteUInt(id, 16)
            net.WriteUInt(state, 3)
        net.SendToServer()
    end

    completeBtn.DoClick = function() SendState(STATE_DONE) end
    failBtn.DoClick     = function() SendState(STATE_FAILED) end
    activeBtn.DoClick   = function() SendState(STATE_ACTIVE) end
    removeBtn.DoClick   = function() SendState(3) end

    hook.Add("SW_Obj_RefreshList", editorFrame, RefreshList)

    editorFrame.OnClose = function()
        hook.Remove("SW_Obj_RefreshList", editorFrame)
    end
end

net.Receive("SW_Obj_OpenEditor", function()
    local ent = net.ReadEntity()
    if not IsValid(ent) or ent:GetClass() ~= "sw_objective_console" then return end
    OpenObjectiveEditor(ent)
end)

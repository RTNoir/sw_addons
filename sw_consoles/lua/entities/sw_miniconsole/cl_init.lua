include("shared.lua")

surface.CreateFont("SW_Hell_Title", {font="Arial", size=32, weight=900})
surface.CreateFont("SW_Hell_Arrow", {font="Arial", size=64, weight=900})

-- =====================================
-- 3D2D ЭКРАН СТРЕЛОК НА КОНСОЛИ
-- =====================================

local holoActive = {}
local holoFade   = {}
local holoFlash  = {}
local holoError  = {}

-- фазовая анимация между режимами (стрелки / загрузка / успех)
local holoPhase = {}

local function UpdatePhase(ent, phase)
    if not phase then
        holoPhase[ent] = nil
        return 1
    end

    local data = holoPhase[ent]
    if not data or data.name ~= phase then
        data = {name = phase, alpha = 0}
        holoPhase[ent] = data
    end

    data.alpha = math.Clamp(data.alpha + FrameTime() * 4, 0, 1)
    return data.alpha
end

local function HoloAppear(ent)
    holoFade[ent] = 0
    timer.Create("HoloFadeIn_" .. ent:EntIndex(), 0.01, 40, function()
        if not IsValid(ent) then return end
        holoFade[ent] = math.min((holoFade[ent] or 0) + 0.025, 1)
    end)
end

local function HoloDisappear(ent)
    timer.Create("HoloFadeOut_" .. ent:EntIndex(), 0.01, 40, function()
        if not IsValid(ent) then return end
        holoFade[ent] = math.max((holoFade[ent] or 1) - 0.025, 0)
        if holoFade[ent] <= 0 then
            holoFade[ent] = nil
            holoPhase[ent] = nil
        end
    end)
end

local function HoloSuccessFlash(ent)
    holoFlash[ent] = 1
    timer.Simple(0.25, function()
        if IsValid(ent) then holoFlash[ent] = nil end
    end)
end

local function HoloErrorWave(ent)
    holoError[ent] = 1
    timer.Create("HoloErr_" .. ent:EntIndex(), 0.01, 30, function()
        if not IsValid(ent) then return end
        holoError[ent] = holoError[ent] - 0.033
        if holoError[ent] <= 0 then holoError[ent] = nil end
    end)
end

net.Receive("SW_Mini_HoloState", function()
    local ent   = net.ReadEntity()
    local state = net.ReadBool()
    if not IsValid(ent) then return end
    if ent:GetClass() ~= "sw_miniconsole" then return end

    holoActive[ent] = state
    if state then HoloAppear(ent) else HoloDisappear(ent) end
end)

local loading    = false
local loadStart  = 0
local loadDur    = 1.5

local function DecodeSeq(str)
    if not str or str == "" then return nil end
    local t = {}
    for i = 1, #str do
        t[i] = str:sub(i, i)
    end
    return t
end

local function DrawHoloHUD(ent)
    if not holoActive[ent] then return end

    local fade = holoFade[ent] or 0
    if fade <= 0 then return end

    -- данные для 3D2D – только из NW, чтобы все видели одно и то же
    local seqStr   = ent:GetNWString("SW_HackSeq", "")
    local seq      = DecodeSeq(seqStr)
    local progress = ent:GetNWInt("SW_HackProg", 0)
    local hacked   = ent:GetNWBool("SW_Hacked", false)

    -- данные для 3D2D загрузки (видно всем)
    local loadStart3D = ent:GetNWFloat("SW_HackLoadStart3D", 0)
    local loadDur3D   = ent:GetNWFloat("SW_HackLoadDur3D", 0)
    local loading3D   = ent:GetNWBool("SW_HackLoading3D", false)

    local loadFrac3D = 0
    if loading3D and loadDur3D > 0 then
        loadFrac3D = math.Clamp((CurTime() - loadStart3D) / loadDur3D, 0, 1)
        if loadFrac3D >= 1 then
            loading3D = false
        end
    end

    local isLocalHacker = (currEnt == ent)

    -- определяем «фазу» для анимации
    local phase
    if hacked then
        phase = "success"
    elseif (isLocalHacker and loading) or (not isLocalHacker and loading3D) then
        phase = "loading"
    elseif seq then
        phase = "arrows"
    else
        phase = nil
    end

    local phaseAlpha = UpdatePhase(ent, phase)
    local uiFade     = fade * phaseAlpha

    local pos = ent:GetPos()
        + ent:GetUp() * 44
        + ent:GetForward() * 6

    local ang = ent:GetAngles()
    ang:RotateAroundAxis(ang:Right(), 150)
    ang:RotateAroundAxis(ang:Up(),   90)
    ang:RotateAroundAxis(ang:Forward(), 180)

    local screenW, screenH = 560, 130
    local halfW, halfH     = screenW / 2, screenH / 2

    local baseScale = 0.06
    local scale     = baseScale * (0.9 + 0.1 * phaseAlpha)

    cam.Start3D2D(pos, ang, scale)
        -- фон
        surface.SetDrawColor(8, 10, 20, math.floor(230 * uiFade))
        surface.DrawRect(-halfW, -halfH, screenW, screenH)

        -- верх/низ линии
        surface.SetDrawColor(220, 220, 230, math.floor(80 * uiFade))
        surface.DrawRect(-halfW + 8, -halfH + 6, screenW - 16, 2)
        surface.DrawRect(-halfW + 8,  halfH - 8, screenW - 16, 2)

        -- внутренняя зона под стрелки
        surface.SetDrawColor(16, 20, 40, math.floor(230 * uiFade))
        surface.DrawRect(-halfW + 22, -halfH + 26, screenW - 44, screenH - 52)

        if holoFlash[ent] then
            surface.SetDrawColor(120,180,255, math.floor(200 * holoFlash[ent] * uiFade))
            surface.DrawRect(-halfW + 22, -halfH + 26, screenW - 44, screenH - 52)
        end

        if holoError[ent] then
            local e = holoError[ent]
            surface.SetDrawColor(255,60,60, math.floor(120 * e * uiFade))
            surface.DrawRect(-halfW + 22, -halfH + 26, screenW - 44, 18)
        end

        if hacked then
            draw.SimpleText(
                "УСПЕШНО",
                "SW_Hell_Title",
                0, 0,
                Color(220,240,255,255 * uiFade),
                TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER
            )
        elseif (isLocalHacker and loading) or (not isLocalHacker and loading3D) then
            local frac
            if isLocalHacker and loading then
                frac = math.Clamp((CurTime() - loadStart) / loadDur, 0, 1)
            else
                frac = loadFrac3D
            end

            local bw, bh = screenW - 80, 10
            local bx, by = -bw / 2, 0 -- по центру по вертикали

            surface.SetDrawColor(10,20,45, math.floor(230 * uiFade))
            surface.DrawRect(bx, by, bw,   bh)
            surface.SetDrawColor(140,210,255, math.floor(240 * uiFade))
            surface.DrawRect(bx, by, bw*frac, bh)
        elseif seq then
            local count = #seq
            if count > 0 then
                local left  = -halfW + 60
                local right =  halfW - 60
                local step  = (count == 1) and 0 or (right - left) / (count - 1)

                for i,dir in ipairs(seq) do
                    local x = (count == 1) and 0 or (left + (i - 1) * step)
                    local col =
                        (i <= progress)
                        and Color(255,215,0,255 * uiFade)
                        or Color(255,255,255,255 * uiFade)

                    draw.SimpleText(
                        ent.ArrowSymbols[dir] or "?",
                        "SW_Hell_Arrow",
                        x, 0,
                        col,
                        TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER
                    )
                end
            end
        end
    cam.End3D2D()
end

hook.Add("PostDrawTranslucentRenderables","SW_HoloHUD", function()
    for ent,_ in pairs(holoActive) do
        if IsValid(ent) then DrawHoloHUD(ent) end
    end
end)

-- ====================
-- МИНИ-ИГРА В DERMA
-- ====================

local KeyMap = {
    L = {KEY_LEFT,  KEY_A, KEY_HOME},
    R = {KEY_RIGHT, KEY_D, KEY_END},
    U = {KEY_UP,    KEY_W, KEY_PGUP},
    D = {KEY_DOWN,  KEY_S, KEY_PGDN}
}

local KeyDir = {}
for dir,keys in pairs(KeyMap) do
    for _,k in ipairs(keys) do
        KeyDir[k] = dir
    end
end

local function KeySafe(k)
    return isnumber(k) and k > 0 and input.IsKeyDown(k) or false
end

local hackFrame = nil
local arrowLbl  = {}
local currEnt   = nil
local sequence  = {}
local progress  = 0
local pressed   = {}

local totalStages     = 2
local completedStages = 0
local currentStage    = 1

local nextInputAllowed = 0

local function ClearArrowLabels()
    for _,lbl in ipairs(arrowLbl) do
        if IsValid(lbl) then lbl:Remove() end
    end
    arrowLbl = {}
end

local function BuildArrowLabels()
    if not IsValid(hackFrame) or not IsValid(currEnt) or not sequence then return end

    ClearArrowLabels()

    local w,h  = hackFrame:GetSize()
    local left = 70
    local right= w - 70
    local count= #sequence
    local step = (count <= 1) and 0 or (right - left) / (count - 1)

    for i,dir in ipairs(sequence) do
        local lbl = vgui.Create("DLabel", hackFrame)
        lbl:SetFont("SW_Hell_Arrow")
        lbl:SetText(currEnt.ArrowSymbols[dir])
        lbl:SetColor(Color(255,255,255))
        lbl:SizeToContents()

        local x = (count == 1) and (w/2) or (left + (i - 1) * step)
        lbl:SetPos(x - lbl:GetWide()/2, 95)

        arrowLbl[i] = lbl
    end
end

net.Receive("SW_Hell_StartHack", function()
    local ent = net.ReadEntity()
    sequence  = net.ReadTable()

    if not IsValid(ent) then return end
    if ent:GetNWBool("SW_Hacked", false) then return end

    currEnt             = ent
    progress            = 0
    pressed             = {}
    totalStages         = 2
    completedStages     = 0
    currentStage        = 1
    loading             = false
    loadStart           = 0
    nextInputAllowed    = 0

    if IsValid(hackFrame) then hackFrame:Close() end

    hackFrame = vgui.Create("DFrame")
    hackFrame:SetSize(800,250)
    hackFrame:Center()
    hackFrame:SetTitle("")
    hackFrame:MakePopup()

    hackFrame.Paint = function(self,w,h)
        draw.RoundedBox(8,0,0,w,h,Color(8,10,20,255))
        surface.SetDrawColor(90,140,220,255)
        surface.DrawOutlinedRect(0,0,w,h,2)

        surface.SetDrawColor(220,220,230,60)
        surface.DrawRect(12,30,w-24,2)
        surface.DrawRect(12,h-34,w-24,2)

        surface.SetDrawColor(16,22,45,255)
        surface.DrawRect(20,50,w-40,h-100)

        if loading then
            local frac = math.Clamp((CurTime() - loadStart) / loadDur, 0, 1)
            local bw, bh = w - 80, 10
            local bx, by = (w - bw)/2, (h - bh)/2

            surface.SetDrawColor(10,20,45, 230)
            surface.DrawRect(bx, by, bw, bh)
            surface.SetDrawColor(140,210,255, 240)
            surface.DrawRect(bx, by, bw*frac, bh)
        end
    end

    hackFrame.OnClose = function()
        if IsValid(currEnt) then
            net.Start("SW_Hell_HackCancel")
                net.WriteEntity(currEnt)
            net.SendToServer()
        end
        currEnt  = nil
        sequence = {}
        progress = 0
        ClearArrowLabels()
    end

    BuildArrowLabels()
end)


-- Ввод стрелок через нажатия клавиш, чтобы не зависеть от постоянного Think-поллинга

hook.Add("Think", "SW_Hell_HackKeys", function()
    if not IsValid(hackFrame) then return end
    if not IsValid(currEnt)  then return end

    if loading then
        local frac = (CurTime() - loadStart) / loadDur
        if frac >= 1 and sequence and #sequence > 0 and (#arrowLbl == 0) then
            loading          = false
            BuildArrowLabels()
            nextInputAllowed = CurTime()
        end
        return
    end

    if CurTime() < nextInputAllowed then return end
    if not sequence or #sequence == 0 then return end

    for key, dir in pairs(KeyDir) do
        if KeySafe(key) and not pressed[key] then
            pressed[key] = true

            net.Start("SW_Hell_HackInput")
                net.WriteEntity(currEnt)
                net.WriteString(dir)
            net.SendToServer()
        elseif not KeySafe(key) then
            pressed[key] = nil
        end
    end
end)
net.Receive("SW_Hell_HackResult", function()
    local status = net.ReadInt(8)
    local value  = net.ReadInt(8)

    if not IsValid(currEnt) then return end

    if status == 0 then
        -- прогресс
        progress = value
        surface.PlaySound("buttons/button15.wav")

        for i,lbl in ipairs(arrowLbl) do
            if IsValid(lbl) then
                lbl:SetColor(i <= progress and Color(255,215,0) or Color(255,255,255))
            end
        end

    elseif status == 1 then
        -- финальный успех
        progress        = value
        completedStages = totalStages

        surface.PlaySound("buttons/button14.wav")
        HoloSuccessFlash(currEnt)

        for _,lbl in ipairs(arrowLbl) do
            if IsValid(lbl) then
                lbl:SetColor(Color(255,215,0))
            end
        end

        timer.Simple(0.3, function()
            if IsValid(hackFrame) then hackFrame:Close() end
        end)

    elseif status == 2 then
        -- ошибка: подсвечиваем неверную стрелку
        surface.PlaySound("buttons/button10.wav")
        HoloErrorWave(currEnt)

        local errIndex = value

        progress = 0
        pressed  = {}

        for i,lbl in ipairs(arrowLbl) do
            if IsValid(lbl) then
                lbl:SetColor(Color(255,255,255))
            end
        end

        if errIndex and arrowLbl[errIndex] and IsValid(arrowLbl[errIndex]) then
            arrowLbl[errIndex]:SetColor(Color(255,60,60))
        end

        nextInputAllowed = CurTime() + 1.5

    elseif status == 3 then
        -- новый этап: показ "загрузки"
        local newStage = value
        local newSeq   = net.ReadTable() or {}

        currentStage       = newStage
        completedStages    = newStage - 1

        sequence           = newSeq
        progress           = 0
        pressed            = {}

        ClearArrowLabels()

        loading            = true
        loadStart          = CurTime()
        nextInputAllowed   = CurTime() + loadDur

        surface.PlaySound("buttons/button17.wav")
    end
end)

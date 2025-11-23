include("shared.lua")

surface.CreateFont("SW_Tower_Title", {font="Arial", size=24, weight=900})
surface.CreateFont("SW_Tower_Arrow", {font="Arial", size=64, weight=900})
surface.CreateFont("SW_TowerSmall",   {font="Arial", size=18, weight=600})

-- =====================================
-- 3D2D ЭКРАН СТРЕЛОК НА КОНСОЛИ
-- =====================================

local holoActive = {}
local holoFade   = {}
local holoFlash  = {}
local holoError  = {}

local holoPhase  = {}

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

net.Receive("SW_Tower_HoloState", function()
    local ent   = net.ReadEntity()
    local state = net.ReadBool()
    if not IsValid(ent) then return end
    if ent:GetClass() ~= "sw_network_tower_console" then return end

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

    local seqStr   = ent:GetNWString("SW_HackSeq", "")
    local seq      = DecodeSeq(seqStr)
    local progress = ent:GetNWInt("SW_HackProg", 0)
    local hacked   = ent:GetNWBool("SW_Hacked", false)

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

    local phase
    if hacked then
        phase = "tower_status"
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
        surface.SetDrawColor(8, 10, 20, math.floor(230 * uiFade))
        surface.DrawRect(-halfW, -halfH, screenW, screenH)

        surface.SetDrawColor(220, 220, 230, math.floor(80 * uiFade))
        surface.DrawRect(-halfW + 8, -halfH + 6, screenW - 16, 2)
        surface.DrawRect(-halfW + 8,  halfH - 8, screenW - 16, 2)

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

        -- статус вышки / прогресс / загрузка / стрелки
        if hacked then
            local tower = ent.GetLinkedTower and ent:GetLinkedTower() or nil

            local txt   = "ЛИДАРНАЯ ВЫШКА УНИЧТОЖЕНА"
            local col   = Color(220, 240, 255)
            local prog  = 0

            if IsValid(tower) and tower.GetTowerState and tower.GetCaptureProgress then
                local s = tower:GetTowerState()
                prog    = math.Clamp(tower:GetCaptureProgress() or 0, 0, 1)

                if s == 0 then
                    txt = "ВЫШКА: ОФФЛАЙН"
                    col = Color(255, 60, 60)
                elseif s == 1 then
                    txt = "ВЫПОЛНЯЕТСЯ СКАНИРОВАНИЕ"
                    col = Color(255, 180, 50)
                elseif s == 2 then
                    txt = "СКАНИРОВАНИЕ ЗАВЕРШЕНО"
                    col = Color(80, 230, 120)
                end
            end

            draw.SimpleText(txt, "SW_Tower_Title",
                0, -12, Color(col.r,col.g,col.b, 255 * uiFade),
                TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)

            local barW, barH = screenW - 80, 12
            local barX, barY = -barW / 2, 14

            surface.SetDrawColor(10, 20, 45, math.floor(230 * uiFade))
            surface.DrawRect(barX, barY, barW, barH)

            surface.SetDrawColor(col.r, col.g, col.b, math.floor(255 * uiFade))
            surface.DrawRect(barX, barY, barW * prog, barH)

            local pct = math.Round(prog * 100)
            draw.SimpleText(pct .. "%", "SW_TowerSmall",
                0, barY + barH * 0.5,
                Color(230, 230, 230, 255 * uiFade),
                TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)

        elseif (isLocalHacker and loading) or (not isLocalHacker and loading3D) then
            local frac
            if isLocalHacker and loading then
                frac = math.Clamp((CurTime() - loadStart) / loadDur, 0, 1)
            else
                frac = loadFrac3D
            end

            local bw, bh = screenW - 80, 10
            local bx, by = -bw / 2, 0

            surface.SetDrawColor(10,20,45, math.floor(230 * uiFade))
            surface.DrawRect(bx, by, bw, bh)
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
                        "SW_Tower_Arrow",
                        x, 0,
                        col,
                        TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER
                    )
                end
            end
        end
    cam.End3D2D()
end

hook.Add("PostDrawTranslucentRenderables","SW_Tower_HoloHUD", function()
    for ent,_ in pairs(holoActive) do
        if IsValid(ent) then DrawHoloHUD(ent) end
    end
end)


-- ====================
-- МИНИ-ИГРА В DERMA (ЛИДАРНАЯ ВЫШКА)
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

-- анимация тумблера на шаге 1
local stage1SwitchAnimStart = 0
local stage1SwitchAnimDur   = 0.25 -- длительность перелистывания

-- анимация тумблера на шаге 2
local stage2SwitchAnimStart = 0
local stage2SwitchAnimDur   = 0.25

local hackFrame = nil
local currEnt   = nil

local function OnHackFrameClose()
    if IsValid(currEnt) and hackMode ~= MODE_FINISHED then
        net.Start("SW_Tower_HackCancel")
            net.WriteEntity(currEnt)
        net.SendToServer()
    end

    currEnt        = nil
    hackMode       = MODE_IDLE
    stage1Seq      = {}
    stage2Seq      = {}
    stage2Ready    = false
    pressed        = {}
    if hook.GetTable().Think and hook.GetTable().Think["SW_Tower_LidarKeys"] then
        hook.Remove("Think", "SW_Tower_LidarKeys")
    end
end

local MODE_IDLE        = 0
local MODE_STAGE1_WAIT = 1 -- ждём нажатия вверх
local MODE_STAGE1_BAR  = 2 -- идёт подъём (прогресс бар)
local MODE_STAGE2_ALIGN= 3 -- выравнивание башни
local MODE_FINISHED    = 4 -- ждём финальный ответ сервера / сканирование

local hackMode         = MODE_IDLE

local stage1Seq        = {}
local stage2Seq        = {}
local stage2Ready      = false

local pressed          = {}

local raiseStart       = 0
local raiseDur         = 2.0

local alignPos         = 0        -- -1 .. 1
local alignTarget      = 0        -- центр зелёной зоны
local alignWidth       = 0.18     -- полуширина области
local alignStep        = 0.06     -- шаг сдвига при нажатии

local totalStages      = 2
local completedStages  = 0
local currentStage     = 1

local nextInputAllowed = 0

local function MixColor(c1, c2, t)
    return Color(
        Lerp(t, c1.r, c2.r),
        Lerp(t, c1.g, c2.g),
        Lerp(t, c1.b, c2.b),
        Lerp(t, c1.a or 255, c2.a or 255)
    )
end

local function StartStage1Bar()
    hackMode   = MODE_STAGE1_BAR
    raiseStart = CurTime()

    if stage1SwitchAnimStart == 0 then
        stage1SwitchAnimStart = CurTime()
    end

    -- как и раньше: отправляем первую последовательность на сервер
    if currEnt and IsValid(currEnt) and stage1Seq and #stage1Seq > 0 then
        for _,dir in ipairs(stage1Seq) do
            net.Start("SW_Tower_HackInput")
                net.WriteEntity(currEnt)
                net.WriteString(dir)
            net.SendToServer()
        end
    end
end


local function CanActivateAlign()
    return math.abs(alignPos - alignTarget) <= alignWidth
end

local function SendStage2Sequence()
    if not (currEnt and IsValid(currEnt)) then return end
    if not stage2Seq or #stage2Seq == 0 then return end
    for _,dir in ipairs(stage2Seq) do
        net.Start("SW_Tower_HackInput")
            net.WriteEntity(currEnt)
            net.WriteString(dir)
        net.SendToServer()
    end
end

local function OpenHackWindow(ent)
    if IsValid(hackFrame) then
        hackFrame:Close()
    end

    stage1SwitchAnimStart = 0
    stage2SwitchAnimStart = 0

    hackFrame = vgui.Create("DFrame")
    hackFrame:SetSize(800, 250)
    hackFrame:Center()
    hackFrame:SetTitle("")
    hackFrame:MakePopup()
    hackFrame:SetDraggable(false)
    hackFrame:ShowCloseButton(true)

    

hackFrame.Paint = function(self,w,h)
    -- фон и рамка, как у оригинальных консолей
    draw.RoundedBox(8,0,0,w,h,Color(8,10,20,255))
    surface.SetDrawColor(90,140,220,255)
    surface.DrawOutlinedRect(0,0,w,h,2)

    -- декоративные линии сверху и снизу
    surface.SetDrawColor(220,220,230,60)
    surface.DrawRect(12,30,w-24,2)
    surface.DrawRect(12,h-34,w-24,2)

    -- внутренняя "полоса" под контент
    surface.SetDrawColor(16,22,45,255)
    surface.DrawRect(20,50,w-40,h-100)

    local innerX, innerY, innerW, innerH = 20, 50, w - 40, h - 100

    local mode = hackMode

    ------------------------------------------------
    -- ШАГ 1: ТУМБЛЕР ПОДЪЁМА МАЧТЫ
    ------------------------------------------------
    if mode == MODE_STAGE1_WAIT or mode == MODE_STAGE1_BAR then
        -- заголовок и подзаголовок в одну строку над верхней белой полосой
        local title    = "ЛИДАРНАЯ ВЫШКА"
        local subtitle = "Шаг 1 / 2"

        local headerY = 17.5
        local headerX = 20

        surface.SetFont("SW_Tower_Title")
        local titleW, _ = surface.GetTextSize(title)

        draw.SimpleText(
            title,
            "SW_Tower_Title",
            headerX, headerY,
            Color(220, 240, 255),
            TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER
        )

        draw.SimpleText(
            subtitle,
            "SW_TowerSmall",
            headerX + titleW + 400, headerY + 1,
            Color(200, 220, 255),
            TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER
        )

        -- тумблер по центру внутренней области
        local bw, bh = 70, 70
        local bx = innerX + innerW * 0.5 - bw * 0.5
        local by = innerY + innerH * 0.5 - bh * 0.5

        local t = 0
        if mode == MODE_STAGE1_BAR and stage1SwitchAnimStart > 0 then
            t = math.Clamp((CurTime() - stage1SwitchAnimStart) / stage1SwitchAnimDur, 0, 1)
        end

        local topOff    = Color(200, 40, 40)
        local bottomOff = Color(240, 240, 240)

        local topOn     = Color(240, 240, 240)
        local bottomOn  = Color(70, 200, 90)

        local topCol    = MixColor(topOff,    topOn,    t)
        local bottomCol = MixColor(bottomOff, bottomOn, t)

        -- рисуем тумблер только пока анимация переключения не закончилась
        if t < 1 then
            surface.SetDrawColor(topCol)
            surface.DrawRect(bx, by, bw, bh / 2)

            surface.SetDrawColor(bottomCol)
            surface.DrawRect(bx, by + bh / 2, bw, bh / 2)

            surface.SetDrawColor(80, 190, 255, 255)
            surface.DrawOutlinedRect(bx, by, bw, bh, 2)
        end

        local hint = "Нажмите  W  или ↑, чтобы активировать переключатель."
        if mode == MODE_STAGE1_BAR then
            hint = "Мачта поднимается..."
        end

        draw.SimpleText(
            hint,
            "SW_TowerSmall",
            innerX + innerW - 8, h - 10,
            Color(180, 210, 240),
            TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM
        )

        -- прогресс бар отображаем только после окончания анимации переключения
        if mode == MODE_STAGE1_BAR and t >= 1 then
            local frac = 0
            if raiseStart > 0 and raiseDur > 0 then
                frac = math.Clamp((CurTime() - raiseStart) / raiseDur, 0, 1)
            end

            local pw, ph = innerW - 80, 10
            local px = innerX + (innerW - pw) / 2
            local py = innerY + 72

            surface.SetDrawColor(10, 20, 45, 230)
            surface.DrawRect(px, py, pw, ph)
            surface.SetDrawColor(140, 210, 255, 240)
            surface.DrawRect(px, py, pw * frac, ph)
        end

    ------------------------------------------------
    -- ШАГ 2: КРУГ ВЫРАВНИВАНИЯ СЛЕВА + ТУМБЛЕР СПРАВА
    ------------------------------------------------
    elseif mode == MODE_STAGE2_ALIGN or mode == MODE_FINISHED then
        -- заголовок и подзаголовок в одну строку
        local title    = "ЛИДАРНАЯ ВЫШКА"
        local subtitle = "Шаг 2 / 2"

        local headerY = 17.5
        local headerX = 20

        surface.SetFont("SW_Tower_Title")
        local titleW, _ = surface.GetTextSize(title)

        draw.SimpleText(
            title,
            "SW_Tower_Title",
            headerX, headerY,
            Color(220, 240, 255),
            TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER
        )

        draw.SimpleText(
            subtitle,
            "SW_TowerSmall",
            headerX + titleW + 400, headerY + 1,
            Color(200, 220, 255),
            TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER
        )

        -- центр и радиусы круга (левая часть внутренней области)
        local cx = innerX + innerW * 0.25
        local cy = innerY + innerH * 0.55
        local rOuter   = 40
        local rInner   = 28

        surface.SetDrawColor(10, 20, 45, 230)
        draw.NoTexture()
        surface.DrawCircle(cx, cy, rOuter, 40, 190, 255)

        local function DrawRadialLine(angleDeg, length, col, thick)
            thick = thick or 1
            local rad = math.rad(angleDeg - 90)
            local x2  = cx + math.cos(rad) * length
            local y2  = cy + math.sin(rad) * length

            surface.SetDrawColor(col)
            for i = -math.floor(thick/2), math.floor(thick/2) do
                surface.DrawLine(cx + i, cy, x2 + i, y2)
            end
        end

        -- [-1;1] -> [-180;180]
        local function ValToAngle(v)
            v = math.Clamp(v or 0, -1, 1)
            return -180 + (v + 1) * 180
        end

        local zoneAng     = ValToAngle(alignTarget)
        local zoneHalfAng = 16

        local zoneCol = Color(80, 200, 80, 220)
        DrawRadialLine(zoneAng - zoneHalfAng, rOuter, zoneCol, 2)
        DrawRadialLine(zoneAng + zoneHalfAng, rOuter, zoneCol, 2)

        local good      = CanActivateAlign()
        local cursorAng = ValToAngle(alignPos)
        local cursorCol = good and Color(230, 255, 230, 255)
                               or  Color(230, 230, 230, 255)

        DrawRadialLine(cursorAng, rInner, cursorCol, 3)

        local hintCol = Color(180, 210, 240)
        local hintTxt = "Настройте выравнивание стрелками A/D или ←/→."

        if good then
            hintCol = Color(200, 255, 200)
            if mode == MODE_FINISHED then
                hintTxt = "Запуск сканирования..."
            else
                hintTxt = "Выравнивание достигнуто. Нажмите W для активации."
            end
        end

        draw.SimpleText(
            hintTxt,
            "SW_TowerSmall",
            innerX + innerW - 8, h - 10,
            hintCol,
            TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM
        )

        if good then
            local bw, bh = 70, 70
            local bx = innerX + innerW * 0.75 - bw * 0.5
            local by = innerY + innerH * 0.5 - bh * 0.5

            -- t: 0 = полностью красный, 1 = полностью зелёный
            local t = 0
            if stage2SwitchAnimStart > 0 then
                t = math.Clamp((CurTime() - stage2SwitchAnimStart) / stage2SwitchAnimDur, 0, 1)
            end

            local topOff    = Color(200, 40, 40)
            local bottomOff = Color(240, 240, 240)

            local topOn     = Color(240, 240, 240)
            local bottomOn  = Color(70, 200, 90)

            local topCol    = MixColor(topOff,    topOn,    t)
            local bottomCol = MixColor(bottomOff, bottomOn, t)

            surface.SetDrawColor(topCol)
            surface.DrawRect(bx, by, bw, bh / 2)

            surface.SetDrawColor(bottomCol)
            surface.DrawRect(bx, by + bh / 2, bw, bh / 2)

            surface.SetDrawColor(80, 190, 255, 255)
            surface.DrawOutlinedRect(bx, by, bw, bh, 2)
        end
    end
end
hackFrame.OnClose = OnHackFrameClose
end

net.Receive("SW_Tower_StartHack", function()
    local ent = net.ReadEntity()
    local seq = net.ReadTable() or {}

    surface.PlaySound("sw/resalarm.wav")

    if not IsValid(ent) then return end
    if ent:GetNWBool("SW_Hacked", false) then return end

    currEnt         = ent
    stage1Seq       = table.Copy(seq)
    stage2Seq       = {}
    stage2Ready     = false

    hackMode        = MODE_STAGE1_WAIT
    alignPos        = 0
    alignTarget     = 0
    alignWidth      = 0.18

    totalStages     = 2
    completedStages = 0
    currentStage    = 1

    raiseStart      = 0

    OpenHackWindow(ent)

    hook.Add("Think", "SW_Tower_LidarKeys", function()
        if not IsValid(hackFrame) then return end
        if not IsValid(currEnt)  then return end

        local mode = hackMode
        if mode == MODE_IDLE then return end

        -- авто-переход из режима прогресса в выравнивание
        if mode == MODE_STAGE1_BAR and raiseStart > 0 and CurTime() >= raiseStart + raiseDur then
            if stage2Ready then
                hackMode   = MODE_STAGE2_ALIGN
                alignPos   = 0
                -- случайная цель вокруг центра
                alignTarget = math.Rand(-0.6, 0.6)
            end
        end

        for key,dir in pairs(KeyDir) do
            if KeySafe(key) and not pressed[key] then
                pressed[key] = true

                if dir == "U" then
                    if mode == MODE_STAGE1_WAIT then
                        StartStage1Bar()
                    elseif mode == MODE_STAGE2_ALIGN then
                        if CanActivateAlign() then
                            -- запускаем финальную последовательность
                            SendStage2Sequence()
                            hackMode = MODE_FINISHED
                            surface.PlaySound("buttons/button14.wav")
                        else
                            surface.PlaySound("buttons/button10.wav")
                        end
                    end
                elseif mode == MODE_STAGE2_ALIGN then
                    if dir == "L" then
                        alignPos = math.Clamp(alignPos - alignStep, -1, 1)
                    elseif dir == "R" then
                        alignPos = math.Clamp(alignPos + alignStep, -1, 1)
                    end
                end

            elseif not KeySafe(key) then
                pressed[key] = nil
            end
        end
    end)
end)

net.Receive("SW_Tower_HackResult", function()
    local status = net.ReadInt(8)
    local value  = net.ReadInt(8)

    if not IsValid(currEnt) then return end

    if status == 1 then
        -- финальный успех от сервера
        hackMode = MODE_FINISHED
        timer.Simple(0.5, function()
            if IsValid(hackFrame) then hackFrame:Close() end
        end)

    elseif status == 3 then
        -- сервер выдал последовательность для второго этапа
        local newStage = value
        local newSeq   = net.ReadTable() or {}

        currentStage   = newStage
        completedStages= newStage - 1

        stage2Seq      = table.Copy(newSeq)
        stage2Ready    = true
    end
end)
include("shared.lua")

-- =======================
--   КОНСТАНТЫ СОСТОЯНИЙ
-- =======================

local OC_STEP_ARROWS       = 1   -- Шаг 1: стрелки -> прогресс
local OC_STEP_CODE         = 2   -- Шаг 2: ввод кода
local OC_STEP_QTE_COMMON   = 3   -- Шаг 3: общий QTE (стрелки -> прогресс -> рубильник)
local OC_STEP_BRANCH       = 4   -- Шаг 4: таймер или сетка
local OC_STEP_FIRE_SWITCH  = 5   -- Шаг 5: финальный рубильник пуска
local OC_STEP_FINISHED     = 6   -- Конец

local OC_BRANCH_NONE         = 0
local OC_BRANCH_CAPTURE      = 1
local OC_BRANCH_SELFDESTRUCT = 2

-- =======================
--   ОБЩЕЕ СОСТОЯНИЕ
-- =======================

local hackFrame
local currConsole
local currCannon

local currStep   = OC_STEP_ARROWS
local currBranch = OC_BRANCH_NONE

-- Шаг 1 (стрелки -> прогресс)
local s1_seq            = {}
local s1_index          = 1       -- индекс следующей нужной стрелки
local s1_progressStart  = 0
local s1_progressDur    = 3
local s1_errorIndex     = nil     -- индекс стрелки, на которой ошиблись

-- Шаг 2 (коды)
local s2_digits         = 5       -- пять цифр
local s2_selected       = 1
local s2_verified       = false
local s2_progressStart  = 0
local s2_progressDur    = 5
local s2_captureCode      = {}
local s2_selfDestructCode = {}
local s2_currentCode      = {}

-- Шаг 3 (общий QTE)
local s3_seq            = {}
local s3_index          = 1
local s3_phase          = 1       -- 1 = стрелки, 2 = прогресс, 3 = рубильник
local s3_progressStart  = 0
local s3_progressDur    = 3
local s3_switchAnimStart = 0
local s3_switchAnimDur  = 0.25
local s3_errorIndex     = nil     -- индекс стрелки с ошибкой

-- Шаг 4 (таймер / сетка)
local s4_timerStart     = 0
local s4_timerDur       = 10

local s4_cols           = {"A","B","C","D","E","F"}
local s4_rows           = {1,2,3,4,5,6}
local s4_targetX, s4_targetY = 3,3
local s4_curX, s4_curY  = 1,1
local s4_locked         = false
local s4_progressStart  = 0
local s4_progressDur    = 4

-- Шаг 5 (рубильник пуска)
local s5_switchAnimStart = 0
local s5_switchAnimDur   = 0.25
local s5_switchOn        = false
local s5_targetX, s5_targetY = 0,0 -- выбранная клетка (для сервера)

-- =======================
--         ФОНТЫ
-- =======================

surface.CreateFont("SW_Tower_Title", {
    font = "Exo 2 SemiBold",
    size = 24,
    weight = 600,
    antialias = true
})

surface.CreateFont("SW_TowerSmall", {
    font = "Exo 2",
    size = 16,
    weight = 400,
    antialias = true
})

surface.CreateFont("SW_TowerSmallBold", {
    font = "Exo 2 SemiBold",
    size = 18,
    weight = 500,
    antialias = true
})

surface.CreateFont("SW_TowerArrow", {
    font = "Arial",
    size = 64,
    weight = 900,
    antialias = true
})

-- =======================
--       УТИЛИТЫ
-- =======================

local function MixColor(c1, c2, t)
    return Color(
        Lerp(t, c1.r, c2.r),
        Lerp(t, c1.g, c2.g),
        Lerp(t, c1.b, c2.b),
        Lerp(t, c1.a or 255, c2.a or 255)
    )
end

local function DrawProgressBar(x, y, w, h, frac)
    surface.SetDrawColor(10, 20, 40, 220)
    surface.DrawRect(x, y, w, h)

    surface.SetDrawColor(140, 210, 255, 255)
    surface.DrawRect(x, y, w * math.Clamp(frac, 0, 1), h)
end

local function ResetStep1()
    s1_seq = {}
    local dirs = {"U","D","L","R"}
    for i = 1, 5 do
        s1_seq[i] = dirs[math.random(#dirs)]
    end
    s1_index         = 1
    s1_progressStart = 0
    s1_errorIndex    = nil
end

local function ResetStep2()
    s2_captureCode      = {}
    s2_selfDestructCode = {}
    s2_currentCode      = {}

    for i = 1, s2_digits do
        s2_captureCode[i]      = math.random(0, 9)
        s2_selfDestructCode[i] = math.random(0, 9)
        s2_currentCode[i]      = 0
    end

    s2_selected       = 1
    s2_verified       = false
    s2_progressStart  = 0
    currBranch        = OC_BRANCH_NONE
end

local function ResetStep3Common()
    s3_seq = {}
    local dirs = {"U","D","L","R"}
    for i = 1, 4 do
        s3_seq[i] = dirs[math.random(#dirs)]
    end
    s3_index           = 1
    s3_phase           = 1
    s3_progressStart   = 0
    s3_switchAnimStart = 0
    s3_errorIndex      = nil
end

local function ResetStep4Timer()
    s4_timerStart = CurTime()
end

local function ResetStep4Grid()
    s4_targetX = math.random(1, #s4_cols)
    s4_targetY = math.random(1, #s4_rows)
    s4_curX, s4_curY = 1,1
    s4_locked        = false
    s4_progressStart = 0
end

local function ResetStep5Switch()
    s5_switchAnimStart = 0
    s5_switchOn        = false
    s5_targetX, s5_targetY = 0,0
end

local function CodesEqual(a, b)
    for i = 1, s2_digits do
        if a[i] ~= b[i] then return false end
    end
    return true
end

local function CheckCodeBranch()
    if CodesEqual(s2_currentCode, s2_captureCode) then
        return OC_BRANCH_CAPTURE
    elseif CodesEqual(s2_currentCode, s2_selfDestructCode) then
        return OC_BRANCH_SELFDESTRUCT
    end
    return OC_BRANCH_NONE
end

-- =======================
--    ОТРИСОВКА ШАГОВ
-- =======================

local function DrawArrowSequence(innerX, innerY, innerW, innerH, seq, completedCount, errorIndex)
    local count = #seq
    if count == 0 then return end

    local left  = innerX + 70
    local right = innerX + innerW - 70
    if right <= left then right = left + 1 end

    local step = (count <= 1) and 0 or (right - left) / (count - 1)
    local y    = innerY + innerH * 0.5

    for i, dir in ipairs(seq) do
        local x = (count == 1) and (innerX + innerW / 2) or (left + (i - 1) * step)

        local col
        if i <= (completedCount or 0) then
            col = Color(255, 215, 0)
        elseif errorIndex and i == errorIndex then
            col = Color(255, 60, 60)
        else
            col = Color(225, 232, 240)
        end

        local symbol = "?"
        if     dir == "U" then symbol = "↑"
        elseif dir == "D" then symbol = "↓"
        elseif dir == "L" then symbol = "←"
        elseif dir == "R" then symbol = "→" end

        draw.SimpleText(symbol, "SW_TowerArrow", x, y, col,
            TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end
end

local function DrawStep1(w, h)
    local innerX, innerY = 20, 50
    local innerW, innerH = w - 40, h - 100

    if s1_progressStart == 0 then
        local completed = s1_index - 1
        DrawArrowSequence(innerX, innerY, innerW, innerH, s1_seq, completed, s1_errorIndex)

        draw.SimpleText(
            "Следуйте последовательности стрелок (W/A/S/D или ↑/↓/←/→).",
            "SW_TowerSmall",
            innerX + innerW - 10, innerY + innerH - 10,
            Color(200, 220, 255),
            TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM
        )
    else
        local frac = math.Clamp((CurTime() - s1_progressStart) / s1_progressDur, 0, 1)
        local pw, ph = innerW - 80, 10
        local px = innerX + (innerW - pw) / 2
        local py = innerY + innerH * 0.5 - ph / 2

        DrawProgressBar(px, py, pw, ph, frac)

        draw.SimpleText(
            "УСТАНОВЛЕНИЕ СВЯЗИ...",
            "SW_TowerSmall",
            innerX + innerW - 10, innerY + innerH - 10,
            Color(200, 220, 255),
            TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM
        )

        if frac >= 1 and currStep == OC_STEP_ARROWS then
            currStep = OC_STEP_CODE
            ResetStep2()
        end
    end
end

local function DrawStep2(w, h)
    local innerX, innerY = 20, 50
    local innerW, innerH = w - 40, h - 100

    local function codeToString(t)
        local s = ""
        for i = 1, s2_digits do
            s = s .. tostring(t[i] or 0)
            if i < s2_digits then s = s .. "-" end
        end
        return s
    end

    draw.SimpleText("Код перехвата: " .. codeToString(s2_captureCode),
        "SW_TowerSmall",
        innerX + 8, innerY,
        Color(180, 220, 255),
        TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP
    )
    innerY = innerY + 18

    draw.SimpleText("Код самоуничтожения: " .. codeToString(s2_selfDestructCode),
        "SW_TowerSmall",
        innerX + 8, innerY,
        Color(255, 120, 120),
        TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP
    )

    local hint = "W/S — менять цифру, A/D — смещать рамку. Enter/Space — подтвердить код."
    if s2_verified then
        if currBranch == OC_BRANCH_CAPTURE then
            hint = "КОД ПЕРЕХВАТА ПРИНЯТ. СОЗДАНИЕ ЗАЩИТНЫХ ПРОТОКОЛОВ..."
        elseif currBranch == OC_BRANCH_SELFDESTRUCT then
            hint = "КОД САМОУНИЧТОЖЕНИЯ ПРИНЯТ. ПОДТВЕРЖДЕНИЕ ПРОЦЕДУРЫ..."
        end
    end

    if not s2_verified or s2_progressStart == 0 then
        local cx = innerX + innerW * 0.5
        local cy = innerY + innerH * 0.55
        local spacing = 60

        for i = 1, s2_digits do
            local dx = cx + (i - (s2_digits + 1) / 2) * spacing

            local digit = s2_currentCode[i] or 0
            local col   = Color(210, 220, 235)
            if i == s2_selected then
                col = Color(255, 240, 120)
            end

            draw.SimpleText(tostring(digit), "SW_Tower_Title",
                dx, cy, col, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)

            surface.SetDrawColor(120, 150, 200, 255)
            surface.DrawRect(dx - 20, cy + 26, 40, 2)
        end
    else
        local frac = math.Clamp((CurTime() - s2_progressStart) / s2_progressDur, 0, 1)
        local pw, ph = innerW - 80, 10
        local px = innerX + (innerW - pw) / 2
        local py = innerY + innerH * 0.5 - ph / 2

        DrawProgressBar(px, py, pw, ph, frac)

        if frac >= 1 and currStep == OC_STEP_CODE then
            currStep = OC_STEP_QTE_COMMON
            ResetStep3Common()
        end
    end

    draw.SimpleText(hint, "SW_TowerSmall",
        innerX + innerW - 10, innerY + innerH - 10,
        Color(200, 220, 255),
        TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM
    )
end

local function DrawGrid(x, y, cell, cols, rows, curX, curY, tgtX, tgtY)
    surface.SetDrawColor(200, 200, 200, 40)
    local w = cell * #cols
    local h = cell * #rows
    surface.DrawRect(x, y, w, h)

    surface.SetDrawColor(200, 200, 200, 255)
    for i = 0, #cols do
        surface.DrawLine(x + i * cell, y, x + i * cell, y + h)
    end
    for j = 0, #rows do
        surface.DrawLine(x, y + j * cell, x + w, y + j * cell)
    end

    for i, ch in ipairs(cols) do
        draw.SimpleText(ch, "SW_TowerSmall",
            x + (i - 0.5) * cell, y - 14,
            Color(210, 230, 255), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end
    for j, num in ipairs(rows) do
        draw.SimpleText(tostring(num), "SW_TowerSmall",
            x - 12, y + (j - 0.5) * cell,
            Color(210, 230, 255), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end

    if tgtX and tgtY then
        local gx = x + (tgtX - 1) * cell
        local gy = y + (tgtY - 1) * cell
        surface.SetDrawColor(255, 80, 80, 160)
        surface.DrawOutlinedRect(gx, gy, cell, cell, 2)
    end

    if curX and curY then
        local gx = x + (curX - 1) * cell
        local gy = y + (curY - 1) * cell
        surface.SetDrawColor(240, 240, 120, 255)
        surface.DrawOutlinedRect(gx + 2, gy + 2, cell - 4, cell - 4, 2)
    end
end

local function DrawStep3Common(w, h)
    local innerX, innerY = 20, 50
    local innerW, innerH = w - 40, h - 100

    if s3_phase == 1 then
        local completed = s3_index - 1
        DrawArrowSequence(innerX, innerY, innerW, innerH, s3_seq, completed, s3_errorIndex)

        draw.SimpleText("Повторите последовательность стрелок.",
            "SW_TowerSmall",
            innerX + innerW - 10, innerY + innerH - 10,
            Color(200, 220, 255),
            TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM)

    elseif s3_phase == 2 then
        local frac = math.Clamp((CurTime() - s3_progressStart) / s3_progressDur, 0, 1)
        local pw, ph = innerW - 80, 10
        local px = innerX + (innerW - pw) / 2
        local py = innerY + innerH * 0.5 - ph / 2

        DrawProgressBar(px, py, pw, ph, frac)

        draw.SimpleText("ПРОВЕРКА ЦЕЛОСТНОСТИ КАНАЛА...",
            "SW_TowerSmall",
            innerX + innerW - 10, innerY + innerH - 10,
            Color(200, 220, 255),
            TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM)

        if frac >= 1 and s3_phase == 2 then
            s3_phase = 3
            s3_switchAnimStart = 0
        end

    elseif s3_phase == 3 then
        local bw, bh = 80, 80
        local bx = innerX + innerW * 0.5 - bw * 0.5
        local by = innerY + innerH * 0.5 - bh * 0.5

        local t = 0
        if s3_switchAnimStart > 0 then
            t = math.Clamp((CurTime() - s3_switchAnimStart) / s3_switchAnimDur, 0, 1)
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

        local hint = "Нажмите W или ↑, чтобы подтвердить процедуру."
        if t >= 1 then
            hint = "ПРОТОКОЛ ПОДТВЕРЖДЁН."
        end

        draw.SimpleText(hint, "SW_TowerSmall",
            innerX + innerW - 10, innerY + innerH - 10,
            Color(200, 220, 255),
            TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM)

        if t >= 1 and currStep == OC_STEP_QTE_COMMON then
            currStep = OC_STEP_BRANCH
            if currBranch == OC_BRANCH_SELFDESTRUCT then
                ResetStep4Timer()
            elseif currBranch == OC_BRANCH_CAPTURE then
                ResetStep4Grid()
            end
        end
    end
end

local function DrawStep4Timer(w, h)
    local innerX, innerY = 20, 50
    local innerW, innerH = w - 40, h - 100
    innerY = innerY + 30

    local elapsed = CurTime() - s4_timerStart
    local remain  = math.max(0, s4_timerDur - elapsed)
    local frac    = math.Clamp(elapsed / s4_timerDur, 0, 1)

    local big = string.format("%.0f", remain)
    draw.SimpleText(big, "SW_Tower_Title",
        innerX + innerW * 0.5, innerY + innerH * 0.25,
        Color(255, 120, 120),
        TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)

    local pw, ph = innerW - 80, 10
    local px = innerX + (innerW - pw) / 2
    local py = innerY + innerH * 0.5 - ph / 2

    DrawProgressBar(px, py, pw, ph, frac)

    draw.SimpleText("ОТМЕНА НЕВОЗМОЖНА. ЭВАКУИРУЙТЕСЬ ИЗ ЗОНЫ ПОРАЖЕНИЯ.",
        "SW_TowerSmall",
        innerX + innerW - 10, innerY + innerH - 10,
        Color(255, 180, 180),
        TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM)

    if remain <= 0 and currStep == OC_STEP_BRANCH and currBranch == OC_BRANCH_SELFDESTRUCT then
        currStep = OC_STEP_FINISHED

        if IsValid(currConsole) then
            net.Start("SW_OC_HackFinished")
                net.WriteEntity(currConsole)
                net.WriteEntity(currCannon or NULL)
                net.WriteInt(OC_BRANCH_SELFDESTRUCT, 8)
            net.SendToServer()
        end

        if IsValid(hackFrame) then
            hackFrame:Close()
        end
    end
end

local function DrawStep4Grid(w, h)
    local innerX, innerY = 20, 50
    local innerW, innerH = w - 40, h - 100

    local hint = "W/A/S/D — переместить курсор. SPACE/Enter — подтвердить цель."
    if s4_locked then
        hint = "РАСЧЁТ ТРАЕКТОРИИ..."
    end

    if not s4_locked or s4_progressStart == 0 then
        local gridSize = 32
        local gx = innerX + 70
        local gy = innerY + 20

        DrawGrid(gx, gy, gridSize, s4_cols, s4_rows,
            s4_curX, s4_curY, s4_targetX, s4_targetY)

        local coordStr  = s4_cols[s4_curX] .. tostring(s4_rows[s4_curY])
        local targetStr = s4_cols[s4_targetX] .. tostring(s4_rows[s4_targetY])

        draw.SimpleText("РЕКОМЕНДУЕМАЯ ЦЕЛЬ: " .. targetStr,
            "SW_TowerSmall",
            gx + gridSize * #s4_cols + 40, gy + 10,
            Color(200, 220, 255),
            TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)

        draw.SimpleText("ТЕКУЩИЙ ВЫБОР: " .. coordStr,
            "SW_TowerSmall",
            gx + gridSize * #s4_cols + 40, gy + 30,
            Color(240, 240, 120),
            TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
    else
        local frac = math.Clamp((CurTime() - s4_progressStart) / s4_progressDur, 0, 1)
        local pw, ph = innerW - 80, 10
        local px = innerX + (innerW - pw) / 2
        local py = innerY + innerH * 0.5 - ph / 2

        DrawProgressBar(px, py, pw, ph, frac)

        if frac >= 1 and currStep == OC_STEP_BRANCH and currBranch == OC_BRANCH_CAPTURE then
            currStep = OC_STEP_FIRE_SWITCH
            s5_targetX, s5_targetY = s4_curX, s4_curY
            ResetStep5Switch()
        end
    end

    draw.SimpleText(hint, "SW_TowerSmall",
        innerX + innerW - 10, innerY + innerH - 10,
        Color(200, 220, 255),
        TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM)
end

local function DrawStep5FireSwitch(w, h)
    local innerX, innerY = 20, 50
    local innerW, innerH = w - 40, h - 100

    local bw, bh = 80, 80
    local bx = innerX + innerW * 0.5 - bw * 0.5
    local by = innerY + innerH * 0.5 - bh * 0.5

    local t = 0
    if s5_switchAnimStart > 0 then
        t = math.Clamp((CurTime() - s5_switchAnimStart) / s5_switchAnimDur, 0, 1)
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

    local hint = "Нажмите W или ↑, чтобы активировать пуск."
    if t >= 1 then
        hint = "ПУСК ОРБИТАЛЬНОГО ОРУДИЯ..."
    end

    draw.SimpleText(hint, "SW_TowerSmall",
        innerX + innerW - 10, innerY + innerH - 10,
        Color(200, 220, 255),
        TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM)

    if t >= 1 and not s5_switchOn then
        s5_switchOn = true
        currStep    = OC_STEP_FINISHED

        if IsValid(currConsole) then
            net.Start("SW_OC_HackFinished")
                net.WriteEntity(currConsole)
                net.WriteEntity(currCannon or NULL)
                net.WriteInt(OC_BRANCH_CAPTURE, 8)
                net.WriteUInt(s5_targetX, 4)
                net.WriteUInt(s5_targetY, 4)
            net.SendToServer()
        end

        if IsValid(hackFrame) then
            hackFrame:Close()
        end
    end
end

-- =======================
--   ОБРАБОТКА ВВОДА
-- =======================

local keyDown = {}
local nextInputAllowed = 0  -- кулдаун после ошибки

local function HandleKeyPress(code)
    if not IsValid(hackFrame) then return end

    -- направление для стрелочных шагов
    local dir
    if code == KEY_W or code == KEY_UP    then dir = "U"
    elseif code == KEY_S or code == KEY_DOWN  then dir = "D"
    elseif code == KEY_A or code == KEY_LEFT  then dir = "L"
    elseif code == KEY_D or code == KEY_RIGHT then dir = "R"
    end

    -- Шаг 1: стрелки
    if currStep == OC_STEP_ARROWS then
        if not dir then return end

        local expected = s1_seq[s1_index]
        if expected and dir == expected then
            s1_errorIndex = nil
            s1_index = s1_index + 1
            surface.PlaySound("buttons/button15.wav")

            if s1_index > #s1_seq and s1_progressStart == 0 then
                s1_progressStart = CurTime()
            end
        else
            surface.PlaySound("buttons/button10.wav")
            s1_errorIndex    = s1_index
            s1_index         = 1
            s1_progressStart = 0
            nextInputAllowed = CurTime() + 1.5
        end

        return
    end

    -- Шаг 2: коды
    if currStep == OC_STEP_CODE then
        if code == KEY_A or code == KEY_LEFT then
            s2_selected = math.max(1, s2_selected - 1)
        elseif code == KEY_D or code == KEY_RIGHT then
            s2_selected = math.min(s2_digits, s2_selected + 1)
        elseif code == KEY_W or code == KEY_UP then
            local v = s2_currentCode[s2_selected] or 0
            v = (v + 1) % 10
            s2_currentCode[s2_selected] = v
        elseif code == KEY_S or code == KEY_DOWN then
            local v = s2_currentCode[s2_selected] or 0
            v = (v - 1) % 10
            if v < 0 then v = 9 end
            s2_currentCode[s2_selected] = v
        elseif code == KEY_ENTER or code == KEY_SPACE then
            currBranch = CheckCodeBranch()
            if currBranch ~= OC_BRANCH_NONE then
                s2_verified      = true
                s2_progressStart = CurTime()
                surface.PlaySound("buttons/button14.wav")
            else
                surface.PlaySound("buttons/button10.wav")
            end
        end

        return
    end

    -- Шаг 3: общий QTE
    if currStep == OC_STEP_QTE_COMMON then
        if s3_phase == 1 then
            if not dir then return end
            local expected = s3_seq[s3_index]
            if expected and dir == expected then
                s3_errorIndex = nil
                s3_index = s3_index + 1
                surface.PlaySound("buttons/button15.wav")
                if s3_index > #s3_seq then
                    s3_phase         = 2
                    s3_progressStart = CurTime()
                end
            else
                surface.PlaySound("buttons/button10.wav")
                s3_errorIndex    = s3_index
                s3_index         = 1
                s3_phase         = 1
                s3_progressStart = 0
                nextInputAllowed = CurTime() + 1.5
            end

        elseif s3_phase == 3 then
            if code == KEY_W or code == KEY_UP then
                if s3_switchAnimStart == 0 then
                    s3_switchAnimStart = CurTime()
                    surface.PlaySound("buttons/button14.wav")
                end
            end
        end

        return
    end

    -- Шаг 4: ветка
    if currStep == OC_STEP_BRANCH then
        if currBranch == OC_BRANCH_CAPTURE then
            if not s4_locked then
                if code == KEY_A or code == KEY_LEFT then
                    s4_curX = math.max(1, s4_curX - 1)
                elseif code == KEY_D or code == KEY_RIGHT then
                    s4_curX = math.min(#s4_cols, s4_curX + 1)
                elseif code == KEY_W or code == KEY_UP then
                    s4_curY = math.max(1, s4_curY - 1)
                elseif code == KEY_S or code == KEY_DOWN then
                    s4_curY = math.min(#s4_rows, s4_curY + 1)
                elseif code == KEY_SPACE or code == KEY_ENTER then
                    s4_locked        = true
                    s4_progressStart = CurTime()
                    surface.PlaySound("buttons/button14.wav")
                end
            end
        end

        return
    end

    -- Шаг 5: финальный рубильник
    if currStep == OC_STEP_FIRE_SWITCH then
        if code == KEY_W or code == KEY_UP then
            if s5_switchAnimStart == 0 then
                s5_switchAnimStart = CurTime()
                surface.PlaySound("buttons/button14.wav")
            end
        end

        return
    end
end

hook.Add("Think", "SW_OC_ConsoleInput", function()
    if not IsValid(hackFrame) then return end

    if CurTime() < nextInputAllowed then return end

    local keys = {
        KEY_W, KEY_A, KEY_S, KEY_D,
        KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT,
        KEY_SPACE, KEY_ENTER
    }

    for _, code in ipairs(keys) do
        local isDown = input.IsKeyDown(code)
        if isDown and not keyDown[code] then
            keyDown[code] = true
            HandleKeyPress(code)
        elseif not isDown and keyDown[code] then
            keyDown[code] = false
        end
    end
end)

-- =======================
--    ОКНО ДЕРМА ХАКА
-- =======================

local function OpenHackWindow(console, cannon)
    if IsValid(hackFrame) then
        hackFrame:Close()
    end

    currConsole = console
    currCannon  = cannon
    currStep    = OC_STEP_ARROWS
    currBranch  = OC_BRANCH_NONE

    ResetStep1()
    ResetStep2()
    ResetStep3Common()
    ResetStep4Timer()
    ResetStep4Grid()
    ResetStep5Switch()

    hackFrame = vgui.Create("DFrame")
    hackFrame:SetSize(800, 250)
    hackFrame:Center()
    hackFrame:SetTitle("")
    hackFrame:MakePopup()
    hackFrame:SetDraggable(false)
    hackFrame:ShowCloseButton(true)

    function hackFrame:Paint(w, h)
        draw.RoundedBox(8, 0, 0, w, h, Color(8, 10, 20, 255))
        surface.SetDrawColor(90, 140, 220, 255)
        surface.DrawOutlinedRect(0, 0, w, h, 2)

        surface.SetDrawColor(220, 220, 230, 60)
        surface.DrawRect(12, 30, w - 24, 2)
        surface.DrawRect(12, h - 34, w - 24, 2)

        surface.SetDrawColor(16, 22, 45, 255)
        surface.DrawRect(20, 50, w - 40, h - 100)

        local titleX, titleY = 20, 20
        local title = "ОРБИТАЛЬНАЯ ПУШКА"

        draw.SimpleText(
            title,
            "SW_Tower_Title",
            titleX, titleY,
            Color(235, 245, 255),
            TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER
        )

        local tw, _ = surface.GetTextSize(title)

        local stepText = ""
        if currStep == OC_STEP_ARROWS then
            stepText = "Шаг 1 / 5: инициализация канала"
        elseif currStep == OC_STEP_CODE then
            stepText = "Шаг 2 / 5: ввод кода"
        elseif currStep == OC_STEP_QTE_COMMON then
            stepText = "Шаг 3 / 5: проверка протоколов"
        elseif currStep == OC_STEP_BRANCH then
            if currBranch == OC_BRANCH_SELFDESTRUCT then
                stepText = "Шаг 4 / 5: самоуничтожение"
            else
                stepText = "Шаг 4 / 5: выбор цели"
            end
        elseif currStep == OC_STEP_FIRE_SWITCH or currStep == OC_STEP_FINISHED then
            stepText = "Шаг 5 / 5: подтверждение пуска"
        end

        draw.SimpleText(
            stepText,
            "SW_TowerSmall",
            titleX + tw + 40, titleY + 1,
            Color(200, 220, 255),
            TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER
        )

        if currStep == OC_STEP_ARROWS then
            DrawStep1(w, h)
        elseif currStep == OC_STEP_CODE then
            DrawStep2(w, h)
        elseif currStep == OC_STEP_QTE_COMMON then
            DrawStep3Common(w, h)
        elseif currStep == OC_STEP_BRANCH then
            if currBranch == OC_BRANCH_SELFDESTRUCT then
                DrawStep4Timer(w, h)
            else
                DrawStep4Grid(w, h)
            end
        elseif currStep == OC_STEP_FIRE_SWITCH or currStep == OC_STEP_FINISHED then
            DrawStep5FireSwitch(w, h)
        end
    end

    function hackFrame:OnClose()
        currConsole = nil
        currCannon  = nil
        currStep    = OC_STEP_ARROWS
        currBranch  = OC_BRANCH_NONE
    end
end

net.Receive("SW_OC_OpenConsole", function()
    local console = net.ReadEntity()
    local cannon  = net.ReadEntity()
    if not IsValid(console) then return end

    OpenHackWindow(console, cannon)
end)
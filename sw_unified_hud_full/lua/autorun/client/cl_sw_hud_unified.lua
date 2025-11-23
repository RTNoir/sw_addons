
if not CLIENT then return end

--[[
    SW Unified HUD - Helldivers-style unified bar

    Layout (2 rows):

        TOP ROW:    [ MAG BAR ]   [ AMMO COUNT ]          [ WEAPON ICON ]
        BOTTOM ROW: [   ID   ]    [    HP BAR    ] [ ARM BAR ]

    Squad teammates above HUD (left side):

        [ID] [HP BAR]

    Notes:
      * Bars are thick, white-framed, with dark background.
      * MAG BAR is segmented with white fill.
      * Empty part of HP / ARM / MAG bars is filled with diagonal hatch.
      * Weapon selector code exists, but is disabled by default.
]]--

-- ############################
-- ### FONTS
-- ############################

surface.CreateFont("SW_HUD_Small", {
    font = "Roboto",
    size = 14,
    weight = 500,
    extended = true
})

surface.CreateFont("SW_HUD_Main", {
    font = "Roboto",
    size = 18,
    weight = 700,
    extended = true
})

surface.CreateFont("SW_HUD_AmmoMain", {
    font = "Roboto",
    size = 22,
    weight = 800,
    extended = true
})

surface.CreateFont("SW_HUD_AmmoSub", {
    font = "Roboto",
    size = 15,
    weight = 600,
    extended = true
})

surface.CreateFont("SW_HUD_SquadID", {
    font = "Roboto",
    size = 18,
    weight = 700,
    extended = true
})

-- ############################
-- ### CONFIG / COLORS
-- ############################

local cfg = {
    enable             = true,
    showWeaponSelector = false, -- отключён по умолчанию
    showSquadUI        = true
}

local col_bg_soft        = Color(3, 6, 10, 210)
local col_bg_soft_high   = Color(8, 10, 14, 235)

local col_line_back      = Color(25, 30, 40, 255)
local col_line_frame     = Color(255, 255, 255, 255)
local col_line_fill_hp   = Color(255, 255, 255, 255)     -- HP / MAG
local col_line_fill_arm  = Color(170, 230, 255, 255)     -- ARM

local col_line_fill_hp_critical  = Color(255, 80, 80, 255)
local col_line_fill_mag_critical = Color(255, 80, 80, 255)

local col_text_main      = Color(240, 245, 255)
local col_text_dim       = Color(190, 200, 215)

local col_role_leader    = Color(255, 210, 90)
local col_role_medic     = Color(140, 230, 170)
local col_role_support   = Color(110, 210, 255)
local col_role_default   = Color(210, 210, 255)

-- ############################
-- ### UTILS
-- ############################

local function PseudoRandomColorFromSID64(sid64)
    if not sid64 or sid64 == "" then return col_role_default end
    local sum = 0
    for i = 1, #sid64 do
        sum = sum + string.byte(sid64, i)
    end
    local h = (sum * 13) % 360
    local s, v = 0.55, 0.95

    local c = v * s
    local x = c * (1 - math.abs(((h / 60) % 2) - 1))
    local m = v - c
    local r, g, b = 0, 0, 0

    if h < 60 then
        r, g, b = c, x, 0
    elseif h < 120 then
        r, g, b = x, c, 0
    elseif h < 180 then
        r, g, b = 0, c, x
    elseif h < 240 then
        r, g, b = 0, x, c
    elseif h < 300 then
        r, g, b = x, 0, c
    else
        r, g, b = c, 0, x
    end

    return Color(
        math.floor((r + m) * 255),
        math.floor((g + m) * 255),
        math.floor((b + m) * 255),
        255
    )
end

local function RoleColor(role, sid64)
    role = string.lower(role or "")
    if role == "leader" or role == "commander" then return col_role_leader end
    if role == "medic" or role == "healer" then return col_role_medic end
    if role == "support" or role == "engineer" then return col_role_support end
    return PseudoRandomColorFromSID64(sid64)
end

-- diagonal hatch for empty bar part


local function DrawDiagonalHatch(x, y, w, h, frameCol)
    -- diagonal lines strictly clipped inside the bar rect
    frameCol = frameCol or col_line_frame
    surface.SetDrawColor(frameCol.r or 255, frameCol.g or 255, frameCol.b or 255, 90)
    local step = 8

    for offset = -h, w, step do
        local x1 = x + offset
        local y1 = y + h
        local x2 = x + offset + h
        local y2 = y

        -- clip left edge
        if x1 < x then
            local diff = x - x1
            x1 = x
            y1 = y1 - diff
        end

        -- clip right edge
        local right = x + w
        if x2 > right then
            local diff = x2 - right
            x2 = right
            y2 = y2 + diff
        end

        surface.DrawLine(x1, y1, x2, y2)
    end
end


local function DrawValueLine(x, y, w, h, frac, fillCol, frameCol)
    frac = math.Clamp(frac or 0, 0, 1)

    surface.SetDrawColor(col_line_back)
    surface.DrawRect(x, y, w, h)

    local filledW = math.floor(w * frac)

    frameCol = frameCol or col_line_frame

    if filledW > 0 then
        surface.SetDrawColor(fillCol or col_line_fill_hp)
        surface.DrawRect(x + 1, y + 1, filledW - 2, h - 2)
    end

    if filledW < w then
        DrawDiagonalHatch(x + filledW, y, w - filledW, h, frameCol)
    end

    surface.SetDrawColor(frameCol)
    surface.DrawOutlinedRect(x, y, w, h, 1)
end

local function DrawMagBarSegmented(x, y, w, h, frac)
    frac = math.Clamp(frac or 0, 0, 1)

    surface.SetDrawColor(col_line_back)
    surface.DrawRect(x, y, w, h)

    local filledW = math.floor(w * frac)

    local magFrac = frac
    local fillCol = col_line_fill_hp
    local frameCol = col_line_frame
    local shouldBlink = false

    if magFrac <= 0.15 then
        -- критически мало боезапаса: красный бар + красная штриховка
        fillCol = col_line_fill_mag_critical
        frameCol = col_line_fill_mag_critical
        shouldBlink = true
    elseif magFrac <= 0.40 then
        -- мало патронов: мигаем, но оставляем обычный цвет
        shouldBlink = true
    end

    local blinkVisible = true
    if shouldBlink then
        blinkVisible = math.sin(CurTime() * 8) > 0
    end

    if filledW > 0 and blinkVisible then
        surface.SetDrawColor(fillCol)
        surface.DrawRect(x + 1, y + 1, filledW - 2, h - 2)
    end

    if filledW < w and blinkVisible then
        DrawDiagonalHatch(x + filledW, y, w - filledW, h, frameCol)
    end

    local segments = 14
    local segW = w / segments
    surface.SetDrawColor(frameCol.r or 255, frameCol.g or 255, frameCol.b or 255, 30)
    for i = 1, segments - 1 do
        local sx = x + i * segW
        surface.DrawRect(sx, y + 1, 1, h - 2)
    end

    surface.SetDrawColor(frameCol)
    surface.DrawOutlinedRect(x, y, w, h, 1)
end



-- ############################
-- ### SQUAD COMMUNICATION MARKERS
-- ############################

local function DrawSquadCommMarkers()
    if not SW_SquadComms then return end

    local now = CurTime()
    local font_icon = "SW_HUD_AmmoMain"
    local font_text = "SW_HUD_Small"

    for i = #SW_SquadComms, 1, -1 do
        local comm = SW_SquadComms[i]
        local cfgTbl = SW_SQUADS and SW_SQUADS.Comms
        local cfg = cfgTbl and cfgTbl[comm.key] or nil

        local lifetime = (cfg and cfg.time) or 5
        if now - comm.time > lifetime then
            table.remove(SW_SquadComms, i)
        else
            local scr = comm.pos:ToScreen()
            if scr.visible then
                local col = (cfg and cfg.color) or Color(255, 255, 255)
                local text = cfg and cfg.overheadMsg or ""

                draw.SimpleText("▲", font_icon, scr.x, scr.y, col, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)

                if text ~= "" then
                    draw.SimpleText(text, font_text, scr.x, scr.y - 18, col, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
                end
            end
        end
    end
end

-- ############################
-- ### SQUAD DATA
-- ############################

local function GetRawSquadData()
    local squads = rawget(_G, "SW_ClSquads")
    local myID   = rawget(_G, "SW_ClPlayerSquadID")

    if (not myID or myID == 0) and SW_SHARED and isfunction(SW_SHARED.GetPlayerSquad) then
        myID = SW_SHARED.GetPlayerSquad(LocalPlayer()) or 0
    end

    if not myID or myID == 0 then return nil, nil end
    if not istable(squads) then return myID, nil end

    return myID, squads[myID]
end

local function BuildSquadRoster()
    if not cfg.showSquadUI then return nil end

    local ply = LocalPlayer()
    if not IsValid(ply) then return nil end

    local myID, squad = GetRawSquadData()
    if not myID or not squad or not istable(squad.members) then return nil end

    -- формируем индексы так, чтобы лидер отряда всегда был под номером 1
    local leaderSID = squad.leader
    local otherSIDs = {}

    for sid64, _ in pairs(squad.members) do
        if sid64 ~= leaderSID then
            otherSIDs[#otherSIDs + 1] = sid64
        end
    end

    table.sort(otherSIDs)

    local indexBySID = {}
    local nextIndex = 1

    if leaderSID then
        indexBySID[leaderSID] = nextIndex
        nextIndex = nextIndex + 1
    end

    for _, sid in ipairs(otherSIDs) do
        indexBySID[sid] = nextIndex
        nextIndex = nextIndex + 1
    end

    local roster = {}
    for _, p in ipairs(player.GetAll()) do
        if IsValid(p) then
            local sid64 = p:SteamID64()
            local m = squad.members[sid64]
            if m then
                local idx = indexBySID[sid64] or 1
                local first = string.upper(string.sub(p:Nick() or "?", 1, 1))
                local idText = first .. tostring(idx)
                local col = RoleColor(m.role or "", sid64)

                roster[#roster + 1] = {
                    ply     = p,
                    idText  = idText,
                    color   = col,
                    index   = idx,
                    isLocal = (p == ply),
                }
            end
        end
    end

    table.sort(roster, function(a, b)
        if a.isLocal ~= b.isLocal then
            -- локальный игрок рисуется в основном HUD-панеле, поэтому в списке тиммейтов он идёт последним
            return not a.isLocal
        end
        return (a.index or 0) < (b.index or 0)
    end)

    return roster
end

-- ############################
-- ### MAIN 2-ROW PANEL
-- ############################

local function DrawMainHudPanel()
    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() then return end

    local scrW, scrH = ScrW(), ScrH()
    local panelW = math.Clamp(math.floor(scrW * 0.34), 520, 640)
    local panelH = 64
    local baseX  = 32
    local baseY  = scrH - 36

    local x = baseX
    local y = baseY - panelH

    surface.SetDrawColor(col_bg_soft_high)
    surface.DrawRect(x, y, panelW, panelH)

    surface.SetDrawColor(255, 255, 255, 40)
    surface.DrawRect(x, y, panelW, 1)

    local hp   = math.max(ply:Health() or 0, 0)
    local maxH = math.max(ply:GetMaxHealth() or 100, 1)
    local armor = math.max(ply:Armor() or 0, 0)

    local hpFrac  = math.Clamp(hp / maxH, 0, 1)
    local armFrac = math.Clamp(armor / 100, 0, 1)

    local wep = ply:GetActiveWeapon()
    local clip, reserve, clipSize = -1, 0, -1
    if IsValid(wep) then
        clip = wep:Clip1() or -1
        local primaryType = wep:GetPrimaryAmmoType()
        if primaryType and primaryType >= 0 then
            reserve = ply:GetAmmoCount(primaryType) or 0
        end
        if wep.Primary and type(wep.Primary.ClipSize) == "number" then
            clipSize = wep.Primary.ClipSize
        elseif wep.GetMaxClip1 then
            clipSize = wep:GetMaxClip1()
        end
    end

    if not clipSize or clipSize <= 0 then
        if clip > 0 then clipSize = clip end
    end

    local magFrac = 0
    if clipSize and clipSize > 0 and clip >= 0 then
        magFrac = math.Clamp(clip / clipSize, 0, 1)
    elseif clip > 0 then
        magFrac = 1
    end

    local roster = BuildSquadRoster()
    local idText, idColor
    if roster then
        for _, entry in ipairs(roster) do
            if entry.isLocal then
                idText  = entry.idText
                idColor = entry.color
                break
            end
        end
    end
    if not idText then
        local first = string.upper(string.sub(ply:Nick() or "?", 1, 1))
        idText = first .. "1"
        idColor = col_role_default
    end

    local rowPaddingX = 10
    local rowSpacingY = 5
    local rowHeight   = (panelH - rowSpacingY * 3) / 2

    -- bottom row
    local bottomY = y + panelH - rowSpacingY - rowHeight


    -- square ID block, centered in whole panel
    local idSize  = math.floor(panelH - 12)
    local idX     = x + rowPaddingX
    local idY     = y + (panelH - idSize) / 2

    surface.SetDrawColor(col_bg_soft)
    surface.DrawRect(idX, idY, idSize, idSize)

    surface.SetDrawColor(idColor.r, idColor.g, idColor.b, 255)
    surface.DrawOutlinedRect(idX, idY, idSize, idSize, 1)

    -- inner "air" frame
    local pad = math.floor(idSize * 0.15)
    surface.SetDrawColor(255, 255, 255, 25)
    surface.DrawOutlinedRect(idX + pad, idY + pad, idSize - pad * 2, idSize - pad * 2, 1)

    draw.SimpleText(idText, "SW_HUD_SquadID",
        idX + idSize / 2, idY + idSize / 2,
        col_text_main, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)    local barAreaX = idX + idSize + 14
    local barAreaW = panelW - barAreaX - rowPaddingX

    local lineH = math.floor(rowHeight * 0.6)
    local hpY   = bottomY + math.floor((rowHeight - lineH * 2 - 4) / 2)

    local hpFillCol = col_line_fill_hp
    local hpFrameCol = col_line_frame
    if hpFrac <= 0.3 then
        hpFillCol = col_line_fill_hp_critical
        hpFrameCol = col_line_fill_hp_critical
    end
    DrawValueLine(barAreaX, hpY, barAreaW, lineH, hpFrac, hpFillCol, hpFrameCol)
    DrawValueLine(barAreaX, hpY + lineH + 4, barAreaW, lineH, armFrac, col_line_fill_arm)

    -- top row
    local topY = y + rowSpacingY
    local topLineH = math.floor(rowHeight * 0.75)

    local magX = barAreaX
    local magW = math.floor(panelW * 0.5)

    DrawMagBarSegmented(magX, topY + rowHeight / 2 - topLineH / 2, magW, topLineH, magFrac)

    local ammoX = magX + magW + 12
    local ammoY = topY + rowHeight / 2 - 12

    local clipText = (clip >= 0) and tostring(clip) or "--"
    local reserveText = tostring(reserve)

    surface.SetFont("SW_HUD_AmmoMain")
    local clipW, _ = surface.GetTextSize(clipText)

    draw.SimpleText(clipText, "SW_HUD_AmmoMain",
        ammoX, ammoY, col_text_main, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)

    draw.SimpleText("/ " .. reserveText, "SW_HUD_AmmoSub",
        ammoX + clipW + 6, ammoY + 10, col_text_dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)

    local iconSize = rowHeight
    local iconX = x + panelW - rowPaddingX - iconSize
    local iconY = topY

    surface.SetDrawColor(col_bg_soft)
    surface.DrawRect(iconX, iconY, iconSize, iconSize)

    surface.SetDrawColor(255, 255, 255, 70)
    surface.DrawOutlinedRect(iconX, iconY, iconSize, iconSize, 1)

    local iconLabel = "??"
    if IsValid(wep) then
        local cls = string.lower(wep:GetClass() or "")
        if cls:find("pistol", 1, true) then
            iconLabel = "P"
        elseif cls:find("smg", 1, true) then
            iconLabel = "S"
        elseif cls:find("shotgun", 1, true) then
            iconLabel = "SG"
        elseif cls:find("sniper", 1, true) or cls:find("rifle", 1, true) then
            iconLabel = "R"
        else
            iconLabel = string.upper(string.sub(cls, 1, 2))
        end
    end

    draw.SimpleText(iconLabel, "SW_HUD_Main",
        iconX + iconSize / 2, iconY + iconSize / 2,
        col_text_main, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)

    return x, y, panelW, panelH, roster
end

-- ############################
-- ### SQUAD STACK ABOVE HUD
-- ############################


local function DrawSquadTeammates(roster, panelX, panelY, panelW)
    if not cfg.showSquadUI then return end
    if not roster or #roster == 0 then return end

    local teammates = {}
    for _, entry in ipairs(roster) do
        if not entry.isLocal then
            teammates[#teammates + 1] = entry
        end
    end
    if #teammates == 0 then return end

    local rowH    = 20
    local spacing = 4
    local baseX   = panelX + 6
    local baseY   = panelY - (#teammates * (rowH + spacing) + 6)

    for i, entry in ipairs(teammates) do
        local p = entry.ply
        if IsValid(p) then
            local hp   = math.max(p:Health() or 0, 0)
            local maxH = math.max(p:GetMaxHealth() or 100, 1)
            local frac = math.Clamp(maxH > 0 and hp / maxH or 0, 0, 1)

            local y      = baseY + (i - 1) * (rowH + spacing)
            local lp = LocalPlayer()
            local distMeters
            if IsValid(lp) and lp ~= p then
                local d = lp:GetPos():Distance(p:GetPos())
                distMeters = math.floor(d / 39.37 + 0.5)
            end

            local idSize = rowH
            local idX    = baseX

            surface.SetDrawColor(col_bg_soft)
            surface.DrawRect(idX, y, idSize, idSize)
            surface.SetDrawColor(entry.color.r, entry.color.g, entry.color.b, 255)
            surface.DrawOutlinedRect(idX, y, idSize, idSize, 1)

            draw.SimpleText(entry.idText, "SW_HUD_SquadID",
                idX + idSize * 0.5, y + idSize * 0.5,
                col_text_main, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)

            local barX  = idX + idSize + 4
            local barW  = panelW * 0.45
            local lineH = 6
            local barY  = y + (rowH - lineH) * 0.5

            local hpFillCol  = col_line_fill_hp
            local hpFrameCol = col_line_frame
            if frac <= 0.3 then
                hpFillCol  = col_line_fill_hp_critical
                hpFrameCol = col_line_fill_hp_critical
            end

            DrawValueLine(barX, barY, barW, lineH, frac, hpFillCol, hpFrameCol)

            local nameText = p:Nick() or "?"
            draw.SimpleText(nameText, "SW_HUD_Small",
                barX + 2, y + rowH * 0.5,
                col_text_dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)

            local hpTextCol = (frac <= 0.3) and hpFillCol or col_text_main
            draw.SimpleText(tostring(hp), "SW_HUD_Small",
                barX + barW + 8, y + rowH * 0.5,
                hpTextCol, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)

            if distMeters then
                draw.SimpleText(tostring(distMeters) .. "m", "SW_HUD_Small",
                    barX + barW + 60, y + rowH * 0.5,
                    col_text_dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            end
        end
    end
end


local function DrawSquadIDWorld(roster)
    if not cfg.showSquadUI then return end
    if not roster or #roster == 0 then return end

    local lp = LocalPlayer()
    if not IsValid(lp) then return end

    for _, entry in ipairs(roster) do
        local p = entry.ply
        if IsValid(p) and p ~= lp and p:Alive() then
            local pos = p:EyePos() + Vector(0, 0, 14)
            local scr = pos:ToScreen()
            if scr.visible then
                local d = lp:GetPos():Distance(p:GetPos())
                local distMeters = math.floor(d / 39.37 + 0.5)

                local idLabel = "[" .. (entry.idText or "?") .. "]"
                draw.SimpleText(idLabel, "SW_HUD_SquadID",
                    scr.x, scr.y, entry.color or col_text_main,
                    TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM)

                draw.SimpleText(tostring(distMeters) .. "m", "SW_HUD_Small",
                    scr.x, scr.y + 2, col_text_dim,
                    TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
            end
        end
    end
end

-- ############################
-- ### WEAPON SELECTOR (bottom center, disabled by cfg)
-- ############################

local lastWeaponSwitch = 0
local selectorFadeTime = 3.0

local function SortWeaponsBySlot(a, b)
    if not IsValid(a) or not IsValid(b) then return false end
    local sa, sb = a:GetSlot() or 0, b:GetSlot() or 0
    if sa ~= sb then return sa < sb end
    local pa, pb = a:GetSlotPos() or 0, b:GetSlotPos() or 0
    return pa < pb
end

local function DrawWeaponSelector()
    if not cfg.showWeaponSelector then return end

    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() then return end
    if CurTime() - lastWeaponSwitch > selectorFadeTime then return end

    local wep = ply:GetActiveWeapon()
    if not IsValid(wep) then return end

    local weapons = ply:GetWeapons()
    if not weapons or #weapons <= 1 then return end

    table.sort(weapons, SortWeaponsBySlot)

    local scrW, scrH = ScrW(), ScrH()
    local count = #weapons
    local itemW = 54
    local itemH = 30
    local margin = 4
    local totalW = count * itemW + (count - 1) * margin
    local x = (scrW - totalW) / 2
    local y = scrH - 120

    for i, w in ipairs(weapons) do
        local isActive = (w == wep)
        local ix = x + (i - 1) * (itemW + margin)

        surface.SetDrawColor(col_bg_soft)
        surface.DrawRect(ix, y, itemW, itemH)

        local borderCol = isActive and col_line_fill_hp or col_line_back
        surface.SetDrawColor(borderCol.r, borderCol.g, borderCol.b, 255)
        surface.DrawOutlinedRect(ix, y, itemW, itemH, isActive and 2 or 1)

        local slotIndex = (w:GetSlot() or 0) + 1
        draw.SimpleText(tostring(slotIndex), "SW_HUD_Small",
            ix + 4, y + 2, col_text_dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)

        local cls = string.lower(w:GetClass() or "")
        local short
        if cls:find("pistol", 1, true) then
            short = "PST"
        elseif cls:find("smg", 1, true) then
            short = "SMG"
        elseif cls:find("shotgun", 1, true) then
            short = "SG"
        elseif cls:find("sniper", 1, true) or cls:find("rifle", 1, true) then
            short = "RFL"
        else
            short = string.upper(string.sub(cls, 1, 3))
        end

        draw.SimpleText(short, "SW_HUD_Small",
            ix + itemW - 4, y + itemH - 4,
            col_text_main, TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM)
    end
end

hook.Add("PlayerSwitchWeapon", "SW_HUD_WeaponSwitch_HelldiversUnified", function(ply, old, new)
    if ply ~= LocalPlayer() then return end
    lastWeaponSwitch = CurTime()
end)

-- ############################
-- ### HOOKS
-- ############################

hook.Add("HUDShouldDraw", "SW_HUD_HideDefault_HelldiversUnified", function(name)
    if not cfg.enable then return end

    local block = {
        CHudHealth        = true,
        CHudBattery       = true,
        CHudAmmo          = true,
        CHudSecondaryAmmo = true
    }

    -- Блокируем стоковый weapon selector только если включён наш кастомный
    if cfg.showWeaponSelector then
        block.CHudWeaponSelection = true -- hide default selector, wheel input stays
    end

    if block[name] then
        return false
    end
end)

hook.Add("HUDPaint", "SW_HUD_HelldiversUnified", function()
    if not cfg.enable then return end

    local x, y, w, h, roster = DrawMainHudPanel()
    if x and roster then
        DrawSquadTeammates(roster, x, y, w)
        DrawSquadIDWorld(roster)
    end
    DrawWeaponSelector()
end)

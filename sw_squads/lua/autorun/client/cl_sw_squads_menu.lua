if not CLIENT then return end

SW_ClSquads   = SW_ClSquads or {}
SW_SquadComms = SW_SquadComms or {}

-- Проверка: является ли локальный игрок лидером своего отряда
local function SW_Squads_IsLeader()
    local lp = LocalPlayer()
    if not IsValid(lp) then return false end

    local myId = rawget(_G, "SW_ClPlayerSquadID") or 0
    local sq   = SW_ClSquads[myId]
    if not sq or not sq.leader then return false end

    local sid64 = lp:SteamID64()
    if not sid64 then return false end

    return sq.leader == sid64
end

-- Обновление локальной информации об отряде
local function updateLocalSquadInfo(id, sq)
    local lp = LocalPlayer()
    if not IsValid(lp) then return end

    local sid64 = lp:SteamID64() or ""
    lp.SW_SquadID    = id
    lp.SW_SquadIndex = sq.indexes and sq.indexes[sid64] or 1

    _G.SW_ClPlayerSquadID = id
end

-- Синхронизация состава отряда
net.Receive("SW_Squad_Sync", function()
    local id = net.ReadUInt(8)
    local sq = net.ReadTable()

    SW_ClSquads[id] = sq
    updateLocalSquadInfo(id, sq)
end)

net.Receive("SW_Squad_Clear", function()
    local lp = LocalPlayer()
    if not IsValid(lp) then return end

    lp.SW_SquadID    = 0
    lp.SW_SquadIndex = nil

    _G.SW_ClPlayerSquadID = 0
end)

-- Окно приглашения в отряд
net.Receive("SW_Squad_Invite", function()
    local squadId   = net.ReadUInt(8)
    local leader    = net.ReadString()
    local squadName = net.ReadString()

    local frame = vgui.Create("DFrame")
    frame:SetTitle("Приглашение в отряд")
    frame:SetSize(360, 140)
    frame:Center()
    frame:MakePopup()

    local label = vgui.Create("DLabel", frame)
    label:SetText(leader .. " приглашает тебя в отряд \"" .. squadName .. "\"")
    label:Dock(TOP)
    label:DockMargin(8, 8, 8, 8)
    label:SetWrap(true)
    label:SetAutoStretchVertical(true)

    local btnAccept = vgui.Create("DButton", frame)
    btnAccept:SetText("Принять")
    btnAccept:Dock(LEFT)
    btnAccept:DockMargin(8, 8, 4, 8)
    btnAccept.DoClick = function()
        net.Start("SW_Squad_InviteResponse")
            net.WriteBool(true)
            net.WriteUInt(squadId, 8)
        net.SendToServer()
        frame:Close()
    end

    local btnDecline = vgui.Create("DButton", frame)
    btnDecline:SetText("Отклонить")
    btnDecline:Dock(RIGHT)
    btnDecline:DockMargin(4, 8, 8, 8)
    btnDecline.DoClick = function()
        net.Start("SW_Squad_InviteResponse")
            net.WriteBool(false)
            net.WriteUInt(squadId, 8)
        net.SendToServer()
        frame:Close()
    end
end)

-- Получение коммуникаций / пингов
net.Receive("SW_Squad_CommBroadcast", function()
    local commKey = net.ReadString()
    local pos     = net.ReadVector()
    local fromPly = net.ReadEntity()

    SW_SquadComms = SW_SquadComms or {}
    table.insert(SW_SquadComms, {
        key  = commKey,
        pos  = pos,
        from = IsValid(fromPly) and fromPly or nil,
        time = CurTime(),
    })

    local cfgTbl = SW_SQUADS and SW_SQUADS.Comms
    local cfg    = cfgTbl and cfgTbl[commKey] or nil

    if cfg and cfg.chatMsg then
        local name = IsValid(fromPly) and fromPly:Nick() or "Солдат"
        local msg  = string.gsub(cfg.chatMsg, "%%PLAYER%%", name)

        local col = cfg.color or Color(255, 255, 255)
        chat.AddText(col, "[SQUAD] ", color_white, msg)
    end
end)

-- Отправка коммуникации
local function SW_Squads_SendComm(commKey)
    local lp = LocalPlayer()
    if not IsValid(lp) then return end

    if not SW_SQUADS or not SW_SQUADS.Comms or not SW_SQUADS.Comms[commKey] then return end

    local tr = lp:GetEyeTrace()
    local pos = tr.HitPos or lp:GetPos()

    net.Start("SW_Squad_Comm")
        net.WriteString(commKey)
        net.WriteVector(pos)
    net.SendToServer()
end

-- Окно управления отрядом (список отрядов / участников)
local function SW_Squads_OpenMenu()
    local lp = LocalPlayer()
    if not IsValid(lp) then return end

    local mySquadId = rawget(_G, "SW_ClPlayerSquadID") or 0
    local mySquad   = SW_ClSquads[mySquadId]

    local frame = vgui.Create("DFrame")
    frame:SetTitle("Отряды")
    frame:SetSize(520, 360)
    frame:Center()
    frame:MakePopup()

    local topBar = vgui.Create("DPanel", frame)
    topBar:Dock(TOP)
    topBar:SetTall(40)
    topBar:DockMargin(4, 4, 4, 4)

    local btnRefresh = vgui.Create("DButton", topBar)
    btnRefresh:SetText("Обновить")
    btnRefresh:Dock(LEFT)
    btnRefresh:DockMargin(4, 4, 4, 4)
    btnRefresh.DoClick = function()
        frame:Close()
        timer.Simple(0, SW_Squads_OpenMenu)
    end

    local labelInfo = vgui.Create("DLabel", topBar)
    labelInfo:Dock(FILL)
    labelInfo:DockMargin(4, 4, 4, 4)
    if mySquad then
        labelInfo:SetText("Твой отряд: " .. (mySquad.name or ("#" .. mySquadId)))
    else
        labelInfo:SetText("Ты не в отряде.")
    end

    local main = vgui.Create("DPanel", frame)
    main:Dock(FILL)
    main:DockMargin(4, 0, 4, 4)

    local squadsList = vgui.Create("DListView", main)
    squadsList:Dock(LEFT)
    squadsList:SetWide(260)
    squadsList:AddColumn("ID")
    squadsList:AddColumn("Название")
    squadsList:AddColumn("Игроков")

    for id, sq in pairs(SW_ClSquads) do
        local count = sq.members and table.Count(sq.members) or 0
        squadsList:AddLine(id, sq.name or ("Squad #" .. id), count)
    end

    local rightPanel = vgui.Create("DPanel", main)
    rightPanel:Dock(FILL)
    rightPanel:DockMargin(8, 0, 0, 0)

    local lblMy = vgui.Create("DLabel", rightPanel)
    lblMy:Dock(TOP)
    lblMy:DockMargin(4, 4, 4, 4)
    lblMy:SetText("Участники твоего отряда")
    lblMy:SetTall(20)

    local membersList = vgui.Create("DListView", rightPanel)
    membersList:Dock(FILL)
    membersList:AddColumn("Игрок")
    membersList:AddColumn("Роль")

    local function populateMembers()
        membersList:Clear()
        local sq = SW_ClSquads[rawget(_G, "SW_ClPlayerSquadID") or 0]
        if not sq or not sq.members then return end

        for sid64, info in pairs(sq.members) do
            local nick = sid64
            for _, ply2 in ipairs(player.GetAll()) do
                if ply2:SteamID64() == sid64 then
                    nick = ply2:Nick()
                    break
                end
            end

            membersList:AddLine(nick, info.role or "member")
        end
    end

    populateMembers()

    local bottomBar = vgui.Create("DPanel", rightPanel)
    bottomBar:Dock(BOTTOM)
    bottomBar:SetTall(90)

    local entryInvite = vgui.Create("DTextEntry", bottomBar)
    entryInvite:Dock(TOP)
    entryInvite:DockMargin(4, 4, 4, 4)
    entryInvite:SetPlaceholderText("Ник игрока для приглашения")

    local btnInvite = vgui.Create("DButton", bottomBar)
    btnInvite:SetText("Пригласить в отряд (нужен отряд)")
    btnInvite:Dock(TOP)
    btnInvite:DockMargin(4, 0, 4, 4)
    btnInvite.DoClick = function()
        local txt = string.Trim(entryInvite:GetValue() or "")
        if txt == "" then return end
        LocalPlayer():ConCommand('say !invitesquad ' .. txt)
    end
end

concommand.Add("sw_squads_menu", SW_Squads_OpenMenu)

-- ################################
-- ### РАДИАЛЬНОЕ МЕНЮ КОМАНД / ПРИКАЗОВ
-- ################################

local RADIAL_CATEGORIES = {
    {
        key   = "commands",
        label = "Команды",
        items = { "LOOK_HERE", "PING_ENEMY", "PING_NORMAL", "NEED_SUPPORT", "NEED_MEDIC" },
    },
    {
        key   = "orders",
        label = "Приказы",
        items = { "ORDER_ATTACK", "ORDER_HOLD", "ORDER_RETREAT" },
    },
}

local PANEL = {}

function PANEL:Init()
    self:SetSize(ScrW(), ScrH())
    self:MakePopup()
    self:SetKeyboardInputEnabled(true)
    self:SetMouseInputEnabled(true)

    self.mode = "root" -- "root" / "category"
    self.activeCategory = nil
    self.hoverIndex = nil
end

function PANEL:OnKeyCodePressed(code)
    if code == KEY_ESCAPE then
        self:Remove()
    end
end

local function angleBetween(centerX, centerY, x, y)
    local dx = x - centerX
    local dy = centerY - y
    local ang = math.deg(math.atan2(dy, dx))
    if ang < 0 then ang = ang + 360 end
    return ang
end

local function angleDiff(a, b)
    local d = (a - b + 180) % 360 - 180
    if d < 0 then d = -d end
    return d
end

function PANEL:Think()
    local cx, cy = ScrW() / 2, ScrH() / 2
    local mx, my = gui.MouseX(), gui.MouseY()
    local ang = angleBetween(cx, cy, mx, my)

    self.hoverIndex = nil

    if self.mode == "root" then
        local count = #RADIAL_CATEGORIES
        if count == 0 then return end
        local step = 360 / count
        for i = 1, count do
            local mid = 90 - (i - 0.5) * step
            if angleDiff(ang, mid) <= step * 0.5 then
                self.hoverIndex = i
                break
            end
        end
    elseif self.mode == "category" and self.activeCategory then
        local cfg = self.activeCategory
        local items = cfg.items or {}
        local count = #items
        if count == 0 then return end
        local step = 360 / count
        for i = 1, count do
            local mid = 90 - (i - 0.5) * step
            if angleDiff(ang, mid) <= step * 0.5 then
                self.hoverIndex = i
                break
            end
        end
    end
end

function PANEL:OnMouseReleased(code)
    if code == MOUSE_RIGHT then
        if self.mode == "category" then
            self.mode = "root"
            self.activeCategory = nil
            return
        else
            self:Remove()
            return
        end
    end

    if code ~= MOUSE_LEFT then return end

    if self.mode == "root" then
        if not self.hoverIndex then
            self:Remove()
            return
        end
        self.activeCategory = RADIAL_CATEGORIES[self.hoverIndex]
        self.mode = "category"
        return
    end

    if self.mode == "category" and self.activeCategory then
        if not self.hoverIndex then
            self.mode = "root"
            self.activeCategory = nil
            return
        end

        local cfg = self.activeCategory
        local items = cfg.items or {}
        local key = items[self.hoverIndex]
        if not key then return end

        if cfg.key == "orders" and not SW_Squads_IsLeader() then
            surface.PlaySound("buttons/button10.wav")
        else
            SW_Squads_SendComm(key)
            surface.PlaySound("buttons/button15.wav")
        end

        self:Remove()
    end
end

function PANEL:Paint(w, h)
    local cx, cy = w / 2, h / 2

    surface.SetDrawColor(0, 0, 0, 180)
    surface.DrawRect(0, 0, w, h)

    draw.SimpleText("Отрядное меню", "SW_HUD_AmmoMain", cx, cy - 140, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    draw.SimpleText("ЛКМ - выбрать, ПКМ - назад / закрыть", "SW_HUD_Small", cx, cy - 120, Color(200, 200, 200, 220), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)

    surface.SetDrawColor(255, 255, 255, 10)
    local radiusCenter = 40
    local poly = {}
    for i = 0, 32 do
        local a = math.rad(i / 32 * 360)
        table.insert(poly, { x = cx + math.cos(a) * radiusCenter, y = cy - math.sin(a) * radiusCenter })
    end
    surface.DrawPoly(poly)

    if self.mode == "root" then
        local count = #RADIAL_CATEGORIES
        if count == 0 then return end

        local step = 360 / count
        surface.SetFont("SW_HUD_Small")

        for i, cat in ipairs(RADIAL_CATEGORIES) do
            local midAng = 90 - (i - 0.5) * step
            local rad = math.rad(midAng)

            local radius = 130
            local tx = cx + math.cos(rad) * radius
            local ty = cy - math.sin(rad) * radius

            local txt = cat.label or "?"
            local tw, th = surface.GetTextSize(txt)
            local boxW, boxH = tw + 24, th + 10

            local hovered = (self.hoverIndex == i)

            local bgCol = Color(20, 30, 60, 220)
            if cat.key == "orders" then
                bgCol = Color(60, 40, 10, 220)
            end
            if hovered then
                bgCol = Color(bgCol.r + 40, bgCol.g + 40, bgCol.b + 40, 240)
            end

            surface.SetDrawColor(255, 255, 255, hovered and 70 or 25)
            surface.DrawLine(cx, cy, tx, ty)

            draw.RoundedBox(8, tx - boxW / 2, ty - boxH / 2, boxW, boxH, bgCol)

            local textCol = color_white
            if hovered then
                textCol = Color(255, 230, 120)
            end

            draw.SimpleText(txt, "SW_HUD_Small", tx, ty, textCol, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        end
    elseif self.mode == "category" and self.activeCategory then
        local cfg = self.activeCategory
        local items = cfg.items or {}
        local count = #items
        if count == 0 then return end

        local step = 360 / count

        draw.SimpleText(cfg.label or "?", "SW_HUD_AmmoMain", cx, cy - 100, Color(200, 220, 255), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)

        surface.SetFont("SW_HUD_Small")

        for i, key in ipairs(items) do
            local commCfg = SW_SQUADS and SW_SQUADS.Comms and SW_SQUADS.Comms[key] or nil
            local label = commCfg and commCfg.overheadMsg
            if not label or label == "" then
                label = key
            end

            local midAng = 90 - (i - 0.5) * step
            local rad = math.rad(midAng)

            local radius = 190
            local bx = cx + math.cos(rad) * radius
            local by = cy - math.sin(rad) * radius

            local tw, th = surface.GetTextSize(label)
            local boxW, boxH = tw + 26, th + 10

            local isOrder = (cfg.key == "orders")
            local disabled = isOrder and not SW_Squads_IsLeader()
            local hovered = (self.hoverIndex == i)

            local bgCol
            if isOrder then
                bgCol = Color(80, 60, 10, 230)
            else
                bgCol = Color(20, 40, 80, 230)
            end

            if disabled then
                bgCol = Color(30, 30, 30, 200)
            elseif hovered then
                bgCol = Color(bgCol.r + 40, bgCol.g + 40, bgCol.b + 40, 255)
            end

            surface.SetDrawColor(255, 255, 255, hovered and 80 or 30)
            surface.DrawLine(cx, cy, bx, by)

            draw.RoundedBox(8, bx - boxW / 2, by - boxH / 2, boxW, boxH, bgCol)

            local textCol = color_white
            if disabled then
                textCol = Color(160, 160, 160)
            elseif hovered then
                textCol = Color(255, 230, 150)
            end

            draw.SimpleText(label, "SW_HUD_Small", bx, by, textCol, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        end
    end
end

vgui.Register("SW_Squad_RadialMenu", PANEL, "DPanel")

concommand.Add("sw_squad_radial", function()
    local lp = LocalPlayer()
    if not IsValid(lp) then return end

    local mySquadId = rawget(_G, "SW_ClPlayerSquadID") or 0
    if mySquadId == 0 then return end

    if not SW_SQUADS or not SW_SQUADS.Comms then return end

    if IsValid(SW_SquadRadial) then
        SW_SquadRadial:Remove()
    end

    SW_SquadRadial = vgui.Create("SW_Squad_RadialMenu")
end)

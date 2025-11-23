AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

util.AddNetworkString("SW_Tower_StartHack")
util.AddNetworkString("SW_Tower_HackInput")
util.AddNetworkString("SW_Tower_HackResult")
util.AddNetworkString("SW_Tower_HackCancel")
util.AddNetworkString("SW_Tower_HoloState")

local DIRS = {"L","R","U","D"}

-- Генерация последовательности с учётом онлайна / времени и бонусов от сквада
local function GenerateSequence(ent)
    local baseMin, baseMax = 5, 10
    local len = math.random(baseMin, baseMax)

    -- сложность по количеству игроков на сервере
    local pcount = #player.GetAll()
    local extraPlayers = 0
    if pcount > 4 then
        extraPlayers = math.floor((pcount - 4) / 2)
    end

    -- сложность по времени карты (каждые 10 минут +1)
    local extraTime = math.floor(CurTime() / 600)

    len = len + extraPlayers + extraTime

    -- бонус от сквада: чем больше тиммейтов рядом, тем короче последовательность
    if IsValid(ent) and ent.HackAssistCount and ent.HackAssistCount > 0 then
        local bonus = math.min(ent.HackAssistCount, 3)
        len = len - bonus
    end

    -- не даём уйти в экстремумы
    len = math.Clamp(len, 4, 12)

    local seq = {}
    for i = 1, len do
        seq[i] = DIRS[math.random(#DIRS)]
    end
    return seq
end


local function SequenceToString(seq)
    if not seq then return "" end
    return table.concat(seq, "")
end

local function IsPlayerInFront(ent, ply)
    local dirToPlayer = (ply:GetPos() - ent:GetPos()):GetNormalized()
    local forward     = ent:GetForward()
    local dot         = forward:Dot(dirToPlayer)
    return dot > 0.5
end

local function SendHoloState(ent, state)
    net.Start("SW_Tower_HoloState")
        net.WriteEntity(ent)
        net.WriteBool(state)
    net.Broadcast()
end

-- =========================
-- INIT
-- =========================

function ENT:Initialize()
    self:SetModel("models/ace/sw/rh/cgi_console_01.mdl")

    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    local phys = self:GetPhysicsObject()
    if IsValid(phys) then phys:Wake() end

    self:SetUseType(SIMPLE_USE)

    self.HackInProgress = false
    self.HackPlayer     = nil
    self.HackStage      = 0
    self.MaxStages      = 2
    self.HackProgress   = 0
    self.HackSequence   = nil

    self.Hacked         = false

    self:SetNWBool   ("SW_Hacked",   false)
    self:SetNWString ("SW_HackSeq",  "")
    self:SetNWInt    ("SW_HackProg", 0)

    self:SetNWBool  ("SW_HackLoading3D", false)
    self:SetNWFloat ("SW_HackLoadStart3D", 0)
    self:SetNWFloat ("SW_HackLoadDur3D", 0)
end

function ENT:SpawnFunction(ply, tr, ClassName)
    if not tr.Hit then return end

    local spawnPos = tr.HitPos + tr.HitNormal * 2
    local ent      = ents.Create(ClassName or "sw_network_tower_console")
    if not IsValid(ent) then return end

    ent:SetPos(spawnPos)
    local ang = ply:EyeAngles()
    ang.p = 0
    ang.r = 0
    ent:SetAngles(ang)
    ent:Spawn()
    ent:Activate()

    return ent
end

-- =========================
-- STATE
-- =========================

function ENT:ResetHackState()
    self.HackInProgress = false
    self.HackPlayer     = nil
    self.HackProgress   = 0
    self.HackSequence   = nil
    self.HackStage      = 0

    self:SetNWString("SW_HackSeq",  "")
    self:SetNWInt   ("SW_HackProg", 0)

    self:SetNWBool ("SW_HackLoading3D", false)
    self:SetNWFloat("SW_HackLoadStart3D", 0)
    self:SetNWFloat("SW_HackLoadDur3D", 0)
end

function ENT:BeginHack(ply)
    if self.Hacked then return end

    self.HackInProgress = true
    self.HackPlayer     = ply
    self.HackStage      = 1
    self.MaxStages      = 2
    self.HackProgress   = 0

    -- интеграция со сквадами: считаем тиммейтов рядом для бонуса к взлому
    self.HackSquadID    = 0
    self.HackAssistCount = 0

    if SW_SHARED and SW_SHARED.GetPlayerSquad then
        local squadID = SW_SHARED.GetPlayerSquad(ply)
        self.HackSquadID = squadID

        if squadID > 0 then
            local radiusSqr = (400) * (400)
            local pos = self:GetPos()
            for _, other in ipairs(player.GetAll()) do
                if other ~= ply and IsValid(other) and other:Alive() and SW_SHARED.GetPlayerSquad(other) == squadID then
                    if other:GetPos():DistToSqr(pos) <= radiusSqr then
                        self.HackAssistCount = (self.HackAssistCount or 0) + 1
                    end
                end
            end

            if self.HackAssistCount > 0 and ply.ChatPrint then
                ply:ChatPrint("С тобой рядом членов отряда: " .. self.HackAssistCount .. " — взлом будет проще.")
            end
        end
    end

    self.HackSequence   = GenerateSequence(self)

    -- делаем 3D2D видимым для всех (показываем стрелочки первой стадии)
    self:SetNWString("SW_HackSeq",  SequenceToString(self.HackSequence))
    self:SetNWInt   ("SW_HackProg", 0)

    -- в начале взлома индикатор загрузки 3D2D выключен
    self:SetNWBool ("SW_HackLoading3D", false)
    self:SetNWFloat("SW_HackLoadStart3D", 0)
    self:SetNWFloat("SW_HackLoadDur3D", 0)

    SendHoloState(self, true)

    -- а это – данные чисто для derma-мини-игры у конкретного игрока
    net.Start("SW_Tower_StartHack")
        net.WriteEntity(self)
        net.WriteTable(self.HackSequence)
    net.Send(ply)
end

-- =========================
-- USE
-- =========================

function ENT:Use(activator, caller)
    local ply = activator
    if not IsValid(ply) or not ply:IsPlayer() then return end

    if self.Hacked then
        if ply.ChatPrint then ply:ChatPrint("Эта консоль уже взломана.") end
        return
    end

    -- привязываем к ближайшей башне, если ещё не привязана
    if not IsValid(self:GetLinkedTower()) then
        local nearest, bestD
        bestD = math.huge
        for _, t in ipairs(ents.FindByClass("sw_network_tower")) do
            local d = self:GetPos():DistToSqr(t:GetPos())
            if d < bestD then
                bestD = d
                nearest = t
            end
        end
        if IsValid(nearest) then
            self:SetLinkedTower(nearest)
        end
    end

    local tower = self:GetLinkedTower()
    if not IsValid(tower) then
        if ply.ChatPrint then ply:ChatPrint("Рядом нет башни для взлома.") end
        return
    end

    -- башня должна быть оффлайн
    if tower.GetTowerState and tower:GetTowerState() ~= 0 then
        if ply.ChatPrint then ply:ChatPrint("Эта башня уже активна или взламывается.") end
        return
    end

    if not IsPlayerInFront(self, ply) then return end

    if self.HackInProgress and self.HackPlayer ~= ply then
        if ply.ChatPrint then ply:ChatPrint("Консоль уже взламывает другой игрок.") end
        return
    end

    if not self.HackInProgress then
        self:BeginHack(ply)
    end
end


-- =========================
-- STAGES
-- =========================

function ENT:FinishStage()
    local ply = self.HackPlayer
    if not IsValid(ply) then
        self:ResetHackState()
        return
    end

    self.HackStage    = self.HackStage + 1
    self.HackProgress = 0
    self.HackSequence = GenerateSequence(self)

    -- включаем 3D2D загрузку между стадиями
    local loadDur = 1.5
    self:SetNWBool ("SW_HackLoading3D", true)
    self:SetNWFloat("SW_HackLoadStart3D", CurTime())
    self:SetNWFloat("SW_HackLoadDur3D", loadDur)

    -- сразу подготавливаем последовательность следующей стадии
    self:SetNWString("SW_HackSeq",  SequenceToString(self.HackSequence))
    self:SetNWInt   ("SW_HackProg", 0)

    net.Start("SW_Tower_HackResult")
        net.WriteInt(3, 8)           -- статус "новый этап"
        net.WriteInt(self.HackStage, 8)
        net.WriteTable(self.HackSequence)
    net.Send(ply)
end

function ENT:FinishHackSuccess()
    local ply = self.HackPlayer
    if not IsValid(ply) then
        self:ResetHackState()
        return
    end

    self.Hacked = true
    self:SetNWBool   ("SW_Hacked",   true)
    self:SetNWString ("SW_HackSeq",  "")
    self:SetNWInt    ("SW_HackProg", 0)

    -- 3D2D: выключаем загрузку
    self:SetNWBool ("SW_HackLoading3D", false)
    self:SetNWFloat("SW_HackLoadStart3D", 0)
    self:SetNWFloat("SW_HackLoadDur3D", 0)


    local tower = self:GetLinkedTower()
    if IsValid(tower) and tower.OnHackComplete then
        tower:OnHackComplete(ply)
    end

    net.Start("SW_Tower_HackResult")
        net.WriteInt(1, 8)           -- статус "финальный успех"
        net.WriteInt(self.HackProgress, 8)
    net.Send(ply)

    self:ResetHackState()
end

-- =========================
-- NET: INPUT
-- =========================

net.Receive("SW_Tower_HackInput", function(_, ply)
    local ent = net.ReadEntity()
    local dir = net.ReadString()

    if not IsValid(ent) or ent:GetClass() ~= "sw_network_tower_console" then return end
    if ent.Hacked then return end
    if not ent.HackInProgress or ent.HackPlayer ~= ply then return end
    if not ent.HackSequence then return end

    local index    = ent.HackProgress + 1
    local expected = ent.HackSequence[index]
    if not expected then return end

    if dir == expected then
        ent.HackProgress = ent.HackProgress + 1
        ent:SetNWInt("SW_HackProg", ent.HackProgress)

        net.Start("SW_Tower_HackResult")
            net.WriteInt(0, 8)                   -- статус "прогресс"
            net.WriteInt(ent.HackProgress, 8)
        net.Send(ply)

        if ent.HackProgress >= #ent.HackSequence then
            if ent.HackStage < ent.MaxStages then
                ent:FinishStage()
            else
                ent:FinishHackSuccess()
            end
        end
    else
        net.Start("SW_Tower_HackResult")
            net.WriteInt(2, 8)                   -- статус "ошибка"
            net.WriteInt(index, 8)               -- индекс ошибочной стрелки
        net.Send(ply)

        ent.HackProgress = 0
        ent:SetNWInt("SW_HackProg", 0)
    end
end)

net.Receive("SW_Tower_HackCancel", function(_, ply)
    local ent = net.ReadEntity()
    if not IsValid(ent) or ent:GetClass() ~= "sw_network_tower_console" then return end
    if ent.Hacked then return end
    if not ent.HackInProgress or ent.HackPlayer ~= ply then return end

    ent:ResetHackState()
    SendHoloState(ent, false)
end)

-- =========================
-- CONCOMMANDS
-- =========================

concommand.Add("sw_console_spawn", function(ply, cmd, args)
    if not IsValid(ply) or not ply:IsAdmin() then return end

    local tr = ply:GetEyeTrace()
    if not tr.Hit then return end

    local ent = ents.Create("sw_network_tower_console")
    if not IsValid(ent) then return end

    ent:SetPos(tr.HitPos + tr.HitNormal * 2)
    local ang = ply:EyeAngles()
    ang.p = 0; ang.r = 0
    ent:SetAngles(ang)
    ent:Spawn()
    ent:Activate()
end)

concommand.Add("sw_console_remove_all", function(ply, cmd, args)
    if not IsValid(ply) or not ply:IsAdmin() then return end
    for _, ent in ipairs(ents.FindByClass("sw_network_tower_console")) do
        ent:Remove()
    end
end)

concommand.Add("sw_console_reset_all", function(ply, cmd, args)
    if not IsValid(ply) or not ply:IsAdmin() then return end
    for _, ent in ipairs(ents.FindByClass("sw_network_tower_console")) do
        ent.Hacked = false

        ent:ResetHackState()
        ent:SetNWBool("SW_Hacked", false)

        SendHoloState(ent, false)
    end
end)


concommand.Add("sw_console_list", function(ply, cmd, args)
    if IsValid(ply) and not ply:IsAdmin() then return end

    print("[SW_CONSOLE] ---- MINICONSOLES ----")
    for _, ent in ipairs(ents.FindByClass("sw_network_tower_console")) do
        print(string.format("[SW_CONSOLE] id=%d | pos=%s | hacked=%s | inProgress=%s",
            ent:EntIndex(),
            tostring(ent:GetPos()),
            tostring(ent.Hacked or false),
            tostring(ent.HackInProgress or false)))
    end
end)


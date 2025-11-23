AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

util.AddNetworkString("SW_TCon_StartHack")
util.AddNetworkString("SW_TCon_Input")
util.AddNetworkString("SW_TCon_Result")
util.AddNetworkString("SW_TCon_Cancel")
util.AddNetworkString("SW_TCon_HoloState")

local DIRS = {"L","R","U","D"}

local function GenerateSequence()
    local len = math.random(5, 10)
    local seq = {}
    for i = 1, len do
        seq[i] = DIRS[math.random(#DIRS)]
    end
    return seq
end

-- превращаем таблицу стрелок в строку "LRUD"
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
    net.Start("SW_TCon_HoloState")
        net.WriteEntity(ent)
        net.WriteBool(state)
    net.Broadcast()
end

-- =========================
-- ИНИЦИАЛИЗАЦИЯ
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
    self.HackProgress   = 0
    self.HackSequence   = nil

    self.TimerDuration  = 120
    self.TimerEnd       = 0
    self.TimerActive    = false

    self.Hacked         = false

    -- сетевые флаги, чтобы ВСЕ видели одно и то же
    self:SetNWBool("SW_TCon_Hacked",    false)
    self:SetNWBool("SW_TimerActive",    false)
    self:SetNWBool("SW_TimerFinished",  false)
    self:SetNWInt ("SW_TimerRemain",    0)
    self:SetNWString("SW_THackSeq",     "")
    self:SetNWInt   ("SW_THackProg",    0)
end

function ENT:SpawnFunction(ply, tr, ClassName)
    if not tr.Hit then return end

    local spawnPos = tr.HitPos + tr.HitNormal * 2
    local ent      = ents.Create(ClassName or "sw_miniconsole_timer")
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
-- СОСТОЯНИЕ ВЗЛОМА
-- =========================

function ENT:ResetHackState()
    self.HackInProgress = false
    self.HackPlayer     = nil
    self.HackProgress   = 0
    self.HackSequence   = nil

    self:SetNWString("SW_THackSeq",  "")
    self:SetNWInt   ("SW_THackProg", 0)
end

function ENT:BeginHack(ply)
    if self.Hacked then return end

    self.HackInProgress = true
    self.HackPlayer     = ply
    self.HackProgress   = 0
    self.HackSequence   = GenerateSequence()

    -- рассылаем 3d2d-данные всем
    self:SetNWString("SW_THackSeq",  SequenceToString(self.HackSequence))
    self:SetNWInt   ("SW_THackProg", 0)

    SendHoloState(self, true)

    -- а это – чисто для ДЕРМЫ у конкретного игрока
    net.Start("SW_TCon_StartHack")
        net.WriteEntity(self)
        net.WriteTable(self.HackSequence)
    net.Send(ply)
end

-- =========================
-- ИСПОЛЬЗОВАНИЕ
-- =========================

function ENT:Use(activator, caller)
    local ply = activator
    if not IsValid(ply) or not ply:IsPlayer() then return end

    if self.Hacked then
        if ply.ChatPrint then ply:ChatPrint("Эта консоль уже отработала.") end
        return
    end

    if not IsPlayerInFront(self, ply) then return end

    if self.HackInProgress and self.HackPlayer ~= ply then
        if ply.ChatPrint then ply:ChatPrint("Консоль уже активирована другим игроком.") end
        return
    end

    if not self.HackInProgress and not self.TimerActive then
        self:BeginHack(ply)
    end
end

-- =========================
-- ТАЙМЕР
-- =========================

function ENT:StartTimer()
    self.TimerActive    = true
    self.TimerEnd       = CurTime() + self.TimerDuration
    self.HackInProgress = false
    self.HackSequence   = nil

    -- очищаем стрелки на 3d2d, включаем таймер
    self:SetNWString("SW_THackSeq",  "")
    self:SetNWInt   ("SW_THackProg", 0)

    self:SetNWBool("SW_TimerActive",   true)
    self:SetNWBool("SW_TimerFinished", false)
    self:SetNWInt ("SW_TimerRemain",   self.TimerDuration)

    local ply = self.HackPlayer
    if IsValid(ply) then
        net.Start("SW_TCon_Result")
            net.WriteInt(3, 8) -- клиент закроет дерму
            net.WriteInt(0, 8)
        net.Send(ply)
    end
end

function ENT:FinishTimer()
    self.TimerActive = false
    self.Hacked      = true

    self:SetNWBool("SW_TimerActive",   false)
    self:SetNWBool("SW_TCon_Hacked",   true)
    self:SetNWBool("SW_TimerFinished", true)
    self:SetNWInt ("SW_TimerRemain",   0)
end

function ENT:Think()
    if self.TimerActive and not self.Hacked then
        local remain = math.max(0, math.ceil(self.TimerEnd - CurTime()))
        self:SetNWInt("SW_TimerRemain", remain)
        if remain <= 0 then
            self:FinishTimer()
        end
        self:NextThink(CurTime() + 0.25)
        return true
    end
end

-- =========================
-- NET: ВВОД СТРЕЛОК
-- =========================

net.Receive("SW_TCon_Input", function(_, ply)
    local ent = net.ReadEntity()
    local dir = net.ReadString()

    if not IsValid(ent) or ent:GetClass() ~= "sw_miniconsole_timer" then return end
    if ent.Hacked then return end
    if not ent.HackInProgress or ent.HackPlayer ~= ply then return end
    if not ent.HackSequence then return end

    local index    = ent.HackProgress + 1
    local expected = ent.HackSequence[index]
    if not expected then return end

    if dir == expected then
        ent.HackProgress = ent.HackProgress + 1
        ent:SetNWInt("SW_THackProg", ent.HackProgress)

        net.Start("SW_TCon_Result")
            net.WriteInt(0, 8)            -- status 0 = прогресс
            net.WriteInt(ent.HackProgress, 8)
        net.Send(ply)

        if ent.HackProgress >= #ent.HackSequence then
            ent:StartTimer()
        end
    else
        net.Start("SW_TCon_Result")
            net.WriteInt(2, 8)            -- status 2 = ошибка
            net.WriteInt(index, 8)        -- какой индекс ошибочный
        net.Send(ply)

        ent.HackProgress = 0
        ent:SetNWInt("SW_THackProg", 0)
    end
end)

net.Receive("SW_TCon_Cancel", function(_, ply)
    local ent = net.ReadEntity()
    if not IsValid(ent) or ent:GetClass() ~= "sw_miniconsole_timer" then return end
    if ent.Hacked then return end
    if not ent.HackInProgress or ent.HackPlayer ~= ply then return end

    ent:ResetHackState()
    SendHoloState(ent, false)
end)

-- =========================
-- КОНСОЛЬНЫЕ КОМАНДЫ
-- =========================

concommand.Add("sw_console2_spawn", function(ply, cmd, args)
    if not IsValid(ply) or not ply:IsAdmin() then return end

    local tr = ply:GetEyeTrace()
    if not tr.Hit then return end

    local ent = ents.Create("sw_miniconsole_timer")
    if not IsValid(ent) then return end

    ent:SetPos(tr.HitPos + tr.HitNormal * 2)
    local ang = ply:EyeAngles()
    ang.p = 0; ang.r = 0
    ent:SetAngles(ang)
    ent:Spawn()
    ent:Activate()
end)

concommand.Add("sw_console2_remove_all", function(ply, cmd, args)
    if not IsValid(ply) or not ply:IsAdmin() then return end
    for _, ent in ipairs(ents.FindByClass("sw_miniconsole_timer")) do
        ent:Remove()
    end
end)

concommand.Add("sw_console2_reset_all", function(ply, cmd, args)
    if not IsValid(ply) or not ply:IsAdmin() then return end
    for _, ent in ipairs(ents.FindByClass("sw_miniconsole_timer")) do
        ent.Hacked      = false
        ent.TimerActive = false

        ent.HackInProgress = false
        ent.HackPlayer     = nil
        ent.HackProgress   = 0
        ent.HackSequence   = nil

        ent:SetNWBool("SW_TCon_Hacked",    false)
        ent:SetNWBool("SW_TimerActive",    false)
        ent:SetNWBool("SW_TimerFinished",  false)
        ent:SetNWInt ("SW_TimerRemain",    0)
        ent:SetNWString("SW_THackSeq",     "")
        ent:SetNWInt   ("SW_THackProg",    0)

        SendHoloState(ent, false)
    end
end)

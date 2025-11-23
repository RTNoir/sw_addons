AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

util.AddNetworkString("SW_Obj_OpenEditor")
util.AddNetworkString("SW_Obj_Add")
util.AddNetworkString("SW_Obj_UpdateState")
util.AddNetworkString("SW_Obj_Sync")
util.AddNetworkString("SW_Obj_RequestSync")

local SW_Objectives    = {}
local SW_Obj_NextID    = 1
local SW_Obj_NextOrder = 1

local STATE_ACTIVE   = 0
local STATE_DONE     = 1
local STATE_FAILED   = 2

local function BroadcastObjectives(toPly)
    net.Start("SW_Obj_Sync")
        net.WriteUInt(table.Count(SW_Objectives), 8)
        for id, obj in pairs(SW_Objectives) do
            net.WriteUInt(id, 16)
            net.WriteString(obj.title or "")
            net.WriteString(obj.desc or "")
            net.WriteString(obj.icon or "")
            net.WriteUInt(obj.state or STATE_ACTIVE, 2)
            net.WriteUInt(obj.order or 1, 16)
        end
    if IsValid(toPly) then
        net.Send(toPly)
    else
        net.Broadcast()
    end
end

hook.Add("PlayerInitialSpawn","SW_Obj_SyncOnJoin", function(ply)
    BroadcastObjectives(ply)
end)

net.Receive("SW_Obj_RequestSync", function(_, ply)
    BroadcastObjectives(ply)
end)

function ENT:Initialize()
    self:SetModel("models/ace/sw/rh/cgi_console_05.mdl")

    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    local phys = self:GetPhysicsObject()
    if IsValid(phys) then phys:Wake() end

    self:SetUseType(SIMPLE_USE)
end

function ENT:SpawnFunction(ply, tr, ClassName)
    if not tr.Hit then return end

    local spawnPos = tr.HitPos + tr.HitNormal * 2
    local ent      = ents.Create(ClassName or "sw_objective_console")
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

local function IsPlayerInFront(ent, ply)
    local dirToPlayer = (ply:GetPos() - ent:GetPos()):GetNormalized()
    local forward     = ent:GetForward()
    local dot         = forward:Dot(dirToPlayer)
    return dot > 0.5
end

function ENT:Use(activator, caller)
    local ply = activator
    if not IsValid(ply) or not ply:IsPlayer() then return end
    if not ply:IsAdmin() then return end
    if not IsPlayerInFront(self, ply) then return end

    net.Start("SW_Obj_OpenEditor")
        net.WriteEntity(self)
    net.Send(ply)
end

net.Receive("SW_Obj_Add", function(_, ply)
    if not IsValid(ply) or not ply:IsAdmin() then return end

    local title = string.sub(net.ReadString() or "", 1, 64)
    local desc  = string.sub(net.ReadString() or "", 1, 256)
    local icon  = string.sub(net.ReadString() or "", 1, 128)

    if title == "" then return end

    local id = SW_Obj_NextID
    SW_Obj_NextID = SW_Obj_NextID + 1

        local squad_id = 0
    if SW_SHARED and SW_SHARED.GetPlayerSquad then
        squad_id = SW_SHARED.GetPlayerSquad(ply)
    elseif IsValid(ply) and ply.GetNWInt then
        squad_id = ply:GetNWInt("SW_SquadID", 0)
    end

    local obj = {
        title = title,
        desc  = desc,
        icon  = icon,
        state = STATE_ACTIVE,
        order = SW_Obj_NextOrder,
        squad_id = squad_id
    }
    SW_Obj_NextOrder = SW_Obj_NextOrder + 1

    SW_Objectives[id] = obj
    BroadcastObjectives()
end)

net.Receive("SW_Obj_UpdateState", function(_, ply)
    if not IsValid(ply) or not ply:IsAdmin() then return end

    local id    = net.ReadUInt(16)
    local state = net.ReadUInt(3)

    local obj = SW_Objectives[id]
    if not obj then return end

    if state == 3 then
        SW_Objectives[id] = nil
    else
        if state ~= STATE_ACTIVE
        and state ~= STATE_DONE
        and state ~= STATE_FAILED then return end
        obj.state = state
    end

    BroadcastObjectives()
end)

-- entity spawn / clear

concommand.Add("sw_obj_console_spawn", function(ply, cmd, args)
    if not IsValid(ply) or not ply:IsAdmin() then return end

    local tr = ply:GetEyeTrace()
    if not tr.Hit then return end

    local ent = ents.Create("sw_objective_console")
    if not IsValid(ent) then return end

    ent:SetPos(tr.HitPos + tr.HitNormal * 2)
    local ang = ply:EyeAngles()
    ang.p = 0; ang.r = 0
    ent:SetAngles(ang)
    ent:Spawn()
    ent:Activate()
end)

concommand.Add("sw_obj_console_clear_all", function(ply, cmd, args)
    if not IsValid(ply) or not ply:IsAdmin() then return end
    SW_Objectives    = {}
    SW_Obj_NextID    = 1
    SW_Obj_NextOrder = 1
    BroadcastObjectives()
end)

-- global console helpers

concommand.Add("sw_obj_add_cmd", function(ply, cmd, args)
    if not IsValid(ply) or not ply:IsAdmin() then return end
    local txt = table.concat(args or {}, " ")
    if txt == "" then return end

    local parts = string.Explode("|", txt)
    local title = string.Trim(parts[1] or "")
    local desc  = string.Trim(parts[2] or "")
    local icon  = string.Trim(parts[3] or "")

    if title == "" then return end

    local id = SW_Obj_NextID
    SW_Obj_NextID = SW_Obj_NextID + 1

        local squad_id = 0
    if SW_SHARED and SW_SHARED.GetPlayerSquad then
        squad_id = SW_SHARED.GetPlayerSquad(ply)
    elseif IsValid(ply) and ply.GetNWInt then
        squad_id = ply:GetNWInt("SW_SquadID", 0)
    end

    local obj = {
        title = string.sub(title, 1, 64),
        desc  = string.sub(desc,  1, 256),
        icon  = string.sub(icon,  1, 128),
        state = STATE_ACTIVE,
        order = SW_Obj_NextOrder,
        squad_id = squad_id
    }
    SW_Obj_NextOrder = SW_Obj_NextOrder + 1

    SW_Objectives[id] = obj
    BroadcastObjectives()
end)

concommand.Add("sw_obj_setstate", function(ply, cmd, args)
    if not IsValid(ply) or not ply:IsAdmin() then return end
    local id = tonumber(args[0] or args[1] or "")
    local st = tostring(args[1] or args[2] or ""):lower()
    if not id or not st then return end

    local state
    if st == "active" or st == "0" then
        state = STATE_ACTIVE
    elseif st == "done" or st == "1" or st == "complete" then
        state = STATE_DONE
    elseif st == "fail" or st == "2" or st == "failed" then
        state = STATE_FAILED
    elseif st == "remove" or st == "3" or st == "delete" then
        state = 3
    end
    if not state then return end

    local obj = SW_Objectives[id]
    if not obj then return end

    if state == 3 then
        SW_Objectives[id] = nil
    else
        obj.state = state
    end
    BroadcastObjectives()
end)

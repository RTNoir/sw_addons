AddCSLuaFile()
include("shared.lua")

ENT.Model = "models/ace/sw/rh/cgi_console_04.mdl"
ENT.UseCooldown = 1

util.AddNetworkString("SW_OC_OpenConsole")
util.AddNetworkString("SW_OC_HackFinished")

function ENT:Initialize()
    self:SetModel(self.Model)
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)

    local phys = self:GetPhysicsObject()
    if IsValid(phys) then
        phys:Wake()
        phys:EnableMotion(false)
    end
end

-- на будущее: можно сделать привязку к ближайшей орбитальной пушке
function ENT:GetLinkedCannon()
    local best, bestDist = nil, math.huge
    for _, ent in ipairs(ents.FindByClass("orbital_cannon")) do
        local d = ent:GetPos():DistToSqr(self:GetPos())
        if d < bestDist then
            bestDist = d
            best = ent
        end
    end
    return best
end

function ENT:Use(activator, caller)
    if not IsValid(activator) or not activator:IsPlayer() then return end
    if (self._nextUse or 0) > CurTime() then return end
    self._nextUse = CurTime() + self.UseCooldown

    local cannon = self:GetLinkedCannon() or NULL

    net.Start("SW_OC_OpenConsole")
        net.WriteEntity(self)
        net.WriteEntity(cannon)
    net.Send(activator)
end

-- клиент закончил мини-игру (успех)
net.Receive("SW_OC_HackFinished", function(len, ply)
    local console = net.ReadEntity()
    local cannon  = net.ReadEntity()

    if not IsValid(ply) or not IsValid(console) then return end
    if ply:GetPos():DistToSqr(console:GetPos()) > (300^2) then return end

    -- TODO: здесь можно привязать реальную логику орбитальной пушки:
    -- если IsValid(cannon) then cannon:OnConsoleHackComplete(ply, console) end

    if IsValid(cannon) and cannon.OnConsoleHackComplete then
        cannon:OnConsoleHackComplete(ply, console)
    end
end)

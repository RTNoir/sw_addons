AddCSLuaFile()

ENT.Type      = "anim"
ENT.Base      = "base_anim"
ENT.PrintName = "Lidar tower Console"
ENT.Author    = "[RT] Noir"
ENT.Category  = "[RT] Star Wars Consoles"
ENT.Spawnable = true
ENT.RenderGroup = RENDERGROUP_TRANSLUCENT

ENT.ArrowSymbols = {
    L = "←",
    R = "→",
    U = "↑",
    D = "↓"
}

function ENT:SetupDataTables()
    self:NetworkVar("Entity",0,"LinkedTower")
    self:NetworkVar("Bool",0,"Active")
    self:NetworkVar("Int",0,"SeqLength")
end

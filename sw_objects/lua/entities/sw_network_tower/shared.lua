AddCSLuaFile()

ENT.Type      = "anim"
ENT.Base      = "base_anim"
ENT.PrintName = "Lidar tower"
ENT.Author    = "[RT] Noir"
ENT.Category  = "[RT] Star Wars Objectives"
ENT.Spawnable = true

SW_TOWER_OFFLINE  = 0
SW_TOWER_HACKED   = 1
SW_TOWER_ONLINE   = 2

function ENT:SetupDataTables()
    self:NetworkVar("Int",   0, "TowerState")
    self:NetworkVar("Int",   1, "ObjectiveID") -- ID цели, к которой привязана эта башня (для прогресса)
    self:NetworkVar("Float", 0, "CaptureProgress")
    self:NetworkVar("Float", 1, "LastCaptureChange")
end
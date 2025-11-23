AddCSLuaFile()

ENT.Type      = "anim"
ENT.Base      = "base_anim"
ENT.PrintName = "Squad Console"
ENT.Author    = "[RT] Noir"
ENT.Category  = "[RT] Star Wars Consoles"
ENT.Spawnable = true

function ENT:Initialize()
    if SERVER then
        self:SetModel("models/ace/sw/rh/cgi_hackconsole_02.mdl")
        self:PhysicsInit(SOLID_VPHYSICS)
        self:SetMoveType(MOVETYPE_VPHYSICS)
        self:SetSolid(SOLID_VPHYSICS)

        local phys = self:GetPhysicsObject()
        if IsValid(phys) then
            phys:Wake()
        end
        self:SetUseType(SIMPLE_USE)
    end
end

function ENT:Use(activator, caller)
    if not IsValid(activator) or not activator:IsPlayer() then return end

    net.Start("SW_Squad_OpenCreateMenu")
    net.Send(activator)
end

if CLIENT then
    net.Receive("SW_Squad_OpenCreateMenu", function()
        local frame = vgui.Create("DFrame")
        frame:SetTitle("Создание отряда")
        frame:SetSize(360, 130)
        frame:Center()
        frame:MakePopup()

        local entry = vgui.Create("DTextEntry", frame)
        entry:Dock(TOP)
        entry:DockMargin(8, 8, 8, 4)
        entry:SetPlaceholderText("Название отряда (до 32 символов)")

        local btn = vgui.Create("DButton", frame)
        btn:Dock(TOP)
        btn:DockMargin(8, 4, 8, 8)
        btn:SetText("Создать")

        btn.DoClick = function()
            local name = string.Trim(entry:GetValue() or "")
            net.Start("SW_Squad_RequestCreate")
                net.WriteString(name)
            net.SendToServer()
            frame:Close()
        end
    end)
end

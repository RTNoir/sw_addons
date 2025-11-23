include("shared.lua")

surface.CreateFont("SW_TowerTitle",{font="Roboto",size=36,weight=600})
surface.CreateFont("SW_TowerSmall",{font="Roboto",size=20,weight=400})

function ENT:Draw()
    self:DrawModel()
    -- 3D2D экран наверху башни отключён, чтобы логика переехала в консоль.
    -- Если когда-нибудь захочешь вернуть старый экран — сюда можно снова
    -- повесить вызов отрисовки.
end

function ENT:Draw3D2DStatus()
    -- Пусто: экран на башне больше не рисуется.
end

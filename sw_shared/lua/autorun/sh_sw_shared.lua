SW_SHARED = SW_SHARED or {}
SW_SQUADS = SW_SQUADS or {}

-- Конфиг коммуникаций / пингов отряда
SW_SQUADS.Comms = SW_SQUADS.Comms or {
    NEED_MEDIC = {
        chatMsg     = "%PLAYER% нуждается в медицинской помощи!",
        overheadMsg = "НУЖНО ЛЕЧЕНИЕ",
        color       = Color(255, 80, 80),
        time        = 8,
    },
    LOOK_HERE = {
        chatMsg     = "%PLAYER% помечает сектор.",
        overheadMsg = "СМОТРЕТЬ СЮДА",
        color       = Color(0, 220, 255),
        time        = 5,
    },
    NEED_SUPPORT = {
        chatMsg     = "%PLAYER% запрашивает поддержку!",
        overheadMsg = "НУЖНА ПОДДЕРЖКА",
        color       = Color(255, 120, 255),
        time        = 6,
    },
    PING_NORMAL = {
        chatMsg     = "%PLAYER% поставил метку.",
        overheadMsg = "",
        color       = Color(255, 255, 255),
        time        = 6,
    },
    PING_ENEMY = {
        chatMsg     = "%PLAYER% отметил противника!",
        overheadMsg = "ВРАГ",
        color       = Color(255, 80, 80),
        time        = 6,
    },
    ORDER_ATTACK = {
        chatMsg     = "%PLAYER% отдаёт приказ: АТАКОВАТЬ!",
        overheadMsg = "АТАКОВАТЬ!",
        color       = Color(255, 210, 90),
        time        = 6,
    },
    ORDER_RETREAT = {
        chatMsg     = "%PLAYER% отдаёт приказ: ОТСТУПЛЕНИЕ!",
        overheadMsg = "ОТСТУПЛЕНИЕ!",
        color       = Color(255, 210, 90),
        time        = 6,
    },
    ORDER_HOLD = {
        chatMsg     = "%PLAYER% отдаёт приказ: ДЕРЖАТЬ ПОЗИЦИЮ!",
        overheadMsg = "ДЕРЖАТЬ ПОЗИЦИЮ",
        color       = Color(255, 210, 90),
        time        = 6,
    },
}

if SERVER then
    -- Серверная версия: ищем отряд по SteamID64 игрока в таблице SW_Squads
    function SW_SHARED.GetPlayerSquad(ply)
        if not IsValid(ply) then return 0 end
        if not SW_Squads then return 0 end

        local sid64 = ply:SteamID64()
        if not sid64 then return 0 end

        for id, sq in pairs(SW_Squads) do
            if istable(sq.members) and sq.members[sid64] then
                return id
            end
        end

        return 0
    end
else
    -- Клиентская версия: HUD и другие системы берут ID из глобальной переменной,
    -- которую обновляет cl_sw_squads_menu.lua
    function SW_SHARED.GetPlayerSquad(ply)
        if not IsValid(ply) then return 0 end

        local myID = rawget(_G, "SW_ClPlayerSquadID")
        if not myID or myID == 0 then
            return 0
        end

        return myID
    end
end

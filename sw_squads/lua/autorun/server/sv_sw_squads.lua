util.AddNetworkString("SW_Squad_Sync")
util.AddNetworkString("SW_Squad_Clear")
util.AddNetworkString("SW_Squad_Invite")
util.AddNetworkString("SW_Squad_InviteResponse")
util.AddNetworkString("SW_Squad_Comm")
util.AddNetworkString("SW_Squad_CommBroadcast")
util.AddNetworkString("SW_Squad_OpenCreateMenu")
util.AddNetworkString("SW_Squad_RequestCreate")

SW_Squads        = SW_Squads or {}
SW_Squads_NextID = SW_Squads_NextID or 1
SW_SquadInvites  = SW_SquadInvites or {}

local function findPlayerByNameFragment(fragment)
    if not fragment or fragment == "" then return nil end
    fragment = string.lower(fragment)

    for _, ply in ipairs(player.GetAll()) do
        local nick = string.lower(ply:Nick() or "")
        if string.find(nick, fragment, 1, true) then
            return ply
        end
    end

    return nil
end

local function sync(id)
    local sq = SW_Squads[id]
    if not sq then return end
    if not istable(sq.members) then return end

    for sid64, _ in pairs(sq.members) do
        for _, ply in ipairs(player.GetAll()) do
            if IsValid(ply) and ply:SteamID64() == sid64 then
                net.Start("SW_Squad_Sync")
                    net.WriteUInt(id, 8)
                    net.WriteTable(sq)
                net.Send(ply)
                break
            end
        end
    end
end

local function clearForPlayer(ply)
    if not IsValid(ply) then return end
    net.Start("SW_Squad_Clear")
    net.Send(ply)
end

local function getSquadIdOf(ply)
    if not IsValid(ply) then return 0 end
    if not SW_SHARED or not SW_SHARED.GetPlayerSquad then return 0 end
    return SW_SHARED.GetPlayerSquad(ply) or 0
end

local function removePlayerFromSquad(ply)
    local sid64 = IsValid(ply) and ply:SteamID64() or nil
    if not sid64 then return end

    for id, sq in pairs(SW_Squads) do
        if sq.members and sq.members[sid64] then
            sq.members[sid64] = nil
            sq.indexes = sq.indexes or {}
            sq.indexes[sid64] = nil

            -- если лидер вышел — передаём лидерство первому оставшемуся, либо удаляем отряд
            if sq.leader == sid64 then
                local newLeaderSid64
                for msid, _ in pairs(sq.members) do
                    newLeaderSid64 = msid
                    break
                end

                if newLeaderSid64 then
                    sq.leader = newLeaderSid64
                else
                    SW_Squads[id] = nil
                end
            end

            sync(id)
            break
        end
    end
end

local function createSquadForPlayer(ply, customName)
    if not IsValid(ply) then return nil end

    -- выкидываем игрока из предыдущего отряда, если нужно
    removePlayerFromSquad(ply)

    local sid64 = ply:SteamID64()
    if not sid64 then return end

    local name = customName
    if not name or name == "" then
        name = ply:Nick() .. "'s squad"
    end
    if #name > 32 then
        name = string.sub(name, 1, 32)
    end

    local id = SW_Squads_NextID
    SW_Squads_NextID = SW_Squads_NextID + 1

    local sq = {
        id      = id,
        name    = name,
        leader  = sid64,
        members = {},
        indexes = {},
    }

    sq.members[sid64] = { role = "leader" }
    sq.indexes[sid64] = 1

    SW_Squads[id] = sq

    sync(id)

    if ply.ChatPrint then
        ply:ChatPrint("[SW] Отряд \"" .. name .. "\" создан. Ты — лидер.")
    end

    return id
end

local function addPlayerToSquad(ply, id)
    if not IsValid(ply) then return end
    local sq = SW_Squads[id]
    if not sq then return end

    local sid64 = ply:SteamID64()
    if not sid64 then return end

    -- выкинем из предыдущего отряда
    removePlayerFromSquad(ply)

    sq.members = sq.members or {}
    sq.indexes = sq.indexes or {}

    if sq.members[sid64] then return end

    local idx = table.Count(sq.members) + 1
    sq.members[sid64] = { role = "member" }
    sq.indexes[sid64] = idx

    sync(id)

    if ply.ChatPrint then
        ply:ChatPrint("[SW] Ты вступил в отряд \"" .. (sq.name or ("#" .. id)) .. "\".")
    end
end

local function isLeader(ply, id)
    local sq = SW_Squads[id]
    if not sq then return false end
    local sid64 = ply:SteamID64()
    if not sid64 then return false end
    return sq.leader == sid64
end

local function inviteFromLeader(leader, targetName)
    if not IsValid(leader) then return end

    local squadId = getSquadIdOf(leader)
    if squadId == 0 then
        leader:ChatPrint("[SW] У тебя нет отряда. Используй !createsquad или терминал.")
        return
    end

    if not isLeader(leader, squadId) then
        leader:ChatPrint("[SW] Только лидер отряда может приглашать игроков.")
        return
    end

    local target = findPlayerByNameFragment(targetName)
    if not IsValid(target) then
        leader:ChatPrint("[SW] Игрок \"" .. targetName .. "\" не найден.")
        return
    end

    if getSquadIdOf(target) ~= 0 then
        leader:ChatPrint("[SW] Этот игрок уже состоит в отряде.")
        return
    end

    local targetSid64 = target:SteamID64()
    if not targetSid64 then return end

    SW_SquadInvites[targetSid64] = {
        squadId = squadId,
        from    = leader:SteamID64(),
        time    = CurTime(),
        expires = CurTime() + 60,
    }

    local sq = SW_Squads[squadId]

    net.Start("SW_Squad_Invite")
        net.WriteUInt(squadId, 8)
        net.WriteString(leader:Nick() or "Лидер")
        net.WriteString(sq and sq.name or ("Squad #" .. squadId))
    net.Send(target)

    leader:ChatPrint("[SW] Приглашение отправлено игроку " .. target:Nick() .. ".")
end

net.Receive("SW_Squad_InviteResponse", function(len, ply)
    if not IsValid(ply) then return end

    local accepted = net.ReadBool()
    local squadId  = net.ReadUInt(8)

    local sid64 = ply:SteamID64()
    if not sid64 then return end

    local inv = SW_SquadInvites[sid64]
    if not inv then
        ply:ChatPrint("[SW] Приглашение не найдено или устарело.")
        return
    end

    if inv.squadId ~= squadId then
        ply:ChatPrint("[SW] Это приглашение уже недействительно.")
        return
    end

    if inv.expires < CurTime() then
        SW_SquadInvites[sid64] = nil
        ply:ChatPrint("[SW] Приглашение истекло.")
        return
    end

    local squad = SW_Squads[squadId]
    if not squad then
        SW_SquadInvites[sid64] = nil
        ply:ChatPrint("[SW] Отряд уже распущен.")
        return
    end

    local leaderPly
    if squad.leader then
        for _, p in ipairs(player.GetAll()) do
            if IsValid(p) and p:SteamID64() == squad.leader then
                leaderPly = p
                break
            end
        end
    end

    if not accepted then
        SW_SquadInvites[sid64] = nil
        ply:ChatPrint("[SW] Ты отклонил приглашение в отряд \"" .. (squad.name or ("#" .. squadId)) .. "\".")
        if IsValid(leaderPly) then
            leaderPly:ChatPrint("[SW] " .. ply:Nick() .. " отклонил приглашение в отряд.")
        end
        return
    end

    SW_SquadInvites[sid64] = nil
    addPlayerToSquad(ply, squadId)

    if IsValid(leaderPly) then
        leaderPly:ChatPrint("[SW] " .. ply:Nick() .. " вступил в отряд.")
    end
end)

-- Обработка коммуникаций / пингов
net.Receive("SW_Squad_Comm", function(len, ply)
    if not IsValid(ply) then return end

    local commKey = net.ReadString()
    local pos     = net.ReadVector()

    local squadId = getSquadIdOf(ply)
    if squadId == 0 then return end

    local cfgTbl = SW_SQUADS and SW_SQUADS.Comms
    local cfg = cfgTbl and cfgTbl[commKey]
    if not cfg then return end

    local sq = SW_Squads[squadId]
    if not sq or not istable(sq.members) then return end

    for sid64, _ in pairs(sq.members) do
        for _, target in ipairs(player.GetAll()) do
            if IsValid(target) and target:SteamID64() == sid64 then
                net.Start("SW_Squad_CommBroadcast")
                    net.WriteString(commKey)
                    net.WriteVector(pos)
                    net.WriteEntity(ply)
                net.Send(target)
                break
            end
        end
    end
end)

-- Создание отряда по запросу от терминала
net.Receive("SW_Squad_RequestCreate", function(len, ply)
    if not IsValid(ply) then return end
    local name = net.ReadString() or ""
    name = string.Trim(name)
    if #name > 32 then
        name = string.sub(name, 1, 32)
    end
    createSquadForPlayer(ply, name)
end)

hook.Add("PlayerDisconnected", "SW_Squad_PlayerDisconnect", function(ply)
    clearForPlayer(ply)
    removePlayerFromSquad(ply)
end)

-- Команды чата
hook.Add("PlayerSay", "SW_Squads_ChatCommands", function(ply, text)
    local msg   = string.Trim(text or "")
    local lower = string.lower(msg)

    if string.sub(lower, 1, 3) == "!sq" or string.sub(lower, 1, 12) == "!createsquad" then
        -- берём всё после первой "команды" как имя отряда
        local _, _, cmd, rest = string.find(msg, "^(%S+)%s*(.*)$")
        rest = rest or ""
        rest = string.Trim(rest)
        if #rest > 32 then
            rest = string.sub(rest, 1, 32)
        end
        createSquadForPlayer(ply, rest)
        return ""
    end

    if string.sub(lower, 1, 12) == "!invitesquad" then
        local arg = string.Trim(string.sub(msg, 13) or "")
        if arg == "" then
            ply:ChatPrint("[SW] Использование: !invitesquad <ник / часть ника>")
        else
            inviteFromLeader(ply, arg)
        end
        return ""
    end

    if lower == "!squads" then
        if table.IsEmpty(SW_Squads) then
            ply:ChatPrint("[SW] Отрядов пока нет.")
            return ""
        end

        ply:ChatPrint("[SW] Список отрядов:")
        for id, sq in pairs(SW_Squads) do
            local count = sq.members and table.Count(sq.members) or 0
            local name  = sq.name or ("Squad #" .. id)
            ply:ChatPrint(string.format(" - #%d: %s (%d игрок(ов))", id, name, count))
        end

        return ""
    end
end)

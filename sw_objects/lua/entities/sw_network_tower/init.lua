AddCSLuaFile()
include("shared.lua")

ENT.Model = "models/automaton_objectives/network_tower.mdl"

ENT.CaptureRadius   = 500
ENT.JamRadius       = 1300 -- зона глушения (теперь не используется, оставлен как параметр)
ENT.CaptureTime     = 6
ENT.DecayRate       = 0.35
ENT.WaveThresholds  = {0.75, 0.5, 0.25}

ENT.OnlineLoopSound   = "ambient/atmosphere/underground_hall_loop1.wav"
ENT.HackCompleteSound = "buttons/button9.wav"

function ENT:Initialize()
    self:SetModel(self.Model)
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_NONE)
    self:SetSolid(SOLID_VPHYSICS)

    local phys = self:GetPhysicsObject()
    if IsValid(phys) then phys:EnableMotion(false) end

    self:SetTowerState(SW_TOWER_OFFLINE)
    self:SetCaptureProgress(0)

    self:SetMaxHealth(20000)
    self:SetHealth(self:GetMaxHealth())
    self.Destroyed = false

    -- старая система волн больше не используется, но массив оставим на будущее
    self.TriggeredWaves = {}
    for _, t in ipairs(self.WaveThresholds) do
        self.TriggeredWaves[t] = false
    end

    self:SetupSprite()
end

function ENT:SetupSprite()
    if IsValid(self.Sprite) then self.Sprite:Remove() end

    local spr = ents.Create("env_sprite")
    if not IsValid(spr) then return end

    spr:SetKeyValue("model", "sprites/glow1.vmt")
    spr:SetKeyValue("rendermode", "5")
    spr:SetKeyValue("renderamt", "255")
    spr:SetKeyValue("scale", "1.5")               -- больше
    spr:SetKeyValue("spawnflags", "1")
    spr:SetPos(self:GetPos() + self:GetUp() * 545) -- выше/ниже по вкусу
    spr:SetParent(self)
    spr:Spawn()
    spr:Activate()

    self.Sprite = spr
    self:UpdateSprite()
end

function ENT:UpdateSprite()
    if not IsValid(self.Sprite) then return end

    local s = self:GetTowerState()
    if s == SW_TOWER_OFFLINE then
        -- оффлайн — красный
        self.Sprite:SetColor(Color(255, 40, 40))
    elseif s == SW_TOWER_HACKED then
        -- взлом — жёлтый/оранжевый
        self.Sprite:SetColor(Color(255, 180, 40))
    elseif s == SW_TOWER_ONLINE then
        -- онлайн — зелёный
        self.Sprite:SetColor(Color(80, 230, 120))
    end
end

-- ====== ТРЕВОЖНАЯ СИРЕНА НАД БАШНЕЙ ======

ENT.AlarmSound = "sw/resalarm.mp3"

function ENT:StartAlarm()
    if self.AlarmActive then return end
    self.AlarmActive = true

    local dur = SoundDuration(self.AlarmSound) or 4
    if dur <= 0 then dur = 4 end

    local timerID = "SW_TowerAlarm_" .. self:EntIndex()

    -- первый прогон
    self:EmitSound(self.AlarmSound, 80, 100, 1, CHAN_STATIC)

    -- автоповтор
    timer.Create(timerID, dur, 0, function()
        if not IsValid(self) or not self.AlarmActive then
            timer.Remove(timerID)
            return
        end

        self:EmitSound(self.AlarmSound, 80, 100, 1, CHAN_STATIC)
    end)
end

function ENT:StopAlarm()
    if not self.AlarmActive then return end
    self.AlarmActive = false

    local timerID = "SW_TowerAlarm_" .. self:EntIndex()
    timer.Remove(timerID)

    self:StopSound(self.AlarmSound)
end

-- ====== СОСТОЯНИЯ БАШНИ ======

function ENT:OnHackComplete(ply)
    if self:GetTowerState() ~= SW_TOWER_OFFLINE then return end

    self:SetTowerState(SW_TOWER_HACKED)
    self:SetCaptureProgress(0)
    self:SetLastCaptureChange(CurTime())
    self.CapturingTeam = IsValid(ply) and ply:Team() or nil

    sound.Play(self.HackCompleteSound, self:GetPos(), 75, 100)
    self:StartAlarm() -- включаем сирену на этапе "взломана"
    self:UpdateSprite()
end

function ENT:OnTowerOnline()
    self:SetColor(Color(180, 230, 255))
    self:StopAlarm() -- онлайн: тревогу глушим

    self.OnlineSoundObj = CreateSound(self, self.OnlineLoopSound)
    if self.OnlineSoundObj then
        self.OnlineSoundObj:PlayEx(0.4, 100)
    end

    self:UpdateSprite()
end

function ENT:OnTowerOffline()
    self:SetColor(Color(255, 255, 255))
    self:StopAlarm() -- оффлайн: на всякий случай тоже глушим

    if self.OnlineSoundObj then
        self.OnlineSoundObj:FadeOut(1)
        self.OnlineSoundObj = nil
    end

    self:UpdateSprite()
end

-- ====== УРОН И РАЗРУШЕНИЕ ======

function ENT:OnTakeDamage(dmg)
    if self.Destroyed then return end

    local hp = self:Health() - dmg:GetDamage()
    self:SetHealth(hp)

    if hp <= 0 then
        self:HandleDestroyed(dmg)
    end
end

function ENT:HandleDestroyed(dmg)
    if self.Destroyed then return end
    self.Destroyed = true

    -- выключаем все эффекты башни
    self:StopAlarm()
    self:SetTowerState(SW_TOWER_OFFLINE)
    self:SetCaptureProgress(0)

    self:OnTowerOffline()

    local pos = self:GetPos()
    local ang = self:GetAngles()

    -- звук разрушения
    self:EmitSound("physics/metal/metal_box_break1.wav", 90, 100)

    -- модели обломков
    local gibModels = {
        "models/automaton_objectives/network_tower_gib1.mdl",
        "models/automaton_objectives/network_tower_gib3.mdl",
        "models/automaton_objectives/network_tower_gib4.mdl",
        "models/automaton_objectives/network_tower_gib5.mdl"
    }

    local gibCount = #gibModels
    local radius   = 80  -- радиус круга, на котором разложим обломки

    for i, model in ipairs(gibModels) do
        -- угол вокруг вышки
        local theta  = (i - 1) / gibCount * math.pi * 2
        local offset = Vector(math.cos(theta), math.sin(theta), 0) * radius
        local spawnPos = pos + offset + Vector(0, 0, 40) -- чуть выше, потом опустим на землю

        -- опускаем на землю трассой вниз, чтобы не висели в воздухе
        local tr = util.TraceLine({
            start  = spawnPos,
            endpos = spawnPos - Vector(0, 0, 200),
            mask   = MASK_SOLID_BRUSHONLY
        })

        if tr.Hit then
            spawnPos = tr.HitPos + Vector(0, 0, 2)
        end

        local gib = ents.Create("prop_physics")
        if not IsValid(gib) then continue end

        gib:SetModel(model)
        gib:SetPos(spawnPos)
        gib:SetAngles(Angle(0, math.random(0, 360), 0))
        gib:Spawn()

        -- чтобы не устраивали мясорубку коллизий
        gib:SetCollisionGroup(COLLISION_GROUP_DEBRIS)

        local phys = gib:GetPhysicsObject()
        if IsValid(phys) then
            phys:ApplyForceCenter(VectorRand() * phys:GetMass() * 80)
        end
    end

    self:Remove()
end

-- волны защиты отключены для лидарной вышки
function ENT:SpawnDefenseWave(frac)
    -- no-op
end

function ENT:GetPlayersInRadius()
    local pos = self:GetPos()
    local t   = {}

    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply:Alive()
        and ply:GetPos():DistToSqr(pos) <= self.CaptureRadius ^ 2 then
            table.insert(t, ply)
        end
    end

    return t
end

function ENT:AttractNPCs()
    -- чтобы не спамить каждый тик
    if (self.NextNPCAggro or 0) > CurTime() then return end
    self.NextNPCAggro = CurTime() + 5 -- раз в 5 секунд

    local pos = self:GetPos()

    for _, ent in ipairs(ents.FindInSphere(pos, 4000)) do
        if ent:IsNPC() and ent:Health() > 0 then
            -- Делаем вышку реальным врагом для НПС
            ent:AddEntityRelationship(self, D_HT, 99)  -- D_HT = hate
            ent:SetEnemy(self)
            ent:UpdateEnemyMemory(self, pos)
        end
    end
end

-- ====== THINK: СКАНИРОВАНИЕ + ПРИМАНКА ДЛЯ НПС ======

function ENT:Think()
    if self.Destroyed then return end

    local s = self:GetTowerState()

    if s == SW_TOWER_HACKED or s == SW_TOWER_ONLINE then
        -- старый звуковой хинт: оставим
        if (self.NextNPCHint or 0) < CurTime() then
            sound.EmitHint(SOUND_DANGER, self:GetPos(), 1500, 1, nil)
            self.NextNPCHint = CurTime() + 5
        end

        -- НОВОЕ: агрим НПС на вышку как на врага
        self:AttractNPCs()
    end

    -- логика сканирования: работает только в состоянии HACKED
    if s ~= SW_TOWER_HACKED then return end

    local prog     = self:GetCaptureProgress()
    local dt       = FrameTime()
    local scanTime = self.CaptureTime or 6

    prog = prog + dt / scanTime
    prog = math.Clamp(prog, 0, 1)

    if prog >= 1 then
        self:SetCaptureProgress(1)
        self:SetTowerState(SW_TOWER_ONLINE)
        self:OnTowerOnline()
        return
    end

    self:SetCaptureProgress(prog)
    self:SetLastCaptureChange(CurTime())
end


-- Глобальный хелпер глушения больше не используется для лидарной вышки.
-- Оставлен как заглушка на будущее: всегда возвращает 0 (нет помех).
function SW_GetNetworkJamForPlayer(ply)
    return 0
end

function ENT:OnRemove()
    self:StopAlarm()
    if self.OnlineSoundObj then
        self.OnlineSoundObj:Stop()
        self.OnlineSoundObj = nil
    end
end

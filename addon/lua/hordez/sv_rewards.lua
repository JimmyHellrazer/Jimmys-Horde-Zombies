util.AddNetworkString("hz_rewards")
util.AddNetworkString("hz_rewards_set")

local SAVE_FILE = "hordez/rewards.json"
local MAX_REWARDS = 64
local MAX_SPAWN = 20

local VALID_KINDS = {
    health = true,
    health_pct = true,
    armor = true,
    armor_pct = true,
    ammo = true,
    give = true,
    entity = true,
    command = true,
}

local NEED_TARGET = { give = true, entity = true, command = true }
local NO_TARGET = { health = true, health_pct = true, armor = true, armor_pct = true }
local PCT_KINDS = { health_pct = true, armor_pct = true }

HZ.WaveRewards = HZ.WaveRewards or {}

local function Send(ply)
    local list = HZ.WaveRewards
    net.Start("hz_rewards")
    net.WriteUInt(#list, 7)
    for i = 1, #list do
        local item = list[i]
        net.WriteBool(item.mode == "every")
        net.WriteUInt(item.wave, 10)
        net.WriteString(item.kind)
        net.WriteString(item.target)
        net.WriteUInt(item.amount, 14)
    end

    if ply then
        net.Send(ply)
    else
        net.Broadcast()
    end
end

local function Apply(list)
    local clean = {}
    for _, raw in ipairs(list) do
        if #clean >= MAX_REWARDS then break end

        if istable(raw) then
            local kind = tostring(raw.kind or "")
            if VALID_KINDS[kind] then
                local mode = raw.mode == "exact" and "exact" or "every"
                local wave = math.Clamp(math.floor(tonumber(raw.wave) or 1), 1, 999)
                local target = NO_TARGET[kind] and "" or string.sub(string.Trim(tostring(raw.target or "")), 1, 256)
                local maxAmt = PCT_KINDS[kind] and 100 or 10000
                local amount = kind == "command" and 1 or math.Clamp(math.floor(tonumber(raw.amount) or 1), 1, maxAmt)
                if not NEED_TARGET[kind] or target ~= "" then
                    clean[#clean + 1] = { mode = mode, wave = wave, kind = kind, target = target, amount = amount }
                end
            end
        end
    end

    HZ.WaveRewards = clean
end

local function SpawnNear(ply, class)
    local ent = ents.Create(class)
    if not IsValid(ent) then return end

    local origin = ply:GetPos() + Vector(0, 0, 24)
    local fwd = ply:GetForward()
    fwd.z = 0
    if fwd:LengthSqr() > 0.001 then fwd:Normalize() end
    local tr = util.TraceHull({
        start = origin,
        endpos = origin + fwd * 48,
        mins = Vector(-12, -12, -12),
        maxs = Vector(12, 12, 12),
        filter = ply,
        mask = MASK_SOLID,
    })

    ent:SetPos(tr.HitPos)
    ent:Spawn()
    ent:Activate()
end

local function GiveAmmoClips(ply, clips)
    local given = {}
    for _, wep in ipairs(ply:GetWeapons()) do
        if IsValid(wep) then
            local ammoType = wep:GetPrimaryAmmoType()
            if ammoType >= 0 and not given[ammoType] then
                given[ammoType] = true
                local clip = wep:GetMaxClip1()
                ply:GiveAmmo((clip > 0 and clip or 1) * clips, ammoType, false)
            end
        end
    end
end

local function SafeSub(str, token, value)
    return string.gsub(str, token, (string.gsub(value, "%%", "%%%%")))
end

local function FormatCommand(cmd, wave, ply)
    local out = SafeSub(cmd, "{wave}", tostring(wave))
    if not ply then return out end

    out = SafeSub(out, "{name}", ply:Nick())
    out = SafeSub(out, "{steamid}", ply:SteamID())
    out = SafeSub(out, "{steamid64}", ply:SteamID64() or "")
    out = SafeSub(out, "{userid}", tostring(ply:UserID()))

    return out
end

local function HasPlayerToken(cmd)
    return string.find(cmd, "{name}", 1, true)
        or string.find(cmd, "{steamid}", 1, true)
        or string.find(cmd, "{steamid64}", 1, true)
        or string.find(cmd, "{userid}", 1, true)
end

local function Grant(item, alive, wave)
    local kind = item.kind
    local amount = item.amount
    local target = item.target

    if kind == "command" then
        if HasPlayerToken(target) then
            for i = 1, #alive do game.ConsoleCommand(FormatCommand(target, wave, alive[i]) .. "\n") end
        else
            game.ConsoleCommand(FormatCommand(target, wave) .. "\n")
        end

        return
    end

    for i = 1, #alive do
        local ply = alive[i]
        if IsValid(ply) and ply:Alive() then
            if kind == "health" then
                local max = ply:GetMaxHealth()
                if max <= 0 then max = 100 end
                if ply:Health() < max then ply:SetHealth(math.min(ply:Health() + amount, max)) end
            elseif kind == "health_pct" then
                local max = ply:GetMaxHealth()
                if max <= 0 then max = 100 end
                local add = math.max(1, math.Round(max * amount / 100))
                if ply:Health() < max then ply:SetHealth(math.min(ply:Health() + add, max)) end
            elseif kind == "armor" then
                local max = ply:GetMaxArmor()
                if max <= 0 then max = 100 end
                if ply:Armor() < max then ply:SetArmor(math.min(ply:Armor() + amount, max)) end
            elseif kind == "armor_pct" then
                local max = ply:GetMaxArmor()
                if max <= 0 then max = 100 end
                local add = math.max(1, math.Round(max * amount / 100))
                if ply:Armor() < max then ply:SetArmor(math.min(ply:Armor() + add, max)) end
            elseif kind == "ammo" then
                if target ~= "" then
                    ply:GiveAmmo(amount, target, false)
                else
                    GiveAmmoClips(ply, amount)
                end
            elseif kind == "give" then
                for _ = 1, math.min(amount, MAX_SPAWN) do ply:Give(target) end
            elseif kind == "entity" then
                for _ = 1, math.min(amount, MAX_SPAWN) do SpawnNear(ply, target) end
            end
        end
    end
end

function HZ.GiveWaveRewards(director, wave)
    if not HZ.CV.surv_rewards:GetBool() then return end

    local list = HZ.WaveRewards
    if #list == 0 then return end

    local alive = {}
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply:Alive() then alive[#alive + 1] = ply end
    end

    if #alive == 0 then return end

    for i = 1, #list do
        local item = list[i]
        local match = (item.mode == "every" and wave % item.wave == 0)
            or (item.mode == "exact" and wave == item.wave)

        if match then Grant(item, alive, wave) end
    end
end

HZ.OnMapReady("hordez_rewards", function()
    local saved = util.JSONToTable(file.Read(SAVE_FILE, "DATA") or "")
    if istable(saved) then Apply(saved) end
end)

net.Receive("hz_rewards", function(_, ply)
    Send(ply)
end)

net.Receive("hz_rewards_set", function(_, ply)
    if not IsValid(ply) or not ply:IsSuperAdmin() then return end

    local list = {}
    local count = math.min(net.ReadUInt(7), MAX_REWARDS)
    for i = 1, count do
        list[i] = {
            mode = net.ReadBool() and "every" or "exact",
            wave = net.ReadUInt(10),
            kind = net.ReadString(),
            target = net.ReadString(),
            amount = net.ReadUInt(14),
        }
    end

    Apply(list)
    file.CreateDir("hordez")
    file.Write(SAVE_FILE, util.TableToJSON(HZ.WaveRewards))
    Send()
end)

if engine.ActiveGamemode() == "zombiesurvival" then return end

HZ.ZS = HZ.ZS or {}
local ZS = HZ.ZS

local ZOMBIE_SPAWNS = { "info_player_zombie", "info_player_undead", "zombiegasses" }
local HUMAN_SPAWNS = { "info_player_human", "info_player_redeemed" }
local INERT = { "info_player_undead", "info_player_redeemed", "info_player_zombie_boss", "zombiegasses",
    "info_sigilnode", "info_sigilgroup", "logic_beats", "logic_pickups", "logic_pickupdrop", "logic_classunlock",
    "logic_winlose", "logic_points", "logic_barricade", "logic_brains", "logic_difficulty", "logic_infliction",
    "logic_startingloadout", "logic_worth", "logic_stripweapons", "logic_pantsmode", "point_worldhint",
    "point_zsmessage" }

local function Register(class, ent)
    if scripted_ents.GetStored(class) then return end

    ent.Type, ent.Base = "point", "base_point"
    scripted_ents.Register(ent, class)
end

local function Swallow()
    return true
end

for _, class in ipairs(INERT) do Register(class, { AcceptInput = Swallow }) end

Register("logic_waves", {
    AcceptInput = Swallow,
    KeyValue = function(self, key, value)
        key = string.lower(key)
        if key:sub(1, 2) == "on" then
            self:StoreOutput(key, value)
        elseif key == "wave" then
            self.hz_wave = tonumber(value)
        end
    end,
})

local function FindAll(classes)
    local out = {}
    for _, class in ipairs(classes) do table.Add(out, ents.FindByClass(class)) end

    return out
end

local function SpawnAreas()
    local areas, seen = {}, {}
    for _, ent in ipairs(FindAll(ZOMBIE_SPAWNS)) do
        local area = navmesh.GetNearestNavArea(ent:GetPos(), false, 400, false, true)
        if area and IsValid(area) and not seen[area:GetID()] then
            seen[area:GetID()] = true
            areas[#areas + 1] = area
        end
    end

    return areas
end

function ZS.IsMap()
    if #FindAll(ZOMBIE_SPAWNS) == 0 then return false end

    return game.GetMap():sub(1, 3) == "zs_" or #ents.FindByClass("logic_waves") > 0
        or #ents.FindByClass("zombiegasses") > 0
end

function ZS.FireWave(wave, started)
    local output = started and "onwavestart" or "onwaveend"
    for _, ent in ipairs(ents.FindByClass("logic_waves")) do
        local want = ent.hz_wave or -1
        if want == -1 or want == wave then ent:TriggerOutput(output, ent, tostring(wave)) end
    end
end

local VARIANTS = { runners = true, shamblers = true, mix = true }

function ZS.Apply()
    local dir = ZS.director
    if not IsValid(dir) then return end

    local cv = HZ.CV
    local variant = string.lower(cv.zs_variant:GetString())
    dir:SetStartSize(math.Clamp(cv.zs_start:GetInt(), 1, 200))
    dir:SetGrowth(math.Clamp(cv.zs_growth:GetInt(), 0, 200))
    dir:SetBreakTime(math.Clamp(cv.zs_break:GetInt(), 0, 300))
    dir:SetMaxAlive(math.Clamp(cv.zs_alive:GetInt(), 1, 500))
    dir:SetVariant(VARIANTS[variant] and variant or "runners")
    dir:SetHell(cv.zs_hell:GetBool())
end

function ZS.Setup()
    if IsValid(ZS.director) then ZS.director:Remove() end
    ZS.director, ZS.humans = nil, nil
    if not HZ.CV.zs:GetBool() or not ZS.IsMap() then return end

    local humans = FindAll(HUMAN_SPAWNS)
    if #humans > 0 then ZS.humans = humans end
    if not navmesh.IsLoaded() then navmesh.Load() end
    local areas = SpawnAreas()
    if #areas == 0 then
        print("[hordez] Zombie Survival map has no navmesh near its zombie spawns, survival not started")
        return
    end

    local dir = ents.Create("hz_survival")
    if not IsValid(dir) then return end

    dir:SetPos(areas[1]:GetCenter())
    dir:Spawn()
    dir:PhysicsDestroy()
    dir:SetSolid(SOLID_NONE)
    dir:SetNW2Bool("hz_hidden", true)
    dir.DoNotDuplicate = true
    dir.hz_auto = true
    dir.spawnAreas = areas
    dir.onWave = ZS.FireWave
    ZS.director = dir
    ZS.Apply()
    print(("[hordez] Zombie Survival map detected - survival ready, %d zombie spawn areas"):format(#areas))
end

hook.Add("PlayerSelectSpawn", "hordez_zs", function()
    local humans = ZS.humans
    if not humans then return end

    for _ = 1, 8 do
        local spot = humans[math.random(#humans)]
        if IsValid(spot) then return spot end
    end
end)

HZ.OnMapReady("hordez_zs", ZS.Setup)
hook.Add("PostCleanupMap", "hordez_zs", ZS.Setup)
cvars.AddChangeCallback("hz_zs_maps", ZS.Setup, "hordez_zs")
local TUNING = { "hz_zs_start", "hz_zs_growth", "hz_zs_break", "hz_zs_max_alive", "hz_zs_variant", "hz_zs_hell" }
for _, name in ipairs(TUNING) do cvars.AddChangeCallback(name, ZS.Apply, "hordez_zs") end

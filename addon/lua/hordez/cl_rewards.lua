HZ.WaveRewards = HZ.WaveRewards or {}

local MAX_REWARDS = 64

net.Receive("hz_rewards", function()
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

    HZ.WaveRewards = list
    hook.Run("HZ_RewardsUpdated")
end)

local function RequestRewards()
    net.Start("hz_rewards")
    net.SendToServer()
end

HZ.OnMapReady("hordez_rewards", RequestRewards)
if IsValid(LocalPlayer and LocalPlayer()) then RequestRewards() end

function HZ.SendWaveRewards(list)
    local count = math.min(#list, MAX_REWARDS)
    net.Start("hz_rewards_set")
    net.WriteUInt(count, 7)
    for i = 1, count do
        local item = list[i]
        net.WriteBool(item.mode == "every")
        net.WriteUInt(math.Clamp(math.floor(tonumber(item.wave) or 1), 1, 999), 10)
        net.WriteString(tostring(item.kind or "health"))
        net.WriteString(tostring(item.target or ""))
        net.WriteUInt(math.Clamp(math.floor(tonumber(item.amount) or 1), 1, 10000), 14)
    end

    net.SendToServer()
end

function HZ.AddWaveReward(entry)
    local list = {}
    for i = 1, #HZ.WaveRewards do list[i] = HZ.WaveRewards[i] end
    if #list >= MAX_REWARDS then return end

    list[#list + 1] = entry
    HZ.SendWaveRewards(list)
end

function HZ.RemoveWaveReward(index)
    local list = {}
    for i = 1, #HZ.WaveRewards do
        if i ~= index then list[#list + 1] = HZ.WaveRewards[i] end
    end

    HZ.SendWaveRewards(list)
end

function HZ.ClearWaveRewards()
    HZ.SendWaveRewards({})
end

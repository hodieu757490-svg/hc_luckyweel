local isSpinning = false
local spinSeq = 0
local lastSpinResults = nil
local activeSpinData = nil
local activeSpinStartedAt = 0
local pendingRewards = {}

local function getPlayerDisplayName(src)
    if GetResourceState('qbx_core') == 'started' then
        local ok, player = pcall(function()
            return exports.qbx_core:GetPlayer(src)
        end)
        if ok and player and player.PlayerData and player.PlayerData.charinfo then
            local ci = player.PlayerData.charinfo
            local full = ((ci.firstname or '') .. ' ' .. (ci.lastname or '')):gsub('^%s+', ''):gsub('%s+$', '')
            if full ~= '' then
                return full
            end
        end
    end
    return GetPlayerName(src) or ('Player #' .. tostring(src))
end

local function resolveImage(reward)
    if reward.image and reward.image ~= '' then
        return reward.image
    end
    if reward.type == 'item' and reward.item then
        return (Config.InventoryImages or 'https://cfx-nui-ox_inventory/web/images/') .. reward.item .. '.png'
    end
    return ''
end

local function getInventoryItemRarity(itemName)
    if not itemName or GetResourceState('ox_inventory') ~= 'started' then
        return nil
    end
    local ok, itemDef = pcall(function()
        return exports.ox_inventory:Items(itemName)
    end)
    if not ok or type(itemDef) ~= 'table' then
        return nil
    end
    local raw = itemDef.rarity or (itemDef.client and itemDef.client.rarity)
    if type(raw) == 'string' and raw ~= '' then
        return string.lower(raw)
    end
    return nil
end

local function resolveAnnounceRarity(reward)
    if not reward then return nil end
    if reward.announce == false then return nil end

    local rareCfg = Config.RareAnnounce
    if reward.type == 'item' and rareCfg and rareCfg.useInventoryRarity then
        -- Ăn theo đúng độ hiếm khai báo trên item trong ox_inventory/data/items.lua
        local invRarity = getInventoryItemRarity(reward.item)
        if invRarity then
            return invRarity
        end
        -- Nếu item trong ox_inventory không khai báo rarity -> chỉ báo khi reward có ép `announce = true`
        if reward.announce == true then
            return reward.rarity and string.lower(reward.rarity) or 'epic'
        end
        return nil
    end

    return reward.rarity and string.lower(reward.rarity) or nil
end

local function buildRewardPool()
    local pool = {}
    for i, r in ipairs(Config.Rewards) do
        local invRarity = (r.type == nil or r.type == 'item') and getInventoryItemRarity(r.item) or nil
        local displayRarity = invRarity or r.rarity or 'common'
        if displayRarity == 'mythic' then displayRarity = 'legendary' end
        pool[i] = {
            index = i,
            id = r.id,
            type = r.type or 'item',
            item = r.item,
            model = r.model,
            amount = r.amount or 1,
            category = r.category or 'ITEM',
            label = r.label or (r.item and string.upper(r.item)) or 'REWARD',
            sublabel = r.sublabel or '',
            rarity = displayRarity,
            invRarity = invRarity,
            announce = r.announce,
            sellPrice = r.sellPrice or 0,
            image = resolveImage(r),
        }
    end
    return pool
end

local function pickWeightedRewardIndex()
    local totalWeight = 0
    for i = 1, #Config.Rewards do
        totalWeight += (Config.Rewards[i].chance or 1)
    end
    if totalWeight <= 0 then
        return math.random(1, #Config.Rewards)
    end

    local roll = math.random() * totalWeight
    local acc = 0
    for i = 1, #Config.Rewards do
        acc += (Config.Rewards[i].chance or 1)
        if roll <= acc then
            return i
        end
    end
    return #Config.Rewards
end

local function addMoney(src, account, amount, reason)
    if GetResourceState('qbx_core') == 'started' then
        local ok, res = pcall(function()
            return exports.qbx_core:AddMoney(src, account or 'cash', amount, reason or 'hc_luckyweel')
        end)
        if ok and res ~= false then return true end
    end
    if GetResourceState('ox_inventory') == 'started' and (account == 'cash' or account == nil) then
        return exports.ox_inventory:AddItem(src, 'money', amount) == true
    end
    return false
end

local function isNearAnyScreen(src)
    if Config.EnableTestCommand then
        return true
    end
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    local pCoords = GetEntityCoords(ped)
    for _, screen in ipairs(Config.Screens or {}) do
        if screen.coords then
            local sCoords = vec3(screen.coords.x, screen.coords.y, screen.coords.z)
            local maxDist = (screen.interactDistance or 9.0) + 5.0
            if #(pCoords - sCoords) <= maxDist then
                return true
            end
        end
    end
    return false
end

local function getUnclaimedRewards(pending)
    local list = {}
    for i = 1, 3 do
        if not pending.claimed[i] and pending.rewards[i] then
            local r = pending.rewards[i]
            list[#list + 1] = {
                slotIndex = i,
                id = r.id,
                type = r.type,
                item = r.item,
                model = r.model,
                amount = r.amount,
                category = r.category,
                label = r.label,
                sublabel = r.sublabel,
                rarity = r.rarity,
                sellPrice = r.sellPrice,
                image = r.image,
            }
        end
    end
    return list
end

local function takeSpinCost(src)
    local cost = Config.SpinCost
    if not cost or not cost.enabled or (cost.amount or 0) <= 0 then
        return true
    end

    if cost.type == 'item' then
        local count = exports.ox_inventory:GetItemCount(src, cost.item)
        if count < cost.amount then
            return false, (Config.Locale.notEnoughItem):format(cost.amount, cost.item)
        end
        local removed = exports.ox_inventory:RemoveItem(src, cost.item, cost.amount)
        if not removed then
            return false, (Config.Locale.notEnoughItem):format(cost.amount, cost.item)
        end
        return true
    end

    local account = cost.type == 'bank' and 'bank' or (cost.account or 'cash')
    if GetResourceState('qbx_core') == 'started' then
        local player = exports.qbx_core:GetPlayer(src)
        if not player then return false, Config.Locale.busy end
        local balance = player.PlayerData.money[account] or 0
        if balance < cost.amount then
            return false, (Config.Locale.notEnoughMoney):format(cost.amount)
        end
        local removed = exports.qbx_core:RemoveMoney(src, account, cost.amount, 'hc_luckyweel_spin')
        if not removed then
            return false, (Config.Locale.notEnoughMoney):format(cost.amount)
        end
        return true
    end

    return true
end

lib.callback.register('hc_luckyweel:server:getState', function()
    local activeSpin = nil
    if isSpinning and activeSpinData then
        activeSpin = {
            spinData = activeSpinData,
            elapsedMs = math.max(0, GetGameTimer() - activeSpinStartedAt),
        }
    end
    return {
        isSpinning = isSpinning,
        branding = Config.Branding,
        pool = buildRewardPool(),
        stopTimings = Config.ReelStopTimings,
        lastResults = lastSpinResults,
        activeSpin = activeSpin,
    }
end)

lib.callback.register('hc_luckyweel:server:requestSpin', function(source)
    if pendingRewards[source] then
        local remaining = getUnclaimedRewards(pendingRewards[source])
        if #remaining > 0 then
            if GetGameTimer() >= (pendingRewards[source].readyAt or 0) then
                return { ok = false, reopenRewards = remaining }
            end
            return { ok = false, message = Config.Locale.busy }
        end
        pendingRewards[source] = nil
    end

    if isSpinning then
        return { ok = false, message = Config.Locale.busy }
    end

    if not isNearAnyScreen(source) then
        return { ok = false, message = 'Bạn phải đứng gần màn hình quay thưởng!' }
    end

    if #Config.Rewards == 0 then
        return { ok = false, message = 'Chưa cấu hình phần thưởng trong Config.Rewards!' }
    end

    -- Khóa isSpinning NGAY LẬP TỨC trước khi trừ tiền/item để chống race condition
    isSpinning = true

    local paid, errMsg = takeSpinCost(source)
    if not paid then
        isSpinning = false
        return { ok = false, message = errMsg }
    end

    spinSeq += 1

    local pool = buildRewardPool()
    local winIndices = {
        pickWeightedRewardIndex(),
        pickWeightedRewardIndex(),
        pickWeightedRewardIndex(),
    }

    local wonRewards = {}
    for i = 1, 3 do
        local srcReward = pool[winIndices[i]]
        wonRewards[i] = {
            slotIndex = i,
            id = srcReward.id,
            type = srcReward.type,
            item = srcReward.item,
            model = srcReward.model,
            amount = srcReward.amount,
            category = srcReward.category,
            label = srcReward.label,
            sublabel = srcReward.sublabel,
            rarity = srcReward.rarity,
            invRarity = srcReward.invRarity,
            announce = srcReward.announce,
            sellPrice = srcReward.sellPrice,
            image = srcReward.image,
        }
    end

    local stopTime = (Config.ReelStopTimings[3] or 5600)
    lastSpinResults = winIndices
    pendingRewards[source] = {
        spinId = spinSeq,
        rewards = wonRewards,
        claimed = { false, false, false },
        locking = { false, false, false },
        readyAt = GetGameTimer() + math.max(0, stopTime - 250),
    }

    local spinData = {
        spinId = spinSeq,
        spinner = source,
        spinnerName = getPlayerDisplayName(source),
        winIndices = winIndices,
        rewards = wonRewards,
        stopTimings = Config.ReelStopTimings,
        seed = math.random(100000, 999999),
    }

    activeSpinData = spinData
    activeSpinStartedAt = GetGameTimer()

    TriggerClientEvent('hc_luckyweel:client:startSpin', -1, spinData)

    local totalDuration = stopTime + ((Config.SpinCooldown or 2) * 1000)
    local currentSeq = spinSeq

    -- Thông báo toàn server qua hc_announce + pháo hoa + hành động ăn mừng theo độ hiếm của item trong ox_inventory
    local rareCfg = Config.RareAnnounce
    if rareCfg and rareCfg.enabled and rareCfg.rarities then
        local rarityRank = { common = 1, rare = 2, epic = 3, legendary = 4, mythic = 5 }
        local bestReward = nil
        local bestRarity = nil
        local bestRank = 0

        for i = 1, 3 do
            local r = wonRewards[i]
            local actualRarity = resolveAnnounceRarity(r)
            if r and actualRarity and rareCfg.rarities[actualRarity] then
                local rank = rarityRank[actualRarity] or 0
                if rank > bestRank then
                    bestRank = rank
                    bestReward = r
                    bestRarity = actualRarity
                end
            end
        end

        if bestReward and bestRarity then
            local winnerSrc = source
            local winnerName = spinData.spinnerName
            local itemDisplay = bestReward.label .. (bestReward.sublabel and bestReward.sublabel ~= '' and (' ' .. bestReward.sublabel) or '')
            local msgKey = bestRarity == 'mythic' and 'legendary' or bestRarity
            local templates = (rareCfg.messages and (rareCfg.messages[msgKey] or rareCfg.messages.epic)) or {
                'CHÚC MỪNG %s VỪA QUAY TRÚNG %s CỰC HIẾM TẠI VÒNG QUAY MAY MẮN!',
            }
            local tpl = templates[math.random(1, #templates)]
            local announceMsg = tpl:format(winnerName, itemDisplay)

            SetTimeout(stopTime + 150, function()
                if GetResourceState('hc_announce') == 'started' then
                    TriggerClientEvent('annoucement_nui:annouce_themed', -1, announceMsg, rareCfg.theme or 'admin')
                else
                    TriggerClientEvent('ox_lib:notify', -1, {
                        title = 'Vòng Quay May Mắn',
                        description = announceMsg,
                        type = 'success',
                        duration = 8000,
                    })
                end

                local ped = GetPlayerPed(winnerSrc)
                local coords = (ped and ped ~= 0) and GetEntityCoords(ped) or nil
                if not coords and Config.Screens and Config.Screens[1] and Config.Screens[1].coords then
                    local c = Config.Screens[1].coords
                    coords = vec3(c.x, c.y, c.z)
                end

                TriggerClientEvent('hc_luckyweel:client:rareCelebration', -1, {
                    spinner = winnerSrc,
                    rarity = bestRarity,
                    coords = coords,
                })
            end)
        end
    end

    SetTimeout(totalDuration, function()
        if spinSeq == currentSeq then
            isSpinning = false
            activeSpinData = nil
            activeSpinStartedAt = 0
        end
    end)

    return { ok = true, spinData = spinData }
end)

lib.callback.register('hc_luckyweel:server:claimReward', function(source, slotIndex, action)
    local pending = pendingRewards[source]
    if not pending then
        return { ok = false, message = 'Không tìm thấy phần thưởng chờ nhận.' }
    end

    if GetGameTimer() < (pending.readyAt or 0) then
        return { ok = false, message = 'Vòng quay chưa kết thúc!' }
    end

    slotIndex = tonumber(slotIndex)
    if not slotIndex or slotIndex ~= math.floor(slotIndex) or slotIndex < 1 or slotIndex > 3 then
        return { ok = false, message = 'Vị trí phần thưởng không hợp lệ.' }
    end

    if pending.claimed[slotIndex] or pending.locking[slotIndex] then
        return { ok = false, message = 'Phần thưởng này đã được xử lý.' }
    end

    local reward = pending.rewards[slotIndex]
    if not reward then
        return { ok = false, message = 'Phần thưởng không tồn tại.' }
    end

    if action ~= 'keep' and action ~= 'sell' then
        return { ok = false, message = 'Hành động không hợp lệ.' }
    end

    -- Khóa slot ngay lập tức trước khi cộng item/tiền (chống bấm nhanh vừa Nhận vừa Bán)
    pending.locking[slotIndex] = true

    local msg = ''

    if action == 'sell' then
        if not reward.sellPrice or reward.sellPrice <= 0 then
            pending.locking[slotIndex] = false
            return { ok = false, message = 'Phần thưởng này không thể bán.' }
        end
        if not addMoney(source, 'cash', reward.sellPrice, 'hc_luckyweel_sell') then
            pending.locking[slotIndex] = false
            return { ok = false, message = 'Không thể cộng tiền lúc này, vui lòng thử lại!' }
        end
        msg = (Config.Locale.soldReward):format(reward.sellPrice)
    else
        if reward.type == 'item' then
            local canCarry = exports.ox_inventory:CanCarryItem(source, reward.item, reward.amount)
            if not canCarry then
                pending.locking[slotIndex] = false
                return { ok = false, message = (Config.Locale.inventoryFull):format(reward.label) }
            end
            local added = exports.ox_inventory:AddItem(source, reward.item, reward.amount)
            if not added then
                pending.locking[slotIndex] = false
                return { ok = false, message = (Config.Locale.inventoryFull):format(reward.label) }
            end
            msg = (Config.Locale.receivedItem):format(reward.amount, reward.label)
        elseif reward.type == 'money' then
            if not addMoney(source, reward.account or 'cash', reward.amount, 'hc_luckyweel_reward') then
                pending.locking[slotIndex] = false
                return { ok = false, message = 'Không thể cộng tiền lúc này, vui lòng thử lại!' }
            end
            msg = (Config.Locale.receivedMoney):format(reward.amount)
        elseif reward.type == 'vehicle' and reward.model then
            if GetResourceState('qbx_vehicles') == 'started' then
                local player = exports.qbx_core:GetPlayer(source)
                if player then
                    pcall(function()
                        exports.qbx_vehicles:CreatePlayerVehicle({
                            model = reward.model,
                            citizenid = player.PlayerData.citizenid,
                        })
                    end)
                end
            end
            msg = (Config.Locale.vehicleGranted):format(reward.label)
        end
    end

    pending.claimed[slotIndex] = true
    pending.locking[slotIndex] = false

    local allClaimed = pending.claimed[1] and pending.claimed[2] and pending.claimed[3]
    if allClaimed then
        pendingRewards[source] = nil
    end

    return {
        ok = true,
        message = msg,
        allClaimed = allClaimed,
    }
end)

AddEventHandler('playerDropped', function()
    local src = source
    pendingRewards[src] = nil
end)

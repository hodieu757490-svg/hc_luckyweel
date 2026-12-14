local duiObj = nil
local duiReady = false
local duiInitializing = false
local duiSeq = 0
local runtimeTxd = nil
local currentTxnName = nil
local sfHandle = nil
local replacedTxd = nil
local replacedTxn = nil
local tvState = nil
local spawnedScreens = {}
local modelDims = nil
local clearedOldRT = false

local isSpinningLocal = false
local requestingSpin = false
local activeSpinId = 0
local localActiveSpin = nil
local localActiveSpinAt = 0
local popupOpen = false
local nearScreen = false
local showingPrompt = false

local DUI_TXD_NAME = 'hc_luckyweel_tv_txd'

local MODEL_TEXTURE_MAP = {
    [`prop_huge_display_01`] = { txd = 'prop_huge_display_01', txn = 'script_rt_big_disp' },
    [`prop_huge_display_02`] = { txd = 'prop_huge_display_02', txn = 'script_rt_big_disp' },
    [`vw_prop_vw_cinema_tv_01`] = { txd = 'vw_prop_vw_cinema_tv_01', txn = 'script_rt_tvscreen' },
    [`xs_prop_arena_screen_tv_01`] = { txd = 'xs_prop_arena_screen_tv_01', txn = 'script_rt_tvscreen' },
}

local function resolveTVTexture()
    local mapped = MODEL_TEXTURE_MAP[Config.TVModel]
    local txd = Config.TVTxd or (mapped and mapped.txd) or 'prop_huge_display_02'
    local txn = Config.TVTxn or (mapped and mapped.txn) or 'script_rt_big_disp'
    return txd, txn
end

local function sendDui(payload)
    if not duiObj or not IsDuiAvailable(duiObj) then return end
    SendDuiMessage(duiObj, json.encode(payload))
end

local function pushStateToDui()
    if not tvState then return end
    local payload = {
        action = 'initState',
        state = tvState,
    }
    if localActiveSpin then
        local timings = localActiveSpin.stopTimings or Config.ReelStopTimings or { 4200, 6000, 7800 }
        local elapsed = GetGameTimer() - localActiveSpinAt
        if elapsed < (timings[3] or 7800) + 1200 then
            payload.activeSpin = {
                spinData = localActiveSpin,
                elapsedMs = math.max(0, elapsed),
            }
        end
    end
    sendDui(payload)
end

local function setupScaleform3D()
    local sf = RequestScaleformMovie('hc_luckyweel_renderer')
    local timeout = 0
    while not HasScaleformMovieLoaded(sf) and timeout < 100 do
        Wait(50)
        timeout += 1
    end

    if not HasScaleformMovieLoaded(sf) then
        print('^1[hc_luckyweel] Không load được scaleform hc_luckyweel_renderer! Kiểm tra file stream/hc_luckyweel_renderer.gfx^0')
        return nil
    end

    BeginScaleformMovieMethod(sf, 'SET_TEXTURE')
    ScaleformMovieMethodAddParamTextureNameString(DUI_TXD_NAME)
    ScaleformMovieMethodAddParamTextureNameString(currentTxnName)
    ScaleformMovieMethodAddParamInt(0)
    ScaleformMovieMethodAddParamInt(0)
    ScaleformMovieMethodAddParamInt(1280)
    ScaleformMovieMethodAddParamInt(720)
    EndScaleformMovieMethod()

    return sf
end

local function clearOldRenderTarget(rtName, model)
    if not IsNamedRendertargetRegistered(rtName) then
        RegisterNamedRendertarget(rtName, false)
    end
    if not IsNamedRendertargetLinked(model) then
        LinkNamedRendertarget(model)
    end
    local rtId = GetNamedRendertargetRenderId(rtName)
    if rtId and rtId ~= 0 then
        CreateThread(function()
            for _ = 1, 10 do
                SetTextRenderId(rtId)
                SetScriptGfxDrawOrder(4)
                DrawRect(0.5, 0.5, 1.0, 1.0, 10, 10, 14, 255)
                SetTextRenderId(GetDefaultScriptRendertargetRenderId())
                Wait(0)
            end
            if IsNamedRendertargetRegistered(rtName) then
                ReleaseNamedRendertarget(rtName)
            end
        end)
    end
end

local function ensureModelDims()
    if modelDims then return end
    lib.requestModel(Config.TVModel, 5000)
    local minDim, maxDim = GetModelDimensions(Config.TVModel)
    modelDims = { min = minDim, max = maxDim }
end

local function setupDuiTV()
    if duiObj or duiInitializing then return end
    duiInitializing = true

    ensureModelDims()

    if not runtimeTxd then
        runtimeTxd = CreateRuntimeTxd(DUI_TXD_NAME)
    end

    duiSeq += 1
    currentTxnName = ('hc_luckyweel_tv_txn_%d'):format(duiSeq)

    local resName = GetCurrentResourceName()
    local url = ('https://cfx-nui-%s/html/tv.html'):format(resName)
    duiObj = CreateDui(url, Config.DuiWidth or 1280, Config.DuiHeight or 720)

    local timeout = 0
    while duiObj and not IsDuiAvailable(duiObj) and timeout < 50 do
        Wait(100)
        timeout += 1
    end

    if not duiObj then
        duiInitializing = false
        return
    end

    local handle = GetDuiHandle(duiObj)
    CreateRuntimeTextureFromDuiHandle(runtimeTxd, currentTxnName, handle)

    if Config.UseScaleform3D then
        if not clearedOldRT then
            clearedOldRT = true
            local oldTxd, oldTxn = resolveTVTexture()
            RemoveReplaceTexture(oldTxd, oldTxn)
            clearOldRenderTarget('big_disp', Config.TVModel)
            clearOldRenderTarget('tvscreen', Config.TVModel)
        end
        sfHandle = setupScaleform3D()
    end

    if not sfHandle then
        replacedTxd, replacedTxn = resolveTVTexture()
        AddReplaceTexture(replacedTxd, replacedTxn, DUI_TXD_NAME, currentTxnName)
    end

    duiInitializing = false

    CreateThread(function()
        Wait(500)
        duiReady = true
        tvState = lib.callback.await('hc_luckyweel:server:getState', false)
        pushStateToDui()
        Wait(1000)
        pushStateToDui()
    end)
end

local function destroyDuiTV()
    duiInitializing = false
    if sfHandle then
        SetScaleformMovieAsNoLongerNeeded(sfHandle)
        sfHandle = nil
    end
    if replacedTxd and replacedTxn then
        RemoveReplaceTexture(replacedTxd, replacedTxn)
        replacedTxd = nil
        replacedTxn = nil
    end
    if duiObj then
        DestroyDui(duiObj)
        duiObj = nil
        duiReady = false
    end
end

-- =========================================================
-- RENDER 3D SCALEFORM + AUTO-DETECT TV (TỐI ƯU FPS)
-- =========================================================
CreateThread(function()
    local drawList = {}
    local drawCount = 0
    local lastScan = 0
    local drawScaleform = DrawScaleformMovie_3dSolid
    local isSphereVisible = IsSphereVisible
    local getGameTimer = GetGameTimer

    while true do
        local now = getGameTimer()
        if now - lastScan >= 1000 then
            lastScan = now
            ensureModelDims()

            local pCoords = GetEntityCoords(PlayerPedId())
            local enterDist = Config.RenderDistance or 45.0
            local exitDist = enterDist + 12.0
            local checkDist = duiObj and exitDist or enterDist

            local sfCfg = Config.Scaleform or {}
            local off = sfCfg.offset or vec3(-4.10, -0.02, 2.55)
            local scaleX = sfCfg.scaleX or 0.338
            local scaleY = sfCfg.scaleY or 0.192
            local flip = sfCfg.flipFacing == true

            local centerX = (modelDims.min.x + modelDims.max.x) * 0.5 + off.x
            local centerZ = (modelDims.min.z + modelDims.max.z) * 0.5 + off.z
            local frontY = flip and (modelDims.max.y - off.y) or (modelDims.min.y + off.y)

            local newList = {}
            local count = 0
            local foundNear = false

            for i = 1, #spawnedScreens do
                local entry = spawnedScreens[i]
                local obj = entry.entity
                if DoesEntityExist(obj) then
                    local objCoords = GetEntityCoords(obj)
                    local dist = #(pCoords - objCoords)
                    if dist <= (entry.interactDistance or 5.5) then
                        foundNear = true
                    end
                    if dist <= checkDist then
                        local pos = GetOffsetFromEntityInWorldCoords(obj, centerX, frontY, centerZ)
                        local heading = GetEntityHeading(obj)
                        count += 1
                        newList[count] = {
                            x = pos.x,
                            y = pos.y,
                            z = pos.z,
                            cx = objCoords.x,
                            cy = objCoords.y,
                            cz = objCoords.z + 2.0,
                            rz = flip and (180.0 - heading) or (-heading),
                            sx = scaleX,
                            sy = scaleY,
                        }
                    end
                end
            end

            if count == 0 and Config.AutoDetectExistingTVs then
                local found = GetClosestObjectOfType(pCoords.x, pCoords.y, pCoords.z, checkDist, Config.TVModel, false, false, false)
                if found and found ~= 0 and DoesEntityExist(found) then
                    local objCoords = GetEntityCoords(found)
                    local dist = #(pCoords - objCoords)
                    if dist <= (Config.AutoDetectInteractDistance or 5.0) then
                        foundNear = true
                    end
                    local pos = GetOffsetFromEntityInWorldCoords(found, centerX, frontY, centerZ)
                    local heading = GetEntityHeading(found)
                    count = 1
                    newList[1] = {
                        x = pos.x,
                        y = pos.y,
                        z = pos.z,
                        cx = objCoords.x,
                        cy = objCoords.y,
                        cz = objCoords.z + 2.0,
                        rz = flip and (180.0 - heading) or (-heading),
                        sx = scaleX,
                        sy = scaleY,
                    }
                end
            end

            nearScreen = foundNear
            drawList = newList
            drawCount = count

            if drawCount > 0 then
                if not duiObj and not duiInitializing then
                    CreateThread(setupDuiTV)
                end
            elseif duiObj then
                destroyDuiTV()
            end
        end

        if Config.UseScaleform3D and sfHandle and drawCount > 0 then
            for i = 1, drawCount do
                local item = drawList[i]
                if isSphereVisible(item.cx, item.cy, item.cz, 6.5) then
                    drawScaleform(
                        sfHandle,
                        item.x, item.y, item.z,
                        0.0, 0.0, item.rz,
                        2.0, 2.0, 2.0,
                        item.sx, item.sy, 1.0,
                        2
                    )
                end
            end
            Wait(0)
        else
            Wait(500)
        end
    end
end)

-- =========================================================
-- SPAWN MÀN HÌNH TV TỪ CONFIG
-- =========================================================
local function spawnConfiguredScreens()
    for _, screen in ipairs(Config.Screens or {}) do
        if screen.spawn then
            lib.requestModel(Config.TVModel, 5000)
            local obj = CreateObjectNoOffset(
                Config.TVModel,
                screen.coords.x,
                screen.coords.y,
                screen.coords.z,
                false,
                false,
                false
            )
            if obj and obj ~= 0 then
                SetEntityHeading(obj, screen.coords.w or 0.0)
                FreezeEntityPosition(obj, true)
                SetEntityInvincible(obj, true)
                SetEntityAsMissionEntity(obj, true, true)
                spawnedScreens[#spawnedScreens + 1] = {
                    entity = obj,
                    interactDistance = screen.interactDistance or 5.5,
                }
            end
            SetModelAsNoLongerNeeded(Config.TVModel)
        end
    end
end

local function cleanupSpawnedScreens()
    for _, entry in ipairs(spawnedScreens) do
        if DoesEntityExist(entry.entity) then
            DeleteEntity(entry.entity)
        end
    end
    spawnedScreens = {}
end

-- =========================================================
-- YÊU CẦU QUAY & ĐỒNG BỘ HIỆU ỨNG TRÊN MÀN HÌNH
-- =========================================================
local function openWinPopup(rewardsList)
    if not rewardsList or #rewardsList == 0 then return end
    popupOpen = true
    SetNuiFocus(true, true)
    SendNUIMessage({
        action = 'openWinPopup',
        rewards = rewardsList,
        locale = Config.Locale,
    })
end

local function triggerSpin()
    if isSpinningLocal or requestingSpin or popupOpen then return end
    requestingSpin = true
    local res = lib.callback.await('hc_luckyweel:server:requestSpin', false)
    requestingSpin = false
    if not res then return end
    if res.reopenRewards then
        openWinPopup(res.reopenRewards)
        return
    end
    if not res.ok and res.message then
        lib.notify({
            title = 'Lucky Spin',
            description = res.message,
            type = 'error',
        })
    end
end

RegisterNetEvent('hc_luckyweel:client:startSpin', function(spinData)
    if not spinData then return end
    isSpinningLocal = true
    activeSpinId = spinData.spinId or (activeSpinId + 1)
    local thisSpinId = activeSpinId
    localActiveSpin = spinData
    localActiveSpinAt = GetGameTimer()

    if showingPrompt then
        lib.hideTextUI()
        showingPrompt = false
    end

    if duiObj and IsDuiAvailable(duiObj) then
        sendDui({
            action = 'startSpin',
            spinData = spinData,
            elapsedMs = 0,
        })
    end

    local isMySpin = (spinData.spinner == GetPlayerServerId(PlayerId()))
    local timings = spinData.stopTimings or Config.ReelStopTimings or { 2800, 4200, 5600 }

    -- Phát âm thanh quay hiện đại (Web Audio trên NUI, tự giảm âm lượng theo khoảng cách tới màn hình)
    local soundCfg = Config.Sound or { enabled = true, volume = 0.55, maxDistance = 25.0 }
    if soundCfg.enabled ~= false then
        local maxDist = soundCfg.maxDistance or 25.0
        local baseVol = soundCfg.volume or 0.55
        local finalVol = 0.0

        if isMySpin then
            finalVol = baseVol
        else
            local pCoords = GetEntityCoords(PlayerPedId())
            local minDist = 9999.0
            for i = 1, #spawnedScreens do
                local obj = spawnedScreens[i].entity
                if DoesEntityExist(obj) then
                    local d = #(pCoords - GetEntityCoords(obj))
                    if d < minDist then minDist = d end
                end
            end
            if minDist <= maxDist then
                local falloff = 1.0 - (minDist / maxDist)
                finalVol = baseVol * math.max(0.15, falloff)
            end
        end

        if finalVol > 0.01 then
            SendNUIMessage({
                action = 'playSpinAudio',
                timings = timings,
                rewards = spinData.rewards,
                volume = finalVol,
            })
        end
    end

    local finishMs = (timings[3] or 5600)
    CreateThread(function()
        Wait(finishMs + 750)
        if isMySpin and activeSpinId == thisSpinId then
            openWinPopup(spinData.rewards)
        end

        local cooldownMs = (Config.SpinCooldown or 2) * 1000
        Wait(math.max(0, cooldownMs - 750))
        if activeSpinId == thisSpinId then
            isSpinningLocal = false
            localActiveSpin = nil
        end
    end)
end)

-- =========================================================
-- VÒNG LẶP TƯƠNG TÁC PHÍM QUAY KHI ĐỨNG TRƯỚC MÀN HÌNH
-- =========================================================
CreateThread(function()
    local spinKey = Config.SpinKey or 22
    local keyLabel = (Config.Branding and Config.Branding.keyLabel) or 'SPACE'
    local promptText = (Config.Locale.promptSpin or '[%s] Quay thưởng'):format(keyLabel)

    while true do
        local ped = PlayerPedId()
        if nearScreen and not isSpinningLocal and not requestingSpin and not popupOpen and not IsPedInAnyVehicle(ped, false) and not IsEntityDead(ped) then
            if not showingPrompt then
                lib.showTextUI(promptText, { position = 'right-center', icon = 'fa-solid fa-rotate' })
                showingPrompt = true
            end

            if spinKey == 22 then
                DisableControlAction(0, 22, true)
                if IsDisabledControlJustPressed(0, 22) then
                    triggerSpin()
                end
            else
                if IsControlJustPressed(0, spinKey) then
                    triggerSpin()
                end
            end
            Wait(0)
        else
            if showingPrompt then
                lib.hideTextUI()
                showingPrompt = false
            end
            Wait(250)
        end
    end
end)

-- =========================================================
-- ĂN MỪNG + PHÁO HOA KHI TRÚNG ĐỒ HIẾM
-- =========================================================
RegisterNetEvent('hc_luckyweel:client:rareCelebration', function(data)
    if not data then return end
    local rareCfg = Config.RareAnnounce
    if not rareCfg or not rareCfg.enabled then return end

    local isMe = (data.spinner == GetPlayerServerId(PlayerId()))

    -- 1. Hành động ăn mừng cho người quay trúng
    if isMe and rareCfg.celebration and rareCfg.celebration.enabled then
        CreateThread(function()
            local ped = PlayerPedId()
            if IsPedInAnyVehicle(ped, false) or IsEntityDead(ped) then return end
            local dict = rareCfg.celebration.animDict or 'amb@world_human_cheering@male_a'
            local anim = rareCfg.celebration.animName or 'base'
            local duration = rareCfg.celebration.duration or 4500

            if lib.requestAnimDict(dict, 3000) then
                TaskPlayAnim(ped, dict, anim, 4.0, -4.0, duration, 49, 0.0, false, false, false)
                Wait(duration)
                StopAnimTask(ped, dict, anim, 2.0)
                RemoveAnimDict(dict)
            end
        end)
    end

    -- 2. Pháo hoa đồng bộ cho mọi người đứng trong tầm nhìn
    if rareCfg.fireworks and rareCfg.fireworks.enabled and data.coords then
        local center = vector3(data.coords.x, data.coords.y, data.coords.z)
        local viewDist = rareCfg.fireworks.viewDistance or 65.0
        if #(GetEntityCoords(PlayerPedId()) - center) > viewDist then return end

        CreateThread(function()
            local asset = 'scr_indep_fireworks'
            RequestNamedPtfxAsset(asset)
            local timeout = 0
            while not HasNamedPtfxAssetLoaded(asset) and timeout < 50 do
                Wait(50)
                timeout += 1
            end
            if not HasNamedPtfxAssetLoaded(asset) then return end

            local effects = {
                'scr_indep_firework_starburst',
                'scr_indep_firework_shotburst',
                'scr_indep_firework_fountain',
                'scr_indep_firework_trailburst',
            }

            local baseBursts = rareCfg.fireworks.bursts or 6
            local totalBursts = data.rarity == 'legendary' and math.ceil(baseBursts * 1.5) or baseBursts
            local radius = rareCfg.fireworks.radius or 4.0

            for i = 1, totalBursts do
                local angle = (i / totalBursts) * math.pi * 2.0 + (math.random() * 0.5)
                local dist = 1.5 + math.random() * radius
                local fxX = center.x + math.cos(angle) * dist
                local fxY = center.y + math.sin(angle) * dist
                local fxZ = center.z + 2.5 + math.random() * 4.5
                local fxName = effects[((i - 1) % #effects) + 1]
                local scale = data.rarity == 'legendary' and 1.15 or 0.9

                UseParticleFxAssetNextCall(asset)
                StartParticleFxNonLoopedAtCoord(
                    fxName,
                    fxX, fxY, fxZ,
                    0.0, 0.0, 0.0,
                    scale,
                    false, false, false
                )

                PlaySoundFromCoord(-1, 'Firework_Burst', fxX, fxY, fxZ, 'DLC_IND_FIREWORK_SOUNDS', false, 50, false)
                Wait(450 + math.random(0, 250))
            end

            RemoveNamedPtfxAsset(asset)
        end)
    end
end)

-- =========================================================
-- NUI CALLBACKS (POPUP NHẬN / BÁN PHẦN THƯỞNG)
-- =========================================================
RegisterNUICallback('claimReward', function(data, cb)
    local res = lib.callback.await('hc_luckyweel:server:claimReward', false, data.slotIndex, data.action)
    if res and res.message and res.message ~= '' then
        lib.notify({
            title = 'Lucky Spin',
            description = res.message,
            type = res.ok and 'success' or 'error',
        })
    end
    cb(res or { ok = false })
end)

RegisterNUICallback('closePopup', function(_, cb)
    popupOpen = false
    SetNuiFocus(false, false)
    cb({ ok = true })
end)

-- =========================================================
-- LỆNH TEST NHANH
-- =========================================================
if Config.EnableTestCommand then
    RegisterCommand('testspin', function()
        triggerSpin()
    end, false)
end

-- =========================================================
-- LIFECYCLE
-- =========================================================
AddEventHandler('onClientResourceStart', function(resName)
    if resName ~= GetCurrentResourceName() then return end
    spawnConfiguredScreens()
end)

AddEventHandler('onResourceStop', function(resName)
    if resName ~= GetCurrentResourceName() then return end
    if showingPrompt then
        lib.hideTextUI()
        showingPrompt = false
    end
    if popupOpen then
        SetNuiFocus(false, false)
        popupOpen = false
    end
    destroyDuiTV()
    cleanupSpawnedScreens()
end)

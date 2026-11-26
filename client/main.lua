local L = Config.Locales[Config.Locale] or Config.Locales.en
local ghosts = {}      -- [id] = { d = publicData, info = staffInfo|nil, born = ms, expire = ms, ped = entity|nil, gz = n }
local isStaff = false
local lastLookJson

local FREEMODE = { [GetHashKey('mp_m_freemode_01')] = true, [GetHashKey('mp_f_freemode_01')] = true }

local function loggedIn() return LocalPlayer.state.isLoggedIn == true end

-- Appearance capture / apply ---------------------------------------------
local function getHeadBlend(ped)
    local blob = string.rep('\0\0\0\0\0\0\0\0', 10)
    if not Citizen.InvokeNative(0x2746BD9D88C5C5D0, ped, blob, Citizen.ReturnResultAnyway()) then return nil end
    local a, _, b, _, c, _, d, _, e, _, f, _, sm, _, km, _, tm = string.unpack('<i4i4i4i4i4i4i4i4i4i4i4i4fi4fi4f', blob)
    return { a, b, c, d, e, f, sm, km, tm }
end

local function capture(ped)
    local look = { model = GetEntityModel(ped), comps = {}, props = {} }
    for i = 0, 11 do
        look.comps[i + 1] = { GetPedDrawableVariation(ped, i), GetPedTextureVariation(ped, i), GetPedPaletteVariation(ped, i) }
    end
    for i = 0, 7 do
        look.props[i + 1] = { GetPedPropIndex(ped, i), GetPedPropTextureIndex(ped, i) }
    end
    if FREEMODE[look.model] then
        look.blend = getHeadBlend(ped)
        look.hair = { GetPedHairColor(ped), GetPedHairHighlightColor(ped) }
        look.eye = GetPedEyeColor(ped)
        look.face, look.ov = {}, {}
        for i = 0, 19 do look.face[i + 1] = GetPedFaceFeature(ped, i) end
        for i = 0, 12 do
            local ok, val, ctype, c1, c2, op = GetPedHeadOverlayData(ped, i)
            look.ov[i + 1] = ok and { val, ctype, c1, c2, op } or false
        end
    end
    return look
end

local function applyLook(ped, look)
    if not look then return end
    if FREEMODE[look.model] then
        local hb = look.blend
        if hb then SetPedHeadBlendData(ped, hb[1], hb[2], hb[3], hb[4], hb[5], hb[6], hb[7] + 0.0, hb[8] + 0.0, hb[9] + 0.0, false) end
        for i, v in ipairs(look.face or {}) do SetPedFaceFeature(ped, i - 1, v + 0.0) end
        for i, o in ipairs(look.ov or {}) do
            if o then
                SetPedHeadOverlay(ped, i - 1, o[1], (o[5] or 1.0) + 0.0)
                SetPedHeadOverlayColor(ped, i - 1, o[2], o[3], o[4])
            end
        end
        if look.hair then SetPedHairColor(ped, look.hair[1], look.hair[2]) end
        if look.eye and look.eye >= 0 then SetPedEyeColor(ped, look.eye) end
    end
    for i, c in ipairs(look.comps or {}) do SetPedComponentVariation(ped, i - 1, c[1], c[2], c[3] or 0) end
    for i, p in ipairs(look.props or {}) do
        if p[1] and p[1] >= 0 then SetPedPropIndex(ped, i - 1, p[1], p[2] or 0, true) else ClearPedProp(ped, i - 1) end
    end
end

CreateThread(function() -- send the outfit snapshot only when it changed
    while true do
        Wait(Config.AppearanceCheckMs)
        if loggedIn() then
            local ok, look = pcall(capture, PlayerPedId())
            if ok then
                local enc = json.encode(look)
                if enc ~= lastLookJson then
                    lastLookJson = enc
                    TriggerServerEvent('ziks-exitalarm:look', look)
                end
            end
        end
    end
end)

-- Fight reporting (cosmetic flag only; the server decides what to do with it) ----
AddEventHandler('gameEventTriggered', function(name, args)
    if name ~= 'CEventNetworkEntityDamage' then return end
    local victim, attacker = args[1], args[2]
    local me = PlayerPedId()
    if not victim or not attacker or victim == attacker then return end
    if (victim == me and IsPedAPlayer(attacker)) or (attacker == me and IsPedAPlayer(victim)) then
        TriggerServerEvent('ziks-exitalarm:combat')
    end
end)

-- Ghost ped lifecycle -------------------------------------------------------
local function groundZ(d)
    local ok, gz = GetGroundZFor_3dCoord(d.x, d.y, d.z + 1.0, false)
    return ok and gz or (d.z - 1.0)
end

local function removePed(g)
    if g.ped and DoesEntityExist(g.ped) then DeleteEntity(g.ped) end
    g.ped = nil
end

local function spawnPed(g)
    local d = g.d
    local model = (d.look and d.look.model) or GetHashKey('mp_m_freemode_01')
    if not IsModelInCdimage(model) then model = GetHashKey('mp_m_freemode_01') end
    RequestModel(model)
    local t = GetGameTimer()
    while not HasModelLoaded(model) and GetGameTimer() - t < 3000 do Wait(0) end
    if not HasModelLoaded(model) or not ghosts[d.id] then return end
    g.gz = g.gz or groundZ(d)
    local ped = CreatePed(4, model, d.x, d.y, g.gz, d.h, false, false) -- local-only: no network entity, no server cost
    SetModelAsNoLongerNeeded(model)
    if not ped or ped == 0 then return end
    pcall(applyLook, ped, d.look)
    SetEntityAlpha(ped, Config.GhostAlpha, false)
    SetEntityCollision(ped, false, false)
    SetEntityInvincible(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedCanRagdoll(ped, false)
    SetPedKeepTask(ped, true)
    FreezeEntityPosition(ped, true)
    if Config.Scenario ~= '' then TaskStartScenarioInPlace(ped, Config.Scenario, 0, true) end
    g.ped = ped
end

local function addGhost(d, info)
    local now = GetGameTimer()
    local old = ghosts[d.id]
    if old then removePed(old) end
    ghosts[d.id] = { d = d, info = info, born = now - (d.age or 0) * 1000, expire = now + d.ttl, total = math.max(1, d.ttl + (d.age or 0) * 1000) }
end

-- Notifications go through ox_lib (soft dependency: falls back to the native feed ticker if ox_lib is not running).
local function notify(text, title, ntype)
    if GetResourceState('ox_lib') == 'started' then
        TriggerEvent('ox_lib:notify', { title = title or 'exitalarm', description = text, type = ntype or 'inform', position = 'top-right', duration = 6000 })
    else
        BeginTextCommandThefeedPost('STRING')
        AddTextComponentSubstringPlayerName('exitalarm: ' .. text)
        EndTextCommandThefeedPostTicker(false, false)
    end
end

local function clearAll()
    for id, g in pairs(ghosts) do removePed(g); ghosts[id] = nil end
end

RegisterNetEvent('ziks-exitalarm:ghost', function(d, info)
    addGhost(d, info)
    if info and (info.sev == 'midfight' or info.sev == 'combatlog' or (Config.NotifyCuffed and info.cuffed)) then -- staff are notified only about exits/crashes during a fight
        local sev = info.sev == 'combatlog' and 'error' or (info.sev == 'midfight' and 'warning' or 'inform')
        notify(('%s [%s] - %s %s'):format(info.char or info.name, info.sid, L.kind[info.kind] or info.kind, L.sev[info.sev] or '') .. (info.cuffed and (' · ' .. L.cuffed) or ''), 'exitalarm', sev)
    end
end)
RegisterNetEvent('ziks-exitalarm:remove', function(id)
    local g = ghosts[id]; if g then removePed(g); ghosts[id] = nil end
end)
RegisterNetEvent('ziks-exitalarm:clear', clearAll)
RegisterNetEvent('ziks-exitalarm:syncReply', function(list, infos, staff)
    isStaff = staff
    for _, d in ipairs(list) do addGhost(d, infos and infos[d.id] or nil) end
end)

CreateThread(function()
    while not loggedIn() do Wait(1000) end
    TriggerServerEvent('ziks-exitalarm:sync')
end)

local anyNear = false
CreateThread(function() -- slow loop: expiry + ped streaming
    while true do
        Wait(750)
        local me = GetEntityCoords(PlayerPedId())
        local now = GetGameTimer()
        local near = false
        for id, g in pairs(ghosts) do
            if now >= g.expire then
                removePed(g); ghosts[id] = nil
            else
                local dist = #(me - vector3(g.d.x, g.d.y, g.d.z))
                if dist <= Config.SpawnRadius then
                    if not g.ped then spawnPed(g) end
                elseif g.ped and dist > Config.SpawnRadius + 10.0 then
                    removePed(g)
                end
                if dist <= Config.StaffTextRadius then near = true end
            end
        end
        anyNear = near
    end
end)

-- 3D panel (native DrawRect/DrawText only) ----------------------------------------
-- Layout is written in 1080p pixels; `k` scales with distance. 
local PXW, PXH = 1 / 1920, 1 / 1080
local widthCache, heightCache = {}, {}
local function textW(text, scale) -- px
    local key = text .. '|' .. scale
    local w = widthCache[key]
    if w then return w end
    SetTextFont(4); SetTextScale(0.0, scale)
    BeginTextCommandGetWidth('STRING')
    AddTextComponentSubstringPlayerName(text)
    w = EndTextCommandGetWidth(true) / PXW
    widthCache[key] = w
    return w
end
local function textH(scale) -- px
    local h = heightCache[scale]
    if not h then h = GetRenderedCharacterHeight(scale, 4) / PXH; heightCache[scale] = h end
    return h
end

local P = { left = 0, top = 0, k = 1, fade = 1 } -- current panel: top-left in px relative to the anchor (bottom centre)
local function A(a) return math.floor(a * P.fade) end

local function rect(x, y, w, h, col, a)
    DrawRect((P.left + x + w / 2) * PXW * P.k, (P.top + y + h / 2) * PXH * P.k, w * PXW * P.k, h * PXH * P.k, col[1], col[2], col[3], A(a))
end
local function text(str, x, y, scale, col, a)
    SetTextFont(4); SetTextScale(0.0, scale * P.k)
    SetTextColour(col[1], col[2], col[3], A(a or 255))
    SetTextCentre(false); SetTextDropShadow()
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(str)
    EndTextCommandDisplayText((P.left + x) * PXW * P.k, (P.top + y) * PXH * P.k)
end
local function keycap(label, x, y, scale)
    local w = textW(label, scale) + 12
    local h = textH(scale) + 6
    rect(x, y, w, h, Config.Colors.accent, 130)
    rect(x, y, w, 1, Config.Colors.accent, 200); rect(x, y + h - 1, w, 1, Config.Colors.accent, 200)
    rect(x, y, 1, h, Config.Colors.accent, 200); rect(x + w - 1, y, 1, h, Config.Colors.accent, 200)
    text(label, x + 6, y + 2, scale, { 247, 201, 212 })
    return w, h
end

local function elapsedSec(g) return math.floor((GetGameTimer() - g.born) / 1000) end
local function userTime(g)
    local m = math.floor(elapsedSec(g) / 60)
    return m <= 0 and L.now or ('%d %s'):format(m, L.minu)
end
local function staffTime(g)
    local s = elapsedSec(g)
    return ('%d:%02d'):format(math.floor(s / 60), s % 60)
end
local function who(g) local i = g.info; return ('%s'):format(i.char or i.name), tostring(i.sid) end
local function detailOf(i)
    local d = L.kind[i.kind] or i.kind
    local sv = L.sev[i.sev] or ''
    if sv ~= '' then d = d .. ' · ' .. sv end
    if i.cuffed then d = d .. ' · ' .. L.cuffed end
    return d
end

-- sizing helpers: each style returns W,H first, then draws after anchoring
local function drawPanel(g, sv)
    local acc = Config.Colors.accent
    local i = g.info
    local name, idl, det, nameW, idW
    local W, H, HEAD = 250, 26, 26
    local right = sv and staffTime(g) or userTime(g)
    if sv then
        name, idl = who(g); det = detailOf(i)
        nameW = textW(name, 0.38); idW = textW(idl, 0.30) + 12
        W = math.max(W, 10 + nameW + 8 + idW + 10, 20 + textW(det, 0.28))
        H = HEAD + 8 + textH(0.38) + 5 + textH(0.28) + 9
    end
    P.left, P.top = -W / 2, -H
    rect(-1, -1, W + 2, H + 2, { 255, 255, 255 }, 34)
    rect(0, 0, W, H, { 14, 14, 16 }, 214)
    rect(0, 0, W, HEAD, acc, 46)
    text(L.publicU, 10, (HEAD - textH(0.30)) / 2 - 1, 0.30, acc)
    text(right, W - 10 - textW(right, 0.30), (HEAD - textH(0.30)) / 2 - 1, 0.30, Config.Colors.normal)
    if sv then
        local y = HEAD + 8
        text(name, 10, y, 0.38, { 255, 255, 255 })
        keycap(idl, 10 + nameW + 8, y + (textH(0.38) - textH(0.30)) / 2 - 3, 0.30)
        text(det, 10, y + textH(0.38) + 5, 0.28, (i.cuffed and Config.Colors.combatlog) or Config.Colors[i.sev] or Config.Colors.normal)
    end
end

CreateThread(function()
    while true do
        if not anyNear then Wait(500) else
            Wait(0)
            local me = GetEntityCoords(PlayerPedId())
                    local now = GetGameTimer()
            local order = {}
            for _, g in pairs(ghosts) do
                local d = g.d
                order[#order + 1] = { g = g, dist = #(me - vector3(d.x, d.y, d.z)) }
            end
            table.sort(order, function(a, b) return a.dist < b.dist end)
            for _, o in ipairs(order) do
                local g, dist = o.g, o.dist
                local d = g.d
                local staffView = isStaff and g.info
                local radius = staffView and Config.StaffTextRadius or Config.TextRadius
                if dist <= radius then
                    local k = math.max(Config.MinTextScale, 1.0 - (dist / radius) * (1.0 - Config.MinTextScale))
                    local fade = dist > radius * 0.75 and math.max(0.0, (radius - dist) / (radius * 0.25)) or 1.0
                    local baseZ = (g.gz or d.z - 1.0) + 2.25
                    local sev = (staffView and g.info.sev) or d.sev or 'normal'
                    local col = Config.Colors[sev] or Config.Colors.normal

                    if staffView and sev ~= 'normal' then -- severity chevron above the ghost
                        DrawMarker(2, d.x, d.y, baseZ - 0.1, 0.0, 0.0, 0.0, 180.0, 0.0, 0.0, 0.22, 0.22, 0.22,
                            col[1], col[2], col[3], math.floor(255 * fade), true, true, 2, false, nil, nil, false)
                    end

                    P.k, P.fade = k, fade
                    SetDrawOrigin(d.x, d.y, baseZ + (staffView and sev ~= 'normal' and 0.25 or 0.0), false)
                    drawPanel(g, staffView)
                    ClearDrawOrigin()
                end
            end
        end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then clearAll() end
end)

-- /exitlog: staff NUI (same design as the ziks-taxi admin panel) ------------------
-- Unrestricted client command on purpose: the server decides who is staff and every callback re-checks.
local logOpen = false

local function closeLog()
    if not logOpen then return end
    logOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
end

RegisterCommand('exitlog', function() TriggerServerEvent('ziks-exitalarm:logRequest') end, false)

RegisterNetEvent('ziks-exitalarm:logData', function(entries, refresh)
    if entries == nil then return notify(L.no_perm, nil, 'error') end
    if refresh then return SendNUIMessage({ action = 'data', entries = entries }) end
    logOpen = true
    SendNUIMessage({ action = 'open', locale = Config.Locale, entries = entries })
    SetNuiFocus(true, true)
end)

RegisterNetEvent('ziks-exitalarm:tpDone', function(text)
    closeLog()
    notify(text, nil, 'success')
end)

RegisterNetEvent('ziks-exitalarm:notice', function(text) notify(text, nil, 'error') end)

RegisterNUICallback('exitlogClose', function(_, cb) closeLog(); cb({}) end)
RegisterNUICallback('exitlogRefresh', function(_, cb) TriggerServerEvent('ziks-exitalarm:logRequest', true); cb({}) end)
RegisterNUICallback('exitlogTp', function(d, cb)
    if type(d) == 'table' and tonumber(d.id) then TriggerServerEvent('ziks-exitalarm:tpTo', math.floor(tonumber(d.id))) end
    cb({})
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and logOpen then SetNuiFocus(false, false) end
end)

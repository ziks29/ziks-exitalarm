local L = Config.Locales[Config.Locale] or Config.Locales.en

local snaps = {}   -- [src] = { coords = vector3, heading = n, t = os.time() }   (server-sampled)
local looks = {}   -- [src] = appearance table (client-reported, size-limited, cosmetic only)
local combat = {}  -- [src] = os.time() of last reported fight activity
local cuffs = {}   -- [src] = true if the character was handcuffed at the last sample (qbx metadata.ishandcuffed)
local combatLast = {} -- [src] = GetGameTimer() rate-limit
local ghosts = {}  -- ordered list of ghost records
local nextId = 0
local LOG_KEY = 'ziks_exitalarm:log'
local logs = {}        -- persistent exit log, oldest first: { id, t, name, char, sid, lic, kind, sev, reason, combatAgo, x, y, z, h }
do
    local raw = GetResourceKvpString(LOG_KEY)
    local ok, t = pcall(function() return raw and json.decode(raw) end)
    if ok and type(t) == 'table' then logs = t end
end
local function saveLog() SetResourceKvp(LOG_KEY, json.encode(logs)) end
local function logEntry(g)
    local last = logs[#logs]
    logs[#logs + 1] = {
        id = (last and last.id or 0) + 1, t = g.created, name = g.name, char = g.char, sid = g.sid, lic = g.lic,
        kind = g.kind, sev = g.sev, reason = g.reason, combatAgo = g.combatAgo, cuffed = g.cuffed or nil,
        x = g.coords.x, y = g.coords.y, z = g.coords.z, h = g.heading,
    }
    while #logs > Config.LogMax do table.remove(logs, 1) end
    saveLog()
end

local function isStaff(src)
    for _, ace in ipairs(Config.StaffAces) do
        if IsPlayerAceAllowed(src, ace) then return true end
    end
    return false
end

local function charName(src)
    local ok, res = pcall(function()
        local p = exports.qbx_core:GetPlayer(src)
        local ci = p and p.PlayerData and p.PlayerData.charinfo
        if ci then return (ci.firstname or '') .. ' ' .. (ci.lastname or '') end
    end)
    if ok and res and res:match('%S') then return res end
    return nil
end

-- Handcuff state lives in qbx PlayerData.metadata.ishandcuffed (set by pb_police_action).
local function readCuffed(src)
    local ok, res = pcall(function()
        local p = exports.qbx_core:GetPlayer(src)
        local md = p and p.PlayerData and p.PlayerData.metadata
        if md then return md.ishandcuffed and true or false end
    end)
    if ok then return res end -- true / false / nil (player object already gone)
end

local function license(src)
    return GetPlayerIdentifierByType(src, 'license') or 'n/a'
end

local function publicGhost(g)
    return {
        id = g.id, x = g.coords.x, y = g.coords.y, z = g.coords.z, h = g.heading,
        ttl = math.max(0, g.expires - os.time()) * 1000,
        age = os.time() - g.created,
        look = g.look,
        sev = Config.PublicShowsSeverity and g.sev or nil,
    }
end

local function staffInfo(g)
    return { id = g.id, name = g.name, char = g.char, sid = g.sid, kind = g.kind, sev = g.sev,
             combatAgo = g.combatAgo, reason = g.reason, cuffed = g.cuffed }
end

local function broadcastGhost(g)
    local pub = publicGhost(g)
    local info = staffInfo(g)
    for _, p in ipairs(GetPlayers()) do
        local s = tonumber(p)
        local staff = isStaff(s)
        TriggerClientEvent('ziks-exitalarm:ghost', s, pub, staff and info or nil)
    end
end

local function addGhost(g)
    nextId = nextId + 1
    g.id = nextId
    ghosts[#ghosts + 1] = g
    while #ghosts > Config.MaxGhosts do
        local old = table.remove(ghosts, 1)
        TriggerClientEvent('ziks-exitalarm:remove', -1, old.id)
    end
    broadcastGhost(g)
end

local function webhook(g)
    local url = GetConvar(Config.WebhookConvar, '')
    if url == '' then return end
    local content = ('**%s** (%s) [%s] — %s%s\nlicense: `%s`\ncoords: %.1f, %.1f, %.1f\nlast fight: %s%s')
        :format(g.name, g.char or '-', g.sid, g.kind, g.sev ~= 'normal' and (' / ' .. g.sev) or '',
            g.lic, g.coords.x, g.coords.y, g.coords.z,
            g.combatAgo and (g.combatAgo .. 's before drop') or 'none in window',
            g.cuffed and '\n**HANDCUFFED at disconnect**' or '')
    PerformHttpRequest(url, function() end, 'POST',
        json.encode({ username = 'ziks-exitalarm', content = content }),
        { ['Content-Type'] = 'application/json' })
end

-- Position: prefer the live server-side ped, fall back to the last sampled position.
local function liveOrCached(src)
    local ped = GetPlayerPed(src)
    if ped and ped ~= 0 then
        local c = GetEntityCoords(ped)
        if ExitAlarm.isValidCoords(c) then return c, GetEntityHeading(ped) end
    end
    local s = snaps[src]
    if s then return s.coords, s.heading end
end

local function buildGhost(src, reason, kind)
    local coords, heading = liveOrCached(src)
    if not coords then return nil end
    local ago = combat[src] and (os.time() - combat[src]) or nil
    local sev = ExitAlarm.severityOf(kind, ago, Config)
    local cuffed = readCuffed(src)
    if cuffed == nil then cuffed = cuffs[src] or false end -- qbx already dropped the player: use the last sample
    return {
        coords = vector3(coords.x, coords.y, coords.z), heading = heading or 0.0,
        look = looks[src], kind = kind, sev = sev, reason = tostring(reason or ''),
        name = GetPlayerName(src) or '?', char = charName(src), sid = src, lic = license(src),
        combatAgo = ago, cuffed = cuffed, created = os.time(), expires = os.time() + (Config.TTL[sev] or 120),
    }
end

AddEventHandler('playerDropped', function(reason)
    local src = source
    local kind = ExitAlarm.kindOf(reason, Config)
    if kind and Config.KindsEnabled[kind] and snaps[src] then -- snaps[src] only exists for spawned players
        local g = buildGhost(src, reason, kind)
        if g then
            addGhost(g)
            logEntry(g)
            webhook(g)
        end
    end
    snaps[src], looks[src], combat[src], combatLast[src], cuffs[src] = nil, nil, nil, nil, nil
end)

-- Authoritative position sampler (only for players with a valid ped = in the world).
CreateThread(function()
    while true do
        Wait(Config.PositionSampleMs)
        for _, p in ipairs(GetPlayers()) do
            local src = tonumber(p)
            local ped = GetPlayerPed(src)
            if ped and ped ~= 0 and looks[src] then -- looks[src] = client confirmed it is logged in
                local c = GetEntityCoords(ped)
                if ExitAlarm.isValidCoords(c) then
                    snaps[src] = { coords = c, heading = GetEntityHeading(ped), t = os.time() }
                    cuffs[src] = readCuffed(src) or false
                end
            end
        end
    end
end)

-- Expire ghosts server-side (late-joiner sync list).
CreateThread(function()
    while true do
        Wait(5000)
        local now = os.time()
        for i = #ghosts, 1, -1 do
            if ghosts[i].expires <= now then table.remove(ghosts, i) end
        end
    end
end)

RegisterNetEvent('ziks-exitalarm:look', function(look)
    local src = source
    if not ExitAlarm.validLook(look) then return end
    local enc = json.encode(look)
    if not enc or #enc > 6000 then return end
    looks[src] = look
end)

RegisterNetEvent('ziks-exitalarm:combat', function()
    local src = source
    local now = GetGameTimer()
    if combatLast[src] and now - combatLast[src] < Config.CombatReportMinMs then return end
    combatLast[src] = now
    combat[src] = os.time()
end)

RegisterNetEvent('ziks-exitalarm:sync', function()
    local src = source
    local staff = isStaff(src)
    local list, infos = {}, {}
    for _, g in ipairs(ghosts) do
        list[#list + 1] = publicGhost(g)
        if staff then infos[g.id] = staffInfo(g) end
    end
    TriggerClientEvent('ziks-exitalarm:syncReply', src, list, infos, staff, Config.Locale)
end)

-- Staff tools -------------------------------------------------------------
local function say(src, msg)
    if src == 0 then print('[ziks-exitalarm] ' .. msg) else
        TriggerClientEvent('chat:addMessage', src, { args = { 'exitalarm', msg } })
    end
end

local function teleportTo(src, e)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return end
    SetEntityCoords(ped, e.x, e.y, e.z, false, false, false, false)
    SetEntityHeading(ped, e.h or 0.0)
    return L.tp_done:format(e.char or e.name, e.sid, os.time() - e.t)
end

-- /tptoexit: staff teleport to the most recent exit place (from the persistent log, so it outlives the ghost).
RegisterCommand('tptoexit', function(src)
    if src == 0 then return say(src, 'in-game only') end
    if not isStaff(src) then return say(src, L.no_perm) end
    local e = logs[#logs]
    if not e then return say(src, L.tp_none) end
    local msg = teleportTo(src, e)
    if msg then TriggerClientEvent('ziks-exitalarm:tpDone', src, msg) end
end, false)

-- /exitlog panel data (newest first). Server decides staff; client command is unrestricted.
RegisterNetEvent('ziks-exitalarm:logRequest', function(refresh)
    local src = source
    if not isStaff(src) then return TriggerClientEvent('ziks-exitalarm:logData', src, nil) end
    local out = {}
    for i = #logs, 1, -1 do out[#out + 1] = logs[i] end
    TriggerClientEvent('ziks-exitalarm:logData', src, out, refresh and true or false)
end)

RegisterNetEvent('ziks-exitalarm:tpTo', function(id)
    local src = source
    if not isStaff(src) or type(id) ~= 'number' then return end
    for i = #logs, 1, -1 do
        if logs[i].id == id then
            local msg = teleportTo(src, logs[i])
            if msg then TriggerClientEvent('ziks-exitalarm:tpDone', src, msg) end
            return
        end
    end
    TriggerClientEvent('ziks-exitalarm:notice', src, L.tp_none)
end)

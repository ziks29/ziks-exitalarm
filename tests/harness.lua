-- Run: lua5.4 tests/harness.lua   (from the resource dir). Pure logic + mocked-native server flow.
local fails, n = 0, 0
local function eq(a, b, msg) n = n + 1; if a ~= b then fails = fails + 1; print(('FAIL %s: got %s expected %s'):format(msg, tostring(a), tostring(b))) end end

dofile('config.lua'); dofile('shared/classify.lua')
local C = Config
-- reason classification
eq(ExitAlarm.kindOf('Game crashed: GPU hang', C), 'crash', 'crash')
eq(ExitAlarm.kindOf('Timed out after 60 seconds.', C), 'timeout', 'timeout')
eq(ExitAlarm.kindOf('Exiting', C), 'quit', 'exiting')
eq(ExitAlarm.kindOf('Disconnected.', C), 'quit', 'disconnected')
eq(ExitAlarm.kindOf('Kicked: afk', C), 'kick', 'kick')
eq(ExitAlarm.kindOf('Server shutting down: restart', C), nil, 'ignore shutdown')
eq(ExitAlarm.kindOf(nil, C), 'quit', 'nil reason default')
-- severity boundaries
eq(ExitAlarm.severityOf('quit', C.CombatWindow, C), 'combatlog', 'quit at window edge')
eq(ExitAlarm.severityOf('quit', C.CombatWindow + 1, C), 'normal', 'quit just outside')
eq(ExitAlarm.severityOf('crash', 5, C), 'midfight', 'crash in fight')
eq(ExitAlarm.severityOf('timeout', 5, C), 'midfight', 'timeout in fight')
eq(ExitAlarm.severityOf('kick', 5, C), 'normal', 'kick not flagged')
eq(ExitAlarm.severityOf('quit', nil, C), 'normal', 'no combat')
-- coords validation
eq(ExitAlarm.isValidCoords({x=1.0,y=2.0,z=3.0}), true, 'valid')
eq(ExitAlarm.isValidCoords({x=0.0,y=0.0,z=0.0}), false, 'origin invalid')
eq(ExitAlarm.isValidCoords({x=0/0,y=1.0,z=1.0}), false, 'nan')
eq(ExitAlarm.isValidCoords({x=1e9,y=1.0,z=1.0}), false, 'huge')
eq(ExitAlarm.isValidCoords(nil), false, 'nil')

-- outfit validation
local okLook = {model=1, comps={{1,0,0},{2,1}}, props={{-1,-1}}, blend={0,0,0,0,0,0,0.5,0.5,0.0}, hair={1,2}, eye=3}
eq(ExitAlarm.validLook(okLook), true, 'valid look')
eq(ExitAlarm.validLook({model='x'}), false, 'model string')
eq(ExitAlarm.validLook({model=1, comps={{'a',0}}}), false, 'comp string')
eq(ExitAlarm.validLook({model=1, comps={{1,2,3,4}}}), false, 'comp too long')
eq(ExitAlarm.validLook({model=1, comps=string.rep('x',3)}), false, 'comps not table')
local big = {} for i=1,30 do big[i]={1,1} end
eq(ExitAlarm.validLook({model=1, comps=big}), false, 'too many comps')
eq(ExitAlarm.validLook({model=1, blend={1,2}}), false, 'short blend')
eq(ExitAlarm.validLook(nil), false, 'nil look')

-- server flow with mocked natives
local handlers, netHandlers, sent, cmds = {}, {}, {}, {}
local nuiCb = {}
local players, peds, now = {'5','7'}, {}, 1000
os.time = function() return now end
function vector3(x,y,z) return {x=x,y=y,z=z} end
local threads = {}
function CreateThread(f) threads[#threads+1] = f end
local waits = 0
function Wait() waits = waits + 1; if waits > 1 then error('__stop__') end end
function GetPlayers() return players end
function GetPlayerPed(s) return peds[s] or 0 end
function GetEntityCoords(p) return peds[p] end
function GetEntityHeading() return 90.0 end
function GetPlayerName(s) return 'P'..s end
function GetPlayerIdentifierByType() return 'license:abc' end
function IsPlayerAceAllowed(s) return s == 7 end
function GetCurrentResourceName() return 'ziks-exitalarm' end
function GetConvar() return '' end
function GetGameTimer() return now * 1000 end
function RegisterNetEvent(n, f) netHandlers[n] = f end
function RegisterCommand(n, f) cmds[n] = f end
function AddEventHandler(n, f) handlers[n] = f end
function RegisterNUICallback(n, f) nuiCb[n] = f end
function TriggerClientEvent(ev, tgt, ...) sent[#sent+1] = {ev=ev, tgt=tgt, a={...}} end

-- Mock json
json = { encode = function(t) return 'x' end }

-- Mock MySQL (globals: server/main.lua is dofile'd and resolves these via _G)
dbTables = {}
dbAutoId = 0
MySQL = {
    ready = function(f) f() end,
    insert = {},
    query = {
        await = function(sql, params)
            if sql:find('CREATE TABLE') then
                local tname = sql:match('CREATE TABLE IF NOT EXISTS ([%w_]+) %(')
                dbTables[tname] = dbTables[tname] or { columns = {}, data = {} }
                return true
            end
            if sql:find('INSERT INTO') then
                local tname = sql:match('INSERT INTO ([%w_]+)')
                dbTables[tname] = dbTables[tname] or { columns = {}, data = {} }
                dbAutoId = dbAutoId + 1
                local row = { id = dbAutoId }
                local i = 0
                for col in sql:match('%((.-)%) VALUES'):gmatch('[^,%s]+') do i = i + 1; row[(col:gsub('`',''))] = params[i] end
                table.insert(dbTables[tname].data, row)
                return dbAutoId
            end
            if sql:find('SELECT.*FROM.*ziks_exitalarm_log') then
                params = params or {}
                local all = {}
                for _, tbl in pairs(dbTables) do
                    if tbl.data then
                        for _, row in ipairs(tbl.data) do table.insert(all, row) end
                    end
                end
                table.sort(all, function(a,b) return (a.id or 0) < (b.id or 0) end)
                return all
            end
            if sql:find('DELETE FROM') then
                local tname = sql:match('DELETE FROM ([%w_]+)')
                dbTables[tname] = dbTables[tname] or { columns = {}, data = {} }
                local cutoff = params and tonumber(params[1])
                if cutoff then
                    local keep = {}
                    for _, row in ipairs(dbTables[tname].data) do
                        if tonumber(row.t or 0) >= cutoff then table.insert(keep, row) end
                    end
                    dbTables[tname].data = keep
                end
                return true
            end
            return {}
        end
    }
}

MySQL.insert.await = MySQL.query.await

-- Mock exports.qbx_core
exports = { qbx_core = { GetPlayer = function() return nil end } }

dofile('server/main.lua')

-- Kick off DB init (server listens to onResourceStart; mock fires it here)
handlers.onResourceStart('ziks-exitalarm')

peds[50] = {x=100.0,y=200.0,z=30.0}
-- player 5 never confirmed login (no look) -> no ghost
source = 5; handlers.playerDropped('Exiting')
local g0 = 0; for _, s in ipairs(sent) do if s.ev == 'ziks-exitalarm:ghost' then g0 = g0 + 1 end end
eq(g0, 0, 'no ghost for unspawned player')

local function runOnce(f) waits = 0; local ok, e = pcall(f); if not ok and not tostring(e):find('__stop__') then error(e) end end
local function ghostsSent(tgt) local o = {} for _, x in ipairs(sent) do if x.ev == 'ziks-exitalarm:ghost' and (tgt == nil or x.tgt == tgt) then o[#o+1] = x end end return o end

-- player 5 logs in: look + server ped, sampler runs
peds[5] = nil; players = {'5','7'}
local pedOf = { [5] = 51, [7] = 71 }
function GetPlayerPed(s) return pedOf[s] or 0 end
peds[51] = {x=100.0,y=200.0,z=30.0}; peds[71] = {x=1.0,y=2.0,z=3.0}
source = 5; netHandlers['ziks-exitalarm:look'](okLook)
source = 7; netHandlers['ziks-exitalarm:look'](okLook)
runOnce(threads[1]) -- position sampler
-- malformed look rejected, previous one kept
source = 5; netHandlers['ziks-exitalarm:look']({model='bad'})
-- fight 10s before quit
source = 5; netHandlers['ziks-exitalarm:combat']()
now = 1010; sent = {}
source = 5; handlers.playerDropped('Exiting')
local gs = ghostsSent(7)
eq(#gs, 1, 'staff got ghost'); eq(gs[1].a[1].sev, nil, 'public payload hides severity')
eq(gs[1].a[2].sev, 'combatlog', 'staff info has combatlog'); eq(gs[1].a[2].combatAgo, 10, 'combat secs')
eq(gs[1].a[1].ttl, 120000, 'ttl 2 min')
eq(gs[1].a[1].x, 100.0, 'position from live server ped')
local gs5 = ghostsSent(5); eq(gs5[1] and gs5[1].a[2], nil, 'non-staff gets no staff info')

-- crash outside the fight window: normal severity, position falls back to last sample
now = 2000; sent = {}
runOnce(threads[1])               -- sample 7 at (1,2,3)
source = 7; netHandlers['ziks-exitalarm:combat'](); now = 2100
pedOf[7] = nil                    -- ped already gone at drop time
handlers.playerDropped('Game crashed: x')
local gc = ghostsSent(5)
eq(#gc, 1, 'crash ghost broadcast'); eq(gc[1].a[1].x, 1.0, 'fallback to sampled position')
local gcs = ghostsSent(7); eq(gcs[1].a[2].sev, 'normal', 'crash 100s after fight = normal')
eq(gcs[1].a[2].kind, 'crash', 'kind crash')

-- server shutdown ignored
sent = {}; source = 5; runOnce(threads[1]); handlers.playerDropped('Server shutting down: restart')
eq(#ghostsSent(), 0, 'shutdown ignored')

-- disabled kind (kick) ignored
source = 7; pedOf[7] = 71; netHandlers['ziks-exitalarm:look'](okLook); runOnce(threads[1])
sent = {}; handlers.playerDropped('Kicked: afk'); eq(#ghostsSent(), 0, 'kick disabled')

-- cap: MaxGhosts enforced, oldest removed
Config.MaxGhosts = 2
sent = {}
for i = 1, 4 do source = 7; pedOf[7] = 71; netHandlers['ziks-exitalarm:look'](okLook); runOnce(threads[1]); handlers.playerDropped('Exiting') end
local removed = 0; for _, x in ipairs(sent) do if x.ev == 'ziks-exitalarm:remove' then removed = removed + 1 end end
eq(removed, 4, 'oldest ghosts removed past cap (2 existing + 4 new - cap 2)')
sent = {}; source = 7; netHandlers['ziks-exitalarm:sync'](); eq(#sent[1].a[1], 2, 'only MaxGhosts kept')

-- exit log: every ghost-worthy exit is persisted (newest last), capped at LogMax
-- MySQL-backed log (dbTables)
local allRows = {}
for _, tbl in pairs(dbTables) do
    for _, row in ipairs(tbl.data or {}) do table.insert(allRows, row) end
end
eq(#allRows >= 6, true, 'log saved to mysql')
local lastE = allRows[#allRows]
eq(lastE.kind, 'quit', 'log keeps kind')
eq(lastE.x, 1.0, 'log keeps coords')
eq(lastE.lic, 'license:abc', 'log keeps license')

-- in-memory logs cache (logs table)
local function logsFor(src) source = src; sent = {}; netHandlers['ziks-exitalarm:logRequest'](); return sent[1] end
local lr = logsFor(5); eq(lr.a[1], nil, 'non-staff gets no log (nil payload)')
lr = logsFor(7); eq(lr.ev, 'ziks-exitalarm:logData', 'staff gets log'); eq(lr.a[1][1].id > lr.a[1][#lr.a[1]].id, true, 'log newest first')

-- /tptoexit: staff only, teleports to the most recent exit
local tp = {}
function SetEntityCoords(ped, x, y, z) tp.ped, tp.x, tp.y, tp.z = ped, x, y, z end
function SetEntityHeading(ped, h) tp.h = h end
pedOf[5] = 51; tp = {}; cmds.tptoexit(5); eq(tp.ped, nil, 'non-staff cannot tptoexit')
cmds.tptoexit(0); eq(tp.ped, nil, 'console cannot tptoexit')
pedOf[7] = 71; sent = {}; cmds.tptoexit(7)
eq(tp.ped, 71, 'staff teleported'); eq(tp.x, 1.0, 'tp x = last exit'); eq(tp.y, 2.0, 'tp y'); eq(tp.z, 3.0, 'tp z'); eq(tp.h, 90.0, 'tp heading')
eq(sent[1].ev, 'ziks-exitalarm:tpDone', 'tp feedback event')
now = now + 100000; tp = {}; cmds.tptoexit(7); eq(tp.x, 1.0, 'tp works after ghost expiry window')

-- tp from the panel by log id
local firstId = allRows[1] and allRows[1].id
tp = {}; source = 5; netHandlers['ziks-exitalarm:tpTo'](firstId); eq(tp.ped, nil, 'non-staff cannot tp by id')
source = 7; netHandlers['ziks-exitalarm:tpTo'](firstId); eq(tp.ped, 71, 'staff tp by log id')
tp = {}; netHandlers['ziks-exitalarm:tpTo']('x'); eq(tp.ped, nil, 'bad id ignored')
tp = {}; netHandlers['ziks-exitalarm:tpTo'](99999); eq(tp.ped, nil, 'unknown id ignored')

-- removed commands
eq(cmds.exitalarm_test, nil, 'test command removed'); eq(cmds.exitalarm_clear, nil, 'clear command removed')

-- handcuffs: live qbx metadata wins; if qbx already dropped the player, the last 5 s sample is used
local cuffMeta = {}   -- [src] = true/false, nil = player object already gone
rawset(exports, 'qbx_core', { GetPlayer = function(_, src) if cuffMeta[src] ~= nil then return { PlayerData = { metadata = { ishandcuffed = cuffMeta[src] } } } end end })
Config.MaxGhosts = 30
local function dropWith(src, live, sampleCuff)
    pedOf[src] = pedOf[src] or 71; source = src; netHandlers['ziks-exitalarm:look'](okLook)
    cuffMeta[src] = sampleCuff; runOnce(threads[1])        -- sampler caches the cuff state
    cuffMeta[src] = live; sent = {}; handlers.playerDropped('Exiting')
    lastGhosts = sent; sent = {}; source = 7; netHandlers['ziks-exitalarm:logRequest']()
    local row = sent[1].a[1][1]; sent = lastGhosts
    return row
end
eq(dropWith(7, true, true).cuffed, true, 'cuffed (live metadata) is logged')
eq(dropWith(7, false, false).cuffed, nil, 'not cuffed is not flagged')
eq(dropWith(7, nil, true).cuffed, true, 'qbx player already gone: last sample used')
local gStaff = ghostsSent(7); eq(gStaff[1].a[2].cuffed, true, 'staff info carries cuffed flag')
eq(gStaff[1].a[1].cuffed, nil, 'public payload never carries cuffed')
cuffMeta[7] = nil

-- sync gives late joiners only live ghosts; staff get infos
sent = {}; source = 7; netHandlers['ziks-exitalarm:sync']()
eq(sent[1].ev, 'ziks-exitalarm:syncReply', 'sync reply'); eq(sent[1].a[3], true, 'staff flag')
sent = {}; source = 5; netHandlers['ziks-exitalarm:sync'](); eq(next(sent[1].a[2]), nil, 'non-staff sync has no infos')

print(('%d checks, %d failed'):format(n, fails)); os.exit(fails == 0 and 0 or 1)
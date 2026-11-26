-- Smoke test for client/main.lua with stubbed natives: staff/user panels draw, notifications only for fights, /exitlog NUI flow.
-- Run: lua5.4 tests/client_smoke.lua   (visuals are NOT covered)
local V = {}
V.__index = V
V.__sub = function(a, b) return setmetatable({ x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }, V) end
V.__len = function(a) return math.sqrt(a.x * a.x + a.y * a.y + a.z * a.z) end
function vector3(x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
dofile('config.lua'); dofile('shared/classify.lua')
setmetatable(_G, { __index = function(_, name) return function() return 0 end end })
Citizen = { InvokeNative = function() return false end, ReturnResultAnyway = function() return 0 end }
json = { encode = function() return '{}' end }
LocalPlayer = { state = { isLoggedIn = true } }
local t = 1000
function GetGameTimer() t = t + 16; return t end
function GetCurrentResourceName() return 'ziks-exitalarm' end
function GetResourceKvpString() return nil end
function GetEntityCoords() return vector3(0.0, 0.0, 0.0) end
function PlayerPedId() return 1 end
function GetGroundZFor_3dCoord() return true, 0.0 end
function GetHashKey(s) return #s end
function EndTextCommandGetWidth() return 0.05 end
function GetRenderedCharacterHeight() return 0.02 end
function IsPedAPlayer() return false end
local threads, net, cmds, rec = {}, {}, {}, { rect = 0, text = 0 }
function CreateThread(f) threads[#threads + 1] = f end
function Wait() end
function RegisterNetEvent(n, f) if f then net[n] = f end end
function AddEventHandler() end
function RegisterCommand(n, f) cmds[n] = f end
local srvEvents, notes, nuiMsgs, focus, nuiCb = {}, {}, {}, nil, {}
function TriggerServerEvent(n, ...) srvEvents[#srvEvents + 1] = { n = n, a = { ... } } end
function GetResourceState() return 'started' end
function TriggerEvent(n, d) if n == 'ox_lib:notify' then notes[#notes + 1] = d end end
function SendNUIMessage(m) nuiMsgs[#nuiMsgs + 1] = m end
function SetNuiFocus(a, b) focus = a end
function RegisterNUICallback(n, f) nuiCb[n] = f end
local rc = 0
function DrawRect() rec.rect = rec.rect + 1 end
function EndTextCommandDisplayText() rec.text = rec.text + 1 end
dofile('client/main.lua')

local fails = 0
local function try(name, f) local ok, e = pcall(f); if not ok then fails = fails + 1; print('ERR ' .. name .. ': ' .. tostring(e)) end end
local function stepWait(f)
    local n = 0
    local env = Wait
    Wait = function() n = n + 1; if n > 3 then error('__stop__') end end
    local ok, e = pcall(f); Wait = env
    if not ok and not tostring(e):find('__stop__') then error(e) end
end
local function check(c, msg) if not c then fails = fails + 1; print('FAIL ' .. msg) end end

-- removed commands stay removed
check(cmds.exitalarm_view == nil and cmds.exitalarm_style == nil and cmds.exitalarm_clear == nil and cmds.exitalarm_test == nil, 'old commands removed')
check(cmds.exitlog ~= nil, '/exitlog registered')

local ghost = { id = 1, x = 3.0, y = 0.0, z = 0.0, h = 0.0, ttl = 90000, age = 40 }
-- staff: panel draws, notification only for fight severities
net['ziks-exitalarm:syncReply']({ ghost }, { [1] = { id = 1, name = 'acct', char = 'John Marston', sid = 12, kind = 'quit', sev = 'combatlog' } }, true, 'ru')
for _, th in ipairs(threads) do try('thread', function() stepWait(th) end) end
rec.rect, rec.text = 0, 0
for _, th in ipairs(threads) do try('draw staff', function() stepWait(th) end) end
check(rec.rect > 0 and rec.text > 0, 'staff panel drew nothing')
print(('staff panel: rects=%d texts=%d'):format(rec.rect, rec.text))

notes = {}
net['ziks-exitalarm:ghost'](ghost, { id = 2, name = 'a', sid = 1, kind = 'quit', sev = 'normal' }); check(#notes == 0, 'no notification for a normal exit')
net['ziks-exitalarm:ghost'](ghost, { id = 3, name = 'a', sid = 1, kind = 'crash', sev = 'midfight' }); check(#notes == 1 and notes[1].type == 'warning', 'notification for crash in fight')
net['ziks-exitalarm:ghost'](ghost, { id = 4, name = 'a', sid = 1, kind = 'quit', sev = 'combatlog' }); check(#notes == 2 and notes[2].type == 'error', 'notification for quit in fight')
net['ziks-exitalarm:ghost'](ghost, { id = 5, name = 'a', sid = 1, kind = 'quit', sev = 'normal', cuffed = true }); check(#notes == 2, 'cuffed alone does not notify by default')
Config.NotifyCuffed = true
net['ziks-exitalarm:ghost'](ghost, { id = 6, name = 'a', sid = 1, kind = 'quit', sev = 'normal', cuffed = true }); check(#notes == 3, 'cuffed notifies when enabled')
Config.NotifyCuffed = false; notes = { 1, 2 }
net['ziks-exitalarm:ghost'](ghost, nil); check(#notes == 2, 'regular players are never notified')

-- /exitlog flow
cmds.exitlog(0, {}); check(srvEvents[#srvEvents].n == 'ziks-exitalarm:logRequest', 'exitlog asks server')
net['ziks-exitalarm:logData']({ { id = 1 } }, false)
check(focus == true and nuiMsgs[#nuiMsgs].action == 'open' and nuiMsgs[#nuiMsgs].entries[1].id == 1, 'exitlog opens NUI')
nuiCb.exitlogTp({ id = 5 }, function() end); check(srvEvents[#srvEvents].n == 'ziks-exitalarm:tpTo' and srvEvents[#srvEvents].a[1] == 5, 'tp callback')
nuiCb.exitlogTp({ id = 'x' }, function() end)
nuiCb.exitlogClose({}, function() end); check(focus == false and nuiMsgs[#nuiMsgs].action == 'close', 'close releases focus')
notes = {}; net['ziks-exitalarm:logData'](nil); check(#notes == 1 and notes[1].type == 'error', 'no-permission notice')

-- regular player: smaller user panel still draws within 5 m
net['ziks-exitalarm:clear']()
net['ziks-exitalarm:syncReply']({ ghost }, {}, false, 'ru')
for _, th in ipairs(threads) do try('thread', function() stepWait(th) end) end
rec.rect, rec.text = 0, 0
for _, th in ipairs(threads) do try('draw user', function() stepWait(th) end) end
check(rec.rect > 0, 'user panel drew nothing')
print(('user panel: rects=%d texts=%d'):format(rec.rect, rec.text))
print(fails == 0 and 'client smoke OK' or (fails .. ' errors')); os.exit(fails == 0 and 0 or 1)

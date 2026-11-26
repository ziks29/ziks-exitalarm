-- Pure helpers (no natives) so they can be unit-tested outside the game.
ExitAlarm = ExitAlarm or {}

local function containsAny(text, list)
    for _, p in ipairs(list or {}) do
        if text:find(p, 1, true) then return true end
    end
    return false
end

-- returns kind ('crash'|'timeout'|'quit'|'kick') or nil when the drop must be ignored (server shutdown etc.)
function ExitAlarm.kindOf(reason, cfg)
    local r = tostring(reason or ''):lower()
    if containsAny(r, cfg.IgnoreReasons) then return nil end
    for _, rule in ipairs(cfg.ReasonKinds) do
        if containsAny(r, rule.patterns) then return rule.kind end
    end
    return cfg.DefaultKind
end

-- severity: 'combatlog' (voluntary quit in a fight), 'midfight' (crash/timeout in a fight), else 'normal'
function ExitAlarm.severityOf(kind, secsSinceCombat, cfg)
    local inCombat = secsSinceCombat ~= nil and secsSinceCombat <= cfg.CombatWindow
    if not inCombat then return 'normal' end
    if kind == 'quit' then return 'combatlog' end
    if kind == 'crash' or kind == 'timeout' then return 'midfight' end
    return 'normal'
end

function ExitAlarm.isValidCoords(c)
    if type(c) ~= 'table' and type(c) ~= 'vector3' then return false end
    local x, y, z = c.x, c.y, c.z
    if type(x) ~= 'number' or type(y) ~= 'number' or type(z) ~= 'number' then return false end
    if x ~= x or y ~= y or z ~= z then return false end -- NaN
    if x == 0.0 and y == 0.0 then return false end       -- invalid / not spawned
    return math.abs(x) < 20000 and math.abs(y) < 20000 and math.abs(z) < 3000
end

local function numList(t, maxLen, minInner, maxInner)
    if t == nil then return true end
    if type(t) ~= 'table' or #t > maxLen then return false end
    for _, row in ipairs(t) do
        if row ~= false then
            if type(row) == 'number' then
                if row ~= row then return false end
            elseif type(row) ~= 'table' or #row < (minInner or 0) or #row > (maxInner or 9) then
                return false
            else
                for _, v in ipairs(row) do if type(v) ~= 'number' or v ~= v then return false end end
            end
        end
    end
    return true
end

-- Client-supplied outfit is re-broadcast to every client and fed into natives: check its shape.
function ExitAlarm.validLook(look)
    if type(look) ~= 'table' or type(look.model) ~= 'number' then return false end
    if not numList(look.comps, 12, 2, 3) or not numList(look.props, 8, 1, 2) then return false end
    if not numList(look.face, 20) or not numList(look.ov, 13, 4, 5) then return false end
    if look.blend ~= nil and (type(look.blend) ~= 'table' or #look.blend ~= 9) then return false end
    if look.blend and not numList({ look.blend }, 1, 9, 9) then return false end
    if look.hair ~= nil and not numList({ look.hair }, 1, 2, 2) then return false end
    if look.eye ~= nil and type(look.eye) ~= 'number' then return false end
    return true
end

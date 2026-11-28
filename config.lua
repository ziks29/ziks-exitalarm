Config = {}

Config.Locale = 'ru' -- 'en' | 'ru'
Config.LogMax = 200  -- exits kept in the /exitlog history (persistent, MySQL)

-- Database table name (prefix is applied automatically by oxmysql if configured)
Config.DBTable = 'ziks_exitalarm_log'

-- Staff layer (name, ID, reason, severity). ACE names, any match = staff.
Config.StaffAces = { 'ziks-exitalarm.staff', 'command' }

-- Server samples every player's real position (authoritative; client coords are never trusted).
Config.PositionSampleMs = 5000
-- Clients send their outfit snapshot only when it changed (checked this often).
Config.AppearanceCheckMs = 10000

-- Lifetime in seconds per drop kind / severity.
Config.TTL = { normal = 120, midfight = 120, combatlog = 120 }
Config.MaxGhosts = 30

-- Reason matching (lower-case substring). First kind that matches wins, order below.
Config.IgnoreReasons = { 'server shutting down', 'server restarting', 'resource' }
Config.ReasonKinds = {
    { kind = 'crash',   patterns = { 'crash' } },
    { kind = 'timeout', patterns = { 'timed out', 'timeout', 'connection lost' } },
    { kind = 'kick',    patterns = { 'kicked', 'banned' } },
    { kind = 'quit',    patterns = { 'exiting', 'disconnected', 'quit', 'left' } },
}
Config.DefaultKind = 'quit'
Config.KindsEnabled = { crash = true, timeout = true, quit = true, kick = false }

-- Combat: player dealt or took damage from another ped within this many seconds before drop.
Config.CombatWindow = 30
Config.NotifyCuffed = false -- true: also send the staff toast when a handcuffed player exits (marked red in /exitlog either way)
Config.CombatReportMinMs = 1000

-- Ghost visuals (everyone nearby)
Config.GhostAlpha = 160
Config.SpawnRadius = 80.0   -- ghost ped exists only inside this radius
Config.TextRadius = 5.0     -- regular players see text only this close
Config.StaffTextRadius = 40.0
Config.PublicShowsSeverity = false -- RP: regular players never learn crash vs combat-log
Config.MinTextScale = 0.6  -- panel shrinks with distance down to this factor
Config.Scenario = ''        -- optional idle scenario, e.g. 'WORLD_HUMAN_STAND_IMPATIENT'

Config.Colors = { -- r,g,b 
    accent    = { 240, 182, 196 },
    normal    = { 185, 185, 190 },
    midfight  = { 255, 90, 106 },
    combatlog = { 255, 90, 106 },
}

-- Discord webhook: set in server.cfg:  set ziks_exitalarm_webhook "https://discord.com/api/webhooks/..."
Config.WebhookConvar = 'ziks_exitalarm_webhook'

Config.Locales = {
    en = {
        public = 'Connection lost', publicU = 'CONNECTION LOST', subUser = 'Player left the server', minu = 'min', minU = 'MIN', ago = '%d min ago', now = 'just now',
        kind = { crash = 'Crashed', timeout = 'Timed out', quit = 'Left', kick = 'Kicked' },
        sev = { normal = '', midfight = 'in fight', combatlog = 'COMBAT LOG' }, cuffed = 'HANDCUFFED',
        tp_done = 'Teleported to exit: %s [%s], %ss ago', tp_none = 'No exits recorded yet', no_perm = 'No permission',
    },
    ru = {
        public = 'Потеря связи', publicU = 'ПОТЕРЯ СВЯЗИ', subUser = 'Игрок покинул сервер', minu = 'мин', minU = 'МИН', ago = '%d мин назад', now = 'только что',
        kind = { crash = 'Краш', timeout = 'Таймаут', quit = 'Выход', kick = 'Кик' },
        sev = { normal = '', midfight = 'в бою', combatlog = 'КОМБАТ-ЛОГ' }, cuffed = 'В НАРУЧНИКАХ',
        tp_done = 'Телепорт к выходу: %s [%s], %s с назад', tp_none = 'Выходов пока нет', no_perm = 'Нет прав',
    },
}

fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'ziks-exitalarm'
author 'ziks'
description 'Leaves a ghost ped where a player crashed or disconnected (staff layer for reason/combat-log)'
version '0.1.0'

shared_scripts { 'config.lua', 'shared/classify.lua', '@ox_lib/init.lua' }
ui_page 'html/index.html'
files { 'html/index.html', 'html/style.css', 'html/app.js' }

client_script 'client/main.lua'
server_scripts { '@oxmysql/lib/MySQL.lua', 'server/main.lua' }

dependency '/onesync'
dependency 'oxmysql'

-- ox_lib is optional (notifications); resource does not depend on it hard.

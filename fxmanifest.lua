fx_version 'cerulean'
game 'gta5'

lua54 'yes'

author 'hc_luckyweel'
description ''
version '1.0.0'

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/style.css',
    'html/app.js',
    'html/tv.html',
    'html/tv.css',
    'html/tv.js',
}

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

client_scripts {
    'client/main.lua',
}

server_scripts {
    'server/main.lua',
}

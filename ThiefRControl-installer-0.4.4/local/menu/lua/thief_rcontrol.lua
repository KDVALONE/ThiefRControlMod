-- Thief RControl 0.4.4: UI for the independent in-game speed runtime.
thief_rcontrol = {}
local debug_enabled = false
local function trace(message)
    if debug_enabled then print(message) end
end
trace('[ThiefRControl] local UI script loaded: 0.4.4')
local bindings = {
    {command="+trc_run", ru="Бег / ходьба: удержание", en="Run / walk: hold opposite mode"},
    {command="+trc_creep", ru="Медленный шаг: удержание", en="Slow step: hold"},
    {command="creepon", ru="Замедление: переключатель", en="Slow down: toggle"}
}

local function escape(value)
    local s = tostring(value)
    s = s:gsub('&', '&amp;'):gsub('<', '&lt;'):gsub('>', '&gt;')
    return s:gsub('"', '&quot;')
end

local function is_our_mod(name)
    local s = string.lower(tostring(name or ''))
    if s:sub(1, 1) == '*' then return false end
    s = s:gsub('^kpf:/mods/', ''):gsub('^mods/', '')
    s = s:gsub('%.kpf$', ''):gsub('%.zip$', '')
    return s == 'thief_rcontrol'
end

function thief_rcontrol.on_show(doc)
    local host = doc:GetElementById('thief_rcontrol_rows')
    local probe = doc:GetElementById('thief_rcontrol_probe')
    if not host or not probe then return end
    local enabled = false
    local ok, problem = pcall(function()
        -- The empty selection refreshes the native list without enabling a mod.
        shock2.mods_enable('')
        rmlui.contexts.main:Update()
        for _, entry in ipairs(probe:GetElementsByTagName('span')) do
            if is_our_mod(entry.attributes.modname) and entry:IsClassSet('enabled') then
                enabled = true
                break
            end
        end
    end)
    if not ok then
        print('[ThiefRControl] failed to read native Mods list: ' .. tostring(problem))
        host.inner_rml = '<options_header>RControl: open Extras - Mods, then reopen this page.</options_header>'
        host:SetAttribute('data-rcontrol-state', '')
        return
    end
    local lang = 'en'
    local lang_ok, current = pcall(kex.cvar_get, 'g_language')
    if lang_ok and tostring(current):lower() == 'ru' then lang = 'ru' end
    local state = (enabled and 'on:' or 'off:') .. lang
    thief_rcontrol.enabled = enabled
    if host.attributes['data-rcontrol-state'] == state then return end
    host.inner_rml = ''
    host:SetAttribute('data-rcontrol-state', state)
    trace('[ThiefRControl] bindings page state: ' .. state)
    if not enabled then return end

    local existing = {}
    for _, widget in ipairs(doc:GetElementsByTagName('shock2_bind')) do
        local command = widget.attributes.command
        if command then existing[command] = true end
    end
    local parts = {'<options_header>Thief RControl 0.4.4</options_header>'}
    for _, row in ipairs(bindings) do
        if not existing[row.command] then
            parts[#parts + 1] = '<shock2_bind filter="kbm" label="' .. escape(row[lang])
                .. '" command="' .. escape(row.command) .. '" />'
        end
    end
    parts[#parts + 1] = '<options_header>$options:keyboardBindings</options_header>'
    host.inner_rml = table.concat(parts, '\n')
end

function thief_rcontrol.reset_all(original_page)
    local page = original_page
    if thief_rcontrol.enabled then
        -- ResetAll loads but does not Show its reference document.
        -- This reference has all native widgets statically, with no Lua/template.
        page = 'mods/thief_rcontrol/reset-defaults.rml'
    end
    trace('[ThiefRControl] reset all: ' .. tostring(page))
    thief.meta_snd_play('select')
    shock2.binds_resetall(page)
    thief.save_config()
    kex.reload_all_documents()
end

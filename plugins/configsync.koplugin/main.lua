-- Change this in your fork, then run build.sh.
local REPO = "MoXcz/koreader-config"
local BASE_URL = "https://raw.githubusercontent.com/" .. REPO .. "/main/"

local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Device = require("device")
local Dispatcher = require("dispatcher")
local InfoMessage = require("ui/widget/infomessage")
local JSON = require("json")
local LuaSettings = require("luasettings")
local NetworkMgr = require("ui/network/manager")
local Trapper = require("ui/trapper")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local http = require("socket.http")
local ltn12 = require("ltn12")
local sha256 = require("ffi/sha2").sha256
local socketutil = require("socketutil")
local util = require("util")

-- The manifest can only write inside these folders, never to settings or books.
local ALLOWED = { fonts = true, styletweaks = true, patches = true, icons = true, plugins = true }

-- Sections of settings.json that only apply to one platform.
local PLATFORMS = {
	android = Device.isAndroid,
	kindle = Device.isKindle,
	kobo = Device.isKobo,
	pocketbook = Device.isPocketBook,
	remarkable = Device.isRemarkable,
}

local ConfigSync = WidgetContainer:extend({
	name = "configsync",
	is_doc_only = false,
})

local function isSafe(path)
	return ALLOWED[path:match("^([^/]+)/")] and not path:find("..", 1, true)
end

local function download(path)
	local chunks = {}
	local url = BASE_URL .. path:gsub("[^%w/._-]", function(c)
		return ("%%%02X"):format(c:byte())
	end)
	socketutil:set_timeout(socketutil.FILE_BLOCK_TIMEOUT, socketutil.FILE_TOTAL_TIMEOUT)
	local ok, code = http.request({ url = url, sink = ltn12.sink.table(chunks) })
	socketutil:reset_timeout()
	if not ok or code ~= 200 then
		error(("%s: %s"):format(path, tostring(code)), 0)
	end
	return table.concat(chunks)
end

local function localHash(file)
	local content = util.readFromFile(file, "rb")
	return content and sha256(content)
end

local function write(file, content)
	util.makePath((util.splitFilePathName(file)))
	-- Rename into place, so an interruption never leaves half a file.
	local ok, err = util.writeToFile(content, file .. ".tmp")
	if ok then
		ok, err = os.rename(file .. ".tmp", file)
	end
	if not ok then
		error(tostring(err), 0)
	end
end

-- JSON keys are always strings, but some KOReader tables use numbers.
local function restoreNumericKeys(value)
	if type(value) ~= "table" then
		return value
	end
	local result = {}
	for key, item in pairs(value) do
		result[tonumber(key) or key] = restoreNumericKeys(item)
	end
	return result
end

-- Adds new to old without changing either. Lists are replaced as a whole.
local function merge(old, new)
	if type(old) ~= "table" or type(new) ~= "table" or next(new) == nil or old[1] ~= nil or new[1] ~= nil then
		return new
	end
	local result = {}
	for key, value in pairs(old) do
		result[key] = value
	end
	for key, value in pairs(new) do
		result[key] = merge(old[key], value)
	end
	return result
end

-- Returns how many values changed.
local function apply(store, values)
	local changed = 0
	for key, value in pairs(values) do
		local old = store:readSetting(key)
		local merged = merge(old, value)
		if not util.tableEquals({ old }, { merged }) then
			store:saveSetting(key, merged)
			changed = changed + 1
		end
	end
	if changed > 0 then
		store:flush()
	end
	return changed
end

local function applySettings()
	local json = restoreNumericKeys(JSON.decode(download("settings.json")))
	local wanted = json.all or {}
	for name, isPlatform in pairs(PLATFORMS) do
		if isPlatform(Device) then
			wanted = merge(wanted, json[name] or {})
		end
	end
	local changed, main = 0, {}
	for key, value in pairs(wanted) do
		if key:match("^settings/.+%.lua$") then
			if key:find("..", 1, true) then
				error("Path not allowed: " .. key, 0)
			end
			local file = DataStorage:getFullDataDir() .. "/" .. key
			-- Without the file, the plugin that owns it is not set up here.
			if util.fileExists(file) then
				changed = changed + apply(LuaSettings:open(file), value)
			end
		else
			main[key] = value
		end
	end
	return changed + apply(G_reader_settings, main)
end

local function sync()
	local root = DataStorage:getFullDataDir() .. "/"
	local pending = {}
	Trapper:info("Checking for changes…")
	for hash, path in download("manifest.txt"):gmatch("(%x+)  ([^\r\n]+)") do
		if not isSafe(path) then
			error("Path not allowed: " .. path, 0)
		end
		if localHash(root .. path) ~= hash then
			table.insert(pending, { hash = hash, path = path })
		end
	end
	for i, file in ipairs(pending) do
		Trapper:info(("Downloading %d of %d\n%s"):format(i, #pending, file.path))
		local content = download(file.path)
		-- GitHub can serve an old copy for a few minutes after a push.
		if sha256(content) ~= file.hash then
			error(file.path .. " does not match the manifest. Try again in 5 minutes.", 0)
		end
		write(root .. file.path, content)
	end
	return #pending, applySettings()
end

function ConfigSync:init()
	self:onDispatcherRegisterActions()
	self.ui.menu:registerToMainMenu(self)
end

-- Makes it available to gestures, profiles and plugins with shortcuts.
function ConfigSync:onDispatcherRegisterActions()
	Dispatcher:registerAction("configsync", {
		category = "none",
		event = "ConfigSync",
		title = "Config sync",
		general = true,
	})
end

function ConfigSync:addToMainMenu(menu_items)
	menu_items.configsync = {
		text = "Config sync",
		sorting_hint = "more_tools",
		callback = function()
			self:onConfigSync()
		end,
	}
end

function ConfigSync:onConfigSync()
	NetworkMgr:runWhenOnline(function()
		self:closeBook()
		self:run()
	end)
	return true
end

-- An open book saves its own copy of some settings when it closes, over the synced ones.
function ConfigSync:closeBook()
	if self.ui.document then
		local file = self.ui.document.file
		self.ui.menu:onTapCloseMenu()
		self.ui:onClose()
		self.ui:showFileManager(file)
	end
end

function ConfigSync:run()
	Trapper:wrap(function()
		local ok, files, settings = pcall(sync)
		Trapper:clear()
		-- Only acts if this sync had to turn Wi-Fi on.
		NetworkMgr:afterWifiAction()
		if not ok then
			UIManager:show(InfoMessage:new({ text = "Sync failed\n" .. tostring(files), icon = "notice-warning" }))
		elseif files + settings == 0 then
			UIManager:show(InfoMessage:new({ text = "Already up to date." }))
		else
			UIManager:show(ConfirmBox:new({
				text = ("Updated %d files and %d settings. Restart KOReader to use them?"):format(files, settings),
				ok_text = "Restart",
				ok_callback = function()
					UIManager:restartKOReader()
				end,
			}))
		end
	end)
end

return ConfigSync

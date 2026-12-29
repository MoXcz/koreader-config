-- Change this in your fork, then run build.sh.
local REPO = "MoXcz/koreader-config"
local BASE_URL = "https://raw.githubusercontent.com/" .. REPO .. "/main/"

local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Device = require("device")
local InfoMessage = require("ui/widget/infomessage")
local JSON = require("json")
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

local function applySettings()
	local settings = JSON.decode(download("settings.json"))
	local sections = { "all" }
	for name, isPlatform in pairs(PLATFORMS) do
		if isPlatform(Device) then
			table.insert(sections, name)
		end
	end
	local changed = 0
	for _, section in ipairs(sections) do
		for key, value in pairs(restoreNumericKeys(settings[section] or {})) do
			if not util.tableEquals({ G_reader_settings:readSetting(key) }, { value }) then
				G_reader_settings:saveSetting(key, value)
				changed = changed + 1
			end
		end
	end
	G_reader_settings:flush()
	return changed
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
	self.ui.menu:registerToMainMenu(self)
end

function ConfigSync:addToMainMenu(menu_items)
	menu_items.configsync = {
		text = "Config sync",
		sorting_hint = "more_tools",
		callback = function()
			NetworkMgr:runWhenOnline(function()
				self:closeBook()
				self:run()
			end)
		end,
	}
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

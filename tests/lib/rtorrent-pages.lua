-- run one luci-app-rtorrent CBI page with stubbed LuCI and rtorrent: arg[1]
-- page file, arg[2] common.lua, arg[3] page argument (torrent hash); print
-- the form title and the name column of the first table
local page, common_file, page_arg = arg[1], arg[2], arg[3]
local EVIL = "<img src=x onerror=alert(1)>&"
local function cham() return setmetatable({}, { __index = function(t, k) return function() return cham() end end, __call = function() return cham() end }) end
for _, m in ipairs({"socket.http", "ssl.https", "ssl", "ltn12", "nixio.fs"}) do package.preload[m] = function() return {} end end
package.preload["luci.dispatcher"] = function() return { build_url = function(p) return "/cgi-bin/luci/" .. p end } end
package.preload["luci.jsonc"] = function() return { parse = function() return nil end } end
package.preload["luci.model.cbi.rtorrent.common"] = assert(loadfile(common_file))
package.preload["luci.model.cbi.rtorrent.string"] = assert(loadfile((common_file:gsub("common%.lua$", "string.lua"))))
nixio = { fs = { stat = function() return nil end }, bin = { b64encode = function(s) return "B64" end } }
package.preload["nixio"] = function() return nixio end
package.preload["rtorrent"] = function() return {
	batchcall = function() return { name = EVIL, base_path = "/mnt/x", custom1 = "", ["timestamp.started"] = 0, ["timestamp.finished"] = 0 } end,
	multicall = function(p)
		if p == "d." then return { { hash = "AB12", name = EVIL, size_bytes = 1, bytes_done = 1, hashing = 0, state = 1, complete = 1, is_open = 1, is_active = 1,
			custom1 = "", custom2 = "/x.png", down_rate = 0, up_rate = 0, ratio = 0, peers_accounted = 0, peers_complete = 0, ["timestamp.finished"] = 0, ["timestamp.started"] = 0, priority = 1, message = "" } } end
		if p == "f." then return { { path = EVIL .. "/f.txt", path_depth = 2, path_components = { EVIL, "f" .. EVIL .. ".txt" }, size_bytes = 1,
			size_chunks = 1, completed_chunks = 1, priority = 1, frozen_path = "/mnt/x/f" } } end
		return {}
	end,
	call = function() end } end
getmetatable("").__mod = function(a, b) return string.format(a, unpack(type(b) == "table" and b or { b })) end
luci = { dispatcher = { context = { authuser = "root" }, build_url = function(p) return "/cgi-bin/luci/" .. p end } }
translate = function(s) return s end
FORM_VALID = 1
local rows
SimpleForm = function(_, title) print("title " .. tostring(title))
	return setmetatable({ section = function(_, _, l) rows = rows or l; return cham() end }, { __index = function() return function() return cham() end end }) end
Table, DummyValue, Value, ListValue, Flag, Button, AbstractValue = cham(), cham(), cham(), cham(), cham(), cham(), {}
arg = { page_arg }
dofile(page)
for _, r in ipairs(rows or {}) do print("name " .. tostring(r.name)) end

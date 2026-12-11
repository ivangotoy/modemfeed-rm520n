-- run one luci-app-rtorrent CBI page with stubbed LuCI and rtorrent: arg[1]
-- page file, arg[2] common.lua, arg[3] page argument (torrent hash); print
-- the form title and the name column of the first table. With arg[4] (a
-- path) that path is the file and base path of the torrent, base64 is
-- real, and the form's cancel ("Download all") prints its redirect.
-- arg[5] (optional) is a Lua file run before the page; a global after()
-- it defines runs after the page.
local page, common_file, page_arg, data_path, pre = arg[1], arg[2], arg[3], arg[4], arg[5]
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function b64encode(s)
	return ((s:gsub(".", function(x)
		local r, b = "", x:byte()
		for i = 8, 1, -1 do r = r .. (b % 2 ^ i - b % 2 ^ (i - 1) > 0 and "1" or "0") end
		return r
	end) .. "0000"):gsub("%d%d%d?%d?%d?%d?", function(x)
		if #x < 6 then return "" end
		local c = 0
		for i = 1, 6 do c = c + (x:sub(i, i) == "1" and 2 ^ (6 - i) or 0) end
		return B64:sub(c + 1, c + 1)
	end) .. ({ "", "==", "=" })[#s % 3 + 1])
end
local EVIL = "<img src=x onerror=alert(1)>&"
local function cham() return setmetatable({}, { __index = function(t, k) return function() return cham() end end, __call = function() return cham() end }) end
for _, m in ipairs({"socket.http", "ssl.https", "ssl", "ltn12", "nixio.fs"}) do package.preload[m] = function() return {} end end
package.preload["luci.dispatcher"] = function() return { build_url = function(p) return "/cgi-bin/luci/" .. p end } end
package.preload["luci.jsonc"] = function() return { parse = function() return nil end } end
package.preload["luci.model.cbi.rtorrent.common"] = assert(loadfile(common_file))
package.preload["luci.model.cbi.rtorrent.string"] = assert(loadfile((common_file:gsub("common%.lua$", "string.lua"))))
nixio = { fs = { stat = function() return nil end }, bin = { b64encode = data_path and data_path ~= "" and b64encode or function(s) return "B64" end } }
package.preload["nixio"] = function() return nixio end
package.preload["rtorrent"] = function() return {
	batchcall = function() return { name = EVIL, base_path = data_path ~= "" and data_path or "/mnt/x", custom1 = "", ["timestamp.started"] = 0, ["timestamp.finished"] = 0 } end,
	multicall = function(p)
		if p == "d." then return { { hash = "AB12", name = EVIL, size_bytes = 1, bytes_done = 1, hashing = 0, state = 1, complete = 1, is_open = 1, is_active = 1,
			custom1 = "", custom2 = "/x.png", down_rate = 0, up_rate = 0, ratio = 0, peers_accounted = 0, peers_complete = 0, ["timestamp.finished"] = 0, ["timestamp.started"] = 0, priority = 1, message = "" } } end
		if p == "f." then return { { path = EVIL .. "/f.txt", path_depth = 2, path_components = { EVIL, "f" .. EVIL .. ".txt" }, size_bytes = 1,
			size_chunks = 1, completed_chunks = 1, priority = 1, frozen_path = data_path ~= "" and data_path or "/mnt/x/f" } } end
		return {}
	end,
	call = function() end } end
getmetatable("").__mod = function(a, b) return string.format(a, unpack(type(b) == "table" and b or { b })) end
luci = { dispatcher = { context = { authuser = "root" }, build_url = function(p) return "/cgi-bin/luci/" .. p end },
	http = { redirect = function(u) print("redirect " .. u) end } }
translate = function(s) return s end
FORM_VALID = 1
local rows, form
SimpleForm = function(_, title) print("title " .. tostring(title))
	form = setmetatable({ section = function(_, _, l) rows = rows or l; return cham() end }, { __index = function() return function() return cham() end end })
	return form end
Table, DummyValue, Value, ListValue, Flag, Button, AbstractValue = cham(), cham(), cham(), cham(), cham(), cham(), {}
arg = { page_arg }
if pre and pre ~= "" then dofile(pre) end
dofile(page)
for _, r in ipairs(rows or {}) do print("name " .. tostring(r.name)) end
if data_path and data_path ~= "" and rawget(form, "on_cancel") then form:on_cancel() end
if after then after() end

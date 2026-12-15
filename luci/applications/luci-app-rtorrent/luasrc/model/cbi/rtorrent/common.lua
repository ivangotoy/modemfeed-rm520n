-- Copyright 2014-2018 Sandor Balazsi <sandor.balazsi@gmail.com>
-- Licensed to the public under the GNU General Public License.

local http = require "socket.http"
local https = require "ssl.https"
local ssl = require "ssl"
local ltn12 = require "ltn12"
local fs = require "nixio.fs"
local dispatcher = require "luci.dispatcher"
require "luci.model.cbi.rtorrent.string"

local string, os, io, math, assert = string, os, io, math, assert
local ipairs, table, unpack, tonumber, tostring, type = ipairs, table, unpack, tonumber, tostring, type

local COOKIES_FILE = "/etc/cookies.txt"

module "luci.model.cbi.rtorrent.common"

function get_torrent_pages(hash)
	return {
		{ name = "Info", link = dispatcher.build_url("admin/rtorrent/info/") .. hash },
		{ name = "File List", link = dispatcher.build_url("admin/rtorrent/files/") .. hash },
		{ name = "Tracker List", link = dispatcher.build_url("admin/rtorrent/trackers/") .. hash },
		{ name = "Peer List", link = dispatcher.build_url("admin/rtorrent/peers/") .. hash }
	}
end

function get_admin_pages()
	return {
		{ name = "rTorrent", link = dispatcher.build_url("admin/rtorrent/admin/rtorrent") },
		{ name = "RSS", link = dispatcher.build_url("admin/rtorrent/admin/rss") }
	}
end

function human_size(bytes)
	local symbol = {[0]="B", "KiB", "MiB", "GiB", "TiB", "PiB", "EiB", "ZiB", "YiB"}
	local exp = bytes > 0 and math.floor(math.log(bytes) / math.log(1024)) or 0
	local value = bytes / math.pow(1024, exp)
	local acc = bytes > 0 and 2 - math.floor(math.log10(value)) or 2
	if acc < 0 then acc = 0 end
	return string.format("%." .. acc .. "f " .. symbol[exp], value)
end

-- a duration in seconds; os.date("*t") read it as a local time of day,
-- which shifted the hours by the time zone
function human_time(sec)
	if not (sec < 25 * 86400) then return "&#8734;" end	-- also inf, nan
	sec = math.floor(sec)
	local d, h = math.floor(sec / 86400), math.floor(sec % 86400 / 3600)
	local m, s = math.floor(sec % 3600 / 60), sec % 60
	if     d > 0 then return string.format("%dd<br />%dh %dm", d, h, m)
	elseif h > 0 then return string.format("%dh<br />%dm %ds", h, m, s)
	elseif m > 0 then return string.format("%dm %ds", m, s)
	else   return string.format("%ds", s) end
end

function div(body, ...)
	local class = {}
	for _, c in ipairs({...}) do
		if c then table.insert(class, c) end
	end
	if #class > 0 then
		return "<div class=\"%s\">%s</div>" % {table.concat(class, " "), body}
	else
		return body
	end
end

-- text for an HTML page: torrent and file names come from the .torrent
-- file or, for magnet links, from the swarm
function html_escape(s)
	return (tostring(s):gsub("[&<>\"']", function(c) return "&#" .. c:byte() .. ";" end))
end

-- shell single-quoted word: the URL comes from the Add Torrent form or an
-- RSS feed and must reach wget as data, not as shell code
local function shell_quote(s)
	return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

function wget(url)
	local file = assert(io.popen("/usr/bin/wget "
		.. "--quiet "
		.. "--user-agent=unknown "
		.. "--referer=http://www.google.com "
		.. "--load-cookies=" .. shell_quote(COOKIES_FILE) .. " "
		.. "--output-document=- -- "
		.. shell_quote(url), "r"))
	local response = file:read("*all")
	file:close()
	return response
end

-- a 301 is followed to the Location the server names, at most 5 times
function get(url, redirects)
	local response = {}
	local proto = url:starts("https://") and https or http
	proto.TIMEOUT = 5
	local body, code, headers, status = proto.request {
		method = "GET",
		headers = {
			["Referer"] = "http://www.google.com",
			["User-Agent"] = "unknown",
			["Cookie"] = get_cookies(url)
		},
		url = url,
		redirect = (proto.PORT == 80) and true or nil,
		sink = ltn12.sink.table(response)
	}
	if code == 301 then
		redirects = (redirects or 0) + 1
		local location = headers and headers["location"]
		if redirects > 5 or type(location) ~= "string" then return false, status end
		return get(location, redirects)
	end
	if code == 200 then return true, table.concat(response)
	else
		local body = wget(url)
		if body:len() > 0 then return true, body
		else return false, status end
	end
end

function get_cookies(url)
	local cookies = {}
	for _, line in ipairs(fs.readfile(COOKIES_FILE):split("\n\r")) do
		if not line:match("^\s*#.*") then
			local domain, tailmatch, path, secure, expiration, name, value = unpack(line:split())
			-- a blank line, an indented comment or a line without a numeric
			-- expiration and a name is no cookie (it was a Lua error that
			-- failed every get); an empty value is sent empty
			if domain and not domain:match("^#") and tonumber(expiration) and name then
				-- domain and path are text: "." and "-" in them are not pattern
				-- items ("my-tracker" never matched itself)
				local url_match = (secure == "TRUE") and "^https://" or "^https?://"
				url_match = url_match .. (tailmatch == "TRUE" and ".*" or "")
					.. (domain .. path):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
				if url:match(url_match) and tonumber(expiration) >= os.time() then
					table.insert(cookies, name .. "=" .. (value or ""))
				end
			end
		end
	end
	return table.concat(cookies, "; ")
end


-- Copyright 2014-2018 Sandor Balazsi <sandor.balazsi@gmail.com>
-- Licensed to the public under the GNU General Public License.

local nixio = require "nixio"
local http = require "luci.http"
local ltn12 = require "luci.ltn12"
local sys = require "luci.sys"
local common = require "luci.model.cbi.rtorrent.common"
require "luci.model.cbi.rtorrent.string"

local ipairs, string = ipairs, string

local PROTECTED_PATH = {"/bin", "/dev", "/etc", "/lib", "/overlay", "/proc", "/rom", "/root", "/sbin", "/sys", "/tmp", "/usr", "/var", "/www"}

module("luci.model.cbi.rtorrent.download", package.seeall)

-- file is a real path (realpath: no "..", no "//", no symlink), nil when
-- it does not resolve. "/" itself is denied, and a protected tree is
-- matched as whole path components ("/binaries" is not "/bin").
function security_check(file)
	if not file or file == "/" then
		http.write("<h1>Access Denied</h1>")
		return false
	end
	for _, path_prefix in ipairs(PROTECTED_PATH) do
		if file == path_prefix or file:sub(1, #path_prefix + 1) == path_prefix .. "/" then
			http.write("<h1>Access Denied</h1>")
			return false
		end
	end
	return true
end

function download_file(file)
	file = nixio.fs.realpath(file)
	if security_check(file) then
		local f = nixio.open(file, "r")
		http.header('Content-Disposition', 'attachment; filename="%s"' % nixio.fs.basename(file))
		http.header('Content-Length', nixio.fs.stat(file, "size"))
		http.prepare_content("application/octet-stream")
		-- nil on a read error: stop there too, or the loop never ends
		repeat
			local buf = f:read(2^13)	-- 8k
			if buf then http.write(buf) end
		until not buf or buf == ""
		f:close()
	end
end

function download_all(path)
	path = nixio.fs.realpath(path)
	if security_check(path) then
		-- a request without a User-Agent header gets the zip
		if string.find(string.lower(http.getenv("HTTP_USER_AGENT") or ""), "linux") then
			download_all_as_tar(path)
		else
			download_all_as_zip(path)
		end
	end
end

-- shell single-quoted word: the directory name comes from the torrent
local function shell_quote(s)
	return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

function download_all_as_zip(path)
	local reader = sys.ltn12_popen("zip -0 -j -r - " .. shell_quote(path))
	http.header('Content-Disposition', 'attachment; filename="%s.zip"' % nixio.fs.basename(path))
	http.prepare_content("application/zip")
	ltn12.pump.all(reader, http.write)
end

function download_all_as_tar(path)
	local reader = sys.ltn12_popen("tar -cf - -C " .. shell_quote(path) .. " .")
	http.header('Content-Disposition', 'attachment; filename="%s.tar"' % nixio.fs.basename(path))
	http.prepare_content("application/x-tar")
	ltn12.pump.all(reader, http.write)
end


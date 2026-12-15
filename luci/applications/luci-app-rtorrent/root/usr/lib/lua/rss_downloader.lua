#!/usr/bin/lua
-- Copyright 2014-2018 Sandor Balazsi <sandor.balazsi@gmail.com>
-- Licensed to the public under the GNU General Public License.

local uci = require "luci.model.uci".cursor()
local date = require "luci.http.date"
local bencode = require "bencode"
local xml = require "lxp.lom"
local xmlrpc = require "xmlrpc"
local rtorrent = require "rtorrent"
local nixio = require "nixio"
local common = require "luci.model.cbi.rtorrent.common"
require "luci.model.cbi.rtorrent.string"

CONFIG = "rtorrent"

function log(str)
	print(os.date("%Y-%m-%d %H:%M:%S") .. " " .. str)
end

function uci_get_all_sections(config, stype, filter)
	local sections = {}
	uci:foreach(config, stype, function(s)
		if not filter or filter(s) then
			table.insert(sections, s)
		end
	end)
	return sections
end

function get_feeds(filter)
	return uci_get_all_sections(CONFIG, "rss-feed", filter)
end

function get_rules(filter)
	return uci_get_all_sections(CONFIG, "rss-rule", filter)
end

function filter_enabled(s)
	return s.enabled == "1"
end

function next_tag(t, tag, i)
	if not i then i = 1 end
	if t ~= nil then
		while t[i] do
			if type(t[i]) == "table" and t[i].tag == tag then
				return t[i], i
			end
			i = i + 1
		end
	end
	return nil, i
end

function parse_feed(url)
	local ok, content = common.get(url)
	if ok and content ~= nil then
		local rss, err = xml.parse(content)
		if rss ~= nil then
			return rss
		else
			log("Failed to parse rss feed: " .. err)
		end
	else
		log("Failed to download rss feed: " .. url)
	end
end

function contains(tbl, value)
	for _, v in ipairs(tbl) do
		if v == value then
			return true
		end
	end
	return false
end

function get_torrent_size(torrent)
	local sha1_size = 20
	local t, err = bencode.decode(torrent)
	-- a bencoded answer without an info dictionary (an error page, a magnet
	-- redirect) is no torrent: indexing it stopped the whole run
	if type(t) == "table" and type(t["info"]) == "table"
	and tonumber(t["info"]["piece length"]) and type(t["info"]["pieces"]) == "string" then
		local piece_length = tonumber(t["info"]["piece length"])
		local piece_count = t["info"]["pieces"]:len() / sha1_size
		return piece_length * piece_count / 1024 / 1024
	else
		log("Failed to parse torrent file: " .. tostring(torrent))
		return nil
	end
end

function get_torrent_link(item)
	local enclosure = next_tag(item, "enclosure")
	if enclosure == nil then
		local link = next_tag(item, "link")
		return link and link[1]
	end
	return enclosure.attr.url
end

--[[ M A I N ]]--

-- TODO: fix character encoding (eg.: lua expat does not support iso8859-2)
-- string.gsub(rss, "[^\128-\193]", "")

local feed_logfile = uci:get(CONFIG, "logging", "feed_logfile")
if feed_logfile ~= nil then
	feed_log = assert(io.open(feed_logfile, "a"))
end

local rules = get_rules(filter_enabled)
for _, feed in ipairs(get_feeds(filter_enabled)) do
	log("Processing \"" .. feed.name .. "\" rss feed")
	local rss = parse_feed(feed.url)
	local channel = next_tag(rss, "channel")
	local item, i = next_tag(channel, "item")
	local lastupdate = tonumber(feed.lastupdate) or 0
	local newest = lastupdate
	while item do
		-- an item without a date or a title is skipped (it stopped the run);
		-- the newest date is stored after the items, not the first one's
		local pubtag, titletag = next_tag(item, "pubDate"), next_tag(item, "title")
		local pubdate = pubtag and pubtag[1] and date.to_unix(pubtag[1])
		local title = titletag and titletag[1]
		if not pubdate or not title then
			log("Skipped an item without a date or a title in \"" .. feed.name .. "\"")
		elseif pubdate > lastupdate then
			if pubdate > newest then newest = pubdate end
			if feed_log ~= nil then
				feed_log:write(os.date("!%Y-%m-%d %H:%M:%S", pubdate) .. 
					" (" .. feed.name .. ") " .. title .. "\n")
			end
			for _, rule in ipairs(rules) do
				if rule.feed and contains(rule.feed:split(";"), feed.name)
				and title:lower():find(rule.match:lower())
				and (not rule.exclude or not title:lower():find(rule.exclude:lower())) then
					-- an item without a link is skipped (indexing nil stopped the run)
					local link = get_torrent_link(item)
					local ok, torrent, size = false
					if link then
						ok, torrent = common.get(link)
						size = get_torrent_size(torrent)
					else
						log("Skipped an item without a link in \"" .. feed.name .. "\"")
					end
					if ok and size 
					and (not rule.minsize or (size >= tonumber(rule.minsize)))
					and (not rule.maxsize or (size <= tonumber(rule.maxsize))) then
						log("Matched rss rule: " .. rule.name .. " (" .. link .. ")")
						local params = {}
						table.insert(params, rule.autostart == "1" and "load.raw_start" or "load.raw")
						table.insert(params, "") -- target
						table.insert(params, xmlrpc.newTypedValue((nixio.bin.b64encode(torrent)), "base64"))
						table.insert(params, "d.directory.set=\"" .. rule.destdir .. "\"")
						if rule.tags then table.insert(params, "d.custom1.set=\"" .. rule.tags .. "\"") end
						table.insert(params, "d.custom3.set=" .. nixio.bin.b64encode(link))
						rtorrent.call(unpack(params))
					end
				end
			end
		end
		item, i = next_tag(channel, "item", i + 1)
	end
	if newest > lastupdate then
		uci:set(CONFIG, feed[".name"], "lastupdate", newest)
		uci:save(CONFIG)
		uci:commit(CONFIG)
	end
end

if feed_log ~= nil then
	feed_log:flush()
	feed_log:close()
end


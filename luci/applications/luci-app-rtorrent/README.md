# luci-app-rtorrent
rTorrent client for OpenWrt's LuCI web interface

## Features
- List all torrent downloads
- Add new torrent by url/magnet uri/file
- Stop/start/delete torrents
- Mark torrents with tags
- Set priority per file
- Enable/disable and add trackers to torrent
- Detailed peer listing
- Completely LuCI based interface
- OpenWrt device independent (written in lua)
- RSS feed downloader (automatically download torrents that match the specified criteria)

## Screenshots
[luci-app-rtorrent 0.1.3](https://github.com/wolandmaster/luci-app-rtorrent/wiki/Screenshots)

## Install

The package is part of this feed and depends on `rtorrent-rpc`, `screen`,
`luaexpat`, `luasocket` and `luasec`. It ships:

- `/etc/rtorrent.conf`: the rTorrent configuration the init script imports.
  It opens the SCGI socket `/var/run/rtorrent.sock` that the LuCI pages use
  and runs the RSS downloader every 300 s. Set `directory` and `session`
  in it before the first start.
- `/etc/init.d/rtorrent`: starts rtorrent in a screen session with that
  configuration.

```
apk add luci-app-rtorrent        # or: opkg install luci-app-rtorrent
vi /etc/rtorrent.conf            # set directory and session
/etc/init.d/rtorrent enable
/etc/init.d/rtorrent start
```

Downloading torrent files from https URLs (Add, RSS) uses `/usr/bin/wget`,
which needs https support (OpenWrt's uclient-fetch provides it).

### Recommended kernel parameters to avoid low memory issues
```
cat /etc/sysctl.conf
...
# handle rtorrent related low memory issues
vm.swappiness=95
vm.vfs_cache_pressure=200
vm.min_free_kbytes=4096
vm.overcommit_memory=2
vm.overcommit_ratio=60
```

### References
<https://www.pcsuggest.com/openwrt-torrent-download-box-luci/>

<https://medium.com/openwrt-iot/lede-openwrt-setting-up-torrent-downloading-a06fe37a1ea2>

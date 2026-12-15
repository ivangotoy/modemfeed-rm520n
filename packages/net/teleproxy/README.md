
# MTPROTO proxy server

teleproxy OpenWrt package

example config file

```
config teleproxy 'default'
  option address '0.0.0.0'      # listen ipaddr or '::' with ipv6
  option ipv6 '1'               # Use IPv6 proto
  option port '8443'            # proxy port
  option direct '1'             # connect directly to Telegram DCs instead of through ME relays
  option relay '/etc/teleproxy/proxy-multi.conf' # with direct unset or 0: the binary relay config file (one path; teleproxy-config-refresh.sh downloads it); without relay teleproxy runs with --direct
  option aes_pwd 'file'         # sets custom secret.conf file
  option socks 'addr:port'      # route upstream DC connections through SOCKS5 proxy
  option socks_auth 'user:pass' # autentification on SOCKS5 upstream proxy
  option extra '--extra args'   # exta args to run teleproxy. See "teleproxy --help".
```

The service runs under procd: a configuration change saved and applied
in LuCI, or `uci commit teleproxy` followed by `reload_config`, restarts
it, and `/etc/init.d/teleproxy stop` stops only the instance procd
started. A package upgrade stops the running daemon first.

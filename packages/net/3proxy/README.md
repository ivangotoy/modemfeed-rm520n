3proxy running on Openwrt/LEDE
===

编译/Compile
---

The package is part of this feed: add the feed to `feeds.conf` (see the
feed README), then

```bash
./scripts/feeds update -a
./scripts/feeds install 3proxy

make menuconfig
make package/3proxy/compile
```

Configuration
---

`/etc/config/3proxy` (section type `3proxy`) has two options:

- `config`: the 3proxy configuration file (default `/etc/3proxy.cfg`,
  installed readable by root only).
- `mptcp`: `1` starts 3proxy through `mptcpize` (package `mptcpize`) when
  `/usr/bin/mptcpize` is installed; without it 3proxy starts as usual.

3proxy runs under procd and logs its stderr to the system log.

mbedTLS backend
---

`make menuconfig` offers the SSL library of 3proxy (Network > Web
Servers/Proxies > 3proxy > SSL support); the default is no SSL. With
"Build with mbedTLS" the `ssl_*` directives behave as follows:

- `ssl_client_verify` checks the upstream certificate and its host name.
  mbedTLS refuses verification without a host name, so set
  `ssl_client_sni` to the upstream's name together with
  `ssl_client_verify`, otherwise every upstream handshake fails.
- Without `ssl_client_ca_file`, `ssl_client_ca_dir` or
  `ssl_client_ca_store`, `ssl_client_verify` uses
  `/etc/ssl/certs/ca-certificates.crt` (package `ca-bundle`, a dependency
  of this build).
- `ssl_client_ciphersuites`/`ssl_client_cipher_list` (and the `ssl_server_*`
  pair) take mbedTLS suite names such as `TLS1-3-AES-128-GCM-SHA256` or
  `TLS-ECDHE-RSA-WITH-AES-128-GCM-SHA256`, separated by `,`, `:` or `;`.
  When both are set, both are used: the ciphersuites first, each suite
  once. OpenSSL-style names are not accepted.
- A setup error (an unknown suite name, an unreadable key, certificate or
  CA file, an unseeded random generator) is printed on stderr and the
  service refuses its connections (log result 8010); it never carries
  them without TLS.

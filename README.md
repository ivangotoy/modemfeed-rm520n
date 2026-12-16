# modemfeed

Is a repository for OpenWrt firmware worked by with LTE cellular modems.

Included next packages:

|Package       |        Dependies      |       Description        |
|:-------------|:----------------------|:-------------------------|
| luci-app-modeminfo|modeminfo|Dashboard for LTE modemds.|
|luci-app-smstools3|smstools3|web UI smstools3 package.|
|luci-app-mmconfig|modemmanager|band manipulation modem via mmcli utility.|
|luci-app-atinout|atinout|AT commands tool.|
|luci-app-cellled|cellled|LED cellular signal signal strength.|
|luci-app-ttl|luci-app-firewall|TTL modification utility with support for both iptables and nftables.|
|qminfo|libqmi|simple info from Qualcomm modem chipsets|
|qtools|libc|tools manipulation Qualcomm chipset cellualr modems.|
|asterisk-chan-quectel|asterisk|asterisk plugin for SimCom and Quectel modems.|
|xmm-modem|kmod-usb-net-ncm, kmod-usb-acm|Intel XMM modem connect scripts|
* and more packages not included in official OpenWrt Repo.

# How-to add repo and compile packages

Add next line to feeds.conf.default in OpenWrt SDK/Buildroot

```
src-git modemfeed https://github.com/koshev-msk/modemfeed.git
```

This repository is a fork of that feed with additional modeminfo fixes
(Quectel RM520N-GL parsing, gawk compatibility, LuCI escaping). To build
from the fork, use its clone URL in the `src-git modemfeed` line instead.

# Tests

`sh tests/run.sh` runs offline checks; `sh tests/run.sh --busybox` runs
the shell syntax check, the parser tests and the script tests in the
`digtvbg.com:6000/home/alpine:latest` container (busybox ash and awk) without network access.

Checks of `tests/run.sh`:

- `sh -n`/`bash -n` on shell scripts, `node --check` on JavaScript, JSON
  parsing, `luac -p` on Lua (when installed), shellcheck
  SC2070/SC2104/SC2105 (when installed).
- Every LuCI ACL exec grant has a caller (for luci-app-modeminfo also
  every ubus grant); strings inside _() do not count as callers; the
  luci-app-mmconfig ACL grants no exec.
- No Makefile defines a misnamed `Package.<name>` section.

LuCI view tests under node (modeminfo, smstools3, qemu-vms, mmconfig, ota,
telegrambot, wizzard, cellled, pingcontrol) and the luci-proto-openvpn option table (one widget
per uci option, `tests/luci-openvpn.js`; its interface form stores
status_version as 1 or 2, shows the client options without "server", asks
for the server keys of its interface and lets Clear unset the network
config option):

- The modeminfo view test polls the Network page without and then with an
  RSSI value (the RSSI progress bar keeps its inner div).
  - It renders the Network and Hardware pages with an empty modem list and
    with data that is not JSON or JSON without a modem list ("null",
    "{}"): both show the "No modem data" hint, and no hint with a modem.
  - It polls the Hardware page with a chip temperature of "N/A": the cell
    shows "--".
  - It checks the frequency shown for an NR-ARFCN below and above 3000 MHz
    (3GPP TS 38.104 global raster).
  - It checks the downlink frequency shown for an LTE band 31 and a UMTS
    band VIII channel, and the band and downlink frequency shown for LTE
    bands 12 and 66 and NR bands n28 and n40 channels.
  - It checks the NR rows (band/ARFCN/PCI, RSRP, RSRQ and SINR bars) of an
    EN-DC modem, that LTE, 5G SA and EN-DC without NR values show none, and
    that a 5G SA cell shows the band the modem reports.
  - It checks that the setup page lists the serial ports sorted.
- The qemu-vms view test saves a new VM that fails a check or has a name
  that is not a uci section name (no uci section is staged), and checks
  the notes of Start and Restart for an error answer and the warning of
  Remove passthrough when the release answers success false, and that the
  passthrough page stays on the USB tab after a refresh.
- The smstools3 view test checks the send result message of send.js, the
  empty first phonebook entry and the cmd.js secret word password field.
- The mmconfig view test checks that a stored network mode the modem does
  not list is kept.
- The wizzard view test runs the wizard apply and checks that the done
  flag is staged and saved before the apply with rollback.
- The cellled view test checks that each signal row offers its LED or its
  quality by the stored global RGB LED option (no per-row RGB flag), with
  no row option depending on another section.
- The pingcontrol view test saves the Enabled flag on and checks that
  rpcd rc.init gets {name: pingcontrol, action: enable}, and that
  saving it off calls nothing.

Parser tests that feed made-up AT command responses to the modeminfo
scripts (`tests/modeminfo.sh`):

- The quectel-rm520n-endc cases check the NR leg of an EN-DC answer (with
  and without a blank after "+QENG:"; the short line without NR resources
  gives empty NR values), and the telegram-plugin case its NR lines.
- The telegram-plugin case (busybox leg) also checks that an EN-DC modem
  gets the LTE lines of its anchor cell, and that with two modems the NR
  values of the first do not reach the second, which has no NR keys.
- The huawei-lte-rsrp case checks that HUAWEI reads the LTE RSRP from the
  RSRP field of ^HCSQ.
- The huawei-monsc-arfcn case checks that HUAWEI takes the channel from
  ^MONSC when the modem gives no ^HFREQINFO.
- The simcom-bwca case checks that SIMCOM sets BWCA to the aggregated
  bandwidth only and lteca to the number of secondary cells.
- The simcom-quoted-cell case checks that SIMCOM strips the quotes of the
  +CEREG TAC and cell ID (LAC, CID, eNB ID and cell).
- The simcom-gsm-creg case checks that SIMCOM reads the 2G LAC and CID from
  the LAC and CID fields of +CREG.
- The meiglink-lte case checks that MEIGLINK reads the LTE fields of a
  "^CELLINFO: LTE," answer (lteca 0 for one carrier), and the meiglink-ca
  case that two "SCC" lines give lteca 2 and their bands.
- lteca is the number of secondary cells: the
  quectel-rm520n cases check 0 for one carrier, 2 for EN-DC with an LTE
  and an NR secondary cell, and 1 for 5G SA with one secondary cell; the
  fibocom-gtcainfo cases check 0 for a "+GTCAINFO: 1" primary cell alone
  and 2 (with their bands) for two "+GTCAINFO: 2" lines, and the
  simcom-a7-ca case the
  count of the disabled SIMCOM A7xxx script.
- The ch-to-band-rows case checks the ch_to_band rows of B5, B12, B26, B29,
  B42, B66, B71, n18, n20, n71, n257 and n258 against the 3GPP downlink
  ranges, that its NR rows are the NR_BANDS rows of the modeminfo
  Network page (main.js) in the same order, and that the first matching
  row wins in every awk (NR-ARFCN 428000 is n1). GSM ARFCN 955-1023 is
  EGSM900 in ch_to_band and on the Network page.

Tests of other packages' scripts with stub commands (`tests/scripts.sh`).
Its Lua cases, among them the rtorrent LuCI page tests with stub LuCI
modules (`tests/lib/rtorrent-pages.lua`), need a lua interpreter (the
rtorrent-download-guard case also GNU `realpath -m`), its
msg_control JSON case needs jq, and its qminfo JSON escaping case needs a
C compiler; they are skipped without them.

- Feed-wide:
  - Every hunk of the feed's patch files has the line counts of its @@
    header (tests/lib/patch-hunks.awk).
  - The config-in-depends case checks that every config switch of a
    package (in its Config.in or in a `Package/<name>/config` section of its
    Makefile) that the package Makefile reads is in its
    PKG_CONFIG_DEPENDS.
  - The makefile-build-define-order case checks that no package Makefile
    defines a Build/ step before it includes package.mk.
  - The kmod-nostdinc-passed case checks that a kernel module Makefile
    that sets NOSTDINC_FLAGS passes it to kbuild.
  - The source-hash-sha256 case checks that no package pins its source
    with an MD5 sum.
  - The source-url-https case checks that no package fetches its source
    over plain http or git.
  - The pkg-version-apk case checks that no PKG_VERSION has a hyphen,
    which apk does not accept.
  - The secret-config-modes case and the per-package config-mode cases
    check that config files holding credentials are installed 0600.
  - The conffiles-declared case checks that every shipped /etc/config
    file is declared as a conffile.
  - The luci-postinst-rpcd case checks that a LuCI package with an rpcd
    ACL whose postinst replaces the luci.mk one reloads rpcd itself.
  - The po-entries case checks every LuCI .po file: each msgid has a
    quoted msgstr, no msgid is given twice, and no backslash escape that
    po2lmo keeps (tests/lib/po-check.awk). It also checks that the
    cellled, smstools3, ttl, atinout, mmconfig and modeminfo strings whose
    msgid had a stray quote or an older text have a msgid equal to the
    text the view asks for.
- Patched or C code that is not compiled, checked from its text:
  - The fixed defects of the 3proxy mbedTLS backend patch and the
    libopenssl-gost provider patches stay fixed.
  - No microdns thread keeps two 64 KiB buffers on its stack, and
    microdns starts at most 64 worker threads at a time (16 for TCP
    clients).
  - The qmbimat-lengths case checks that qmbimat bounds the lengths of a
    modem reply by the received message.
  - The geoip-range-check case checks that the range check of the -d CSV
    input of maxminddb-dump-country has no dead address family test.
  - The qminfo-json-mode case checks that the "5G NR" of the serving
    system is "5GNR" in the qminfo JSON.
- Code compiled with the C compiler (skipped without one):
  - The qminfo-bands case compiles the qminfo band tables.
  - The geoip-sort-ranges case compiles the sort and merge code that
    maxminddb-dump-country patches/0003 adds and runs it on country files
    written in CSV order.
- luci-app-mmconfig:
  - The mmconfig-check-modems case runs the luci-app-mmconfig init
    script's check_modems with stub mmcli for no modem and for a new modem.
  - The mmconfig-bands-order case runs get_mm_config with stub mmcli and
    checks that the same bands in another order are not set again.
  - The mmconfig-iface case checks that a band change restarts only the
    network interfaces whose option device is the modem's whole path.
- microdns: the shipped microdns defaults.
- qemu-vms:
  - The qemu-vms-vnc case builds the VNC options of start_vm (the password
    file becomes a QEMU secret object; a file that is not 0600 keeps VNC
    locked).
  - start_vm of the qemu-vms init script runs with stub procd calls (a
    running VM keeps its instance).
  - The qemu-vms USB passthrough unbind and release run on a fake sysfs
    tree.
  - qemu-ifup's bridge cleanup runs on a fake /sys/devices/virtual/net,
    and qemu-ifup sets the tap up.
  - The qemu-vms-image-paths case checks the -drive and -cdrom arguments
    of a path with a blank and a comma, and that a VM without an image
    gets no disk arguments; qemu-vms-pci-bridge runs the PCI
    passthrough binding on a fake IOMMU group with a bridge.
  - The luci.qemu-vms rpcd cases check the log call (VM names only), the
    console port tries, the answer to starting a disabled VM, and the CPU
    list of QEMU 11 "-cpu help" (CPU names only), and that release_pci and
    release_usb answer the init script's status.
  - The qemu-vms-example-config case checks that the shipped example VMs
    are disabled and that their passthrough lists name existing sections.
- luci-app-rtorrent (Lua cases):
  - The rtorrent-download-guard case checks the paths the download pages
    refuse ("/", system trees, paths that do not resolve) and that a read
    error ends a download; rtorrent-download-links sends a file and a
    directory path through the links of the files page and the controller.
  - The rtorrent-select-hash case checks that Start, Stop and Remove act on
    the ticked torrent after the list changed.
  - The rtorrent-missing-values case runs "Download all" without a
    User-Agent, the done percent of a torrent of size 0 and the RSS size of
    an answer without an info dictionary: none fails.
  - Other cases check the duration format, the cookies sent for a URL (a
    blank line, an indented comment and a cookie with an empty value in
    cookies.txt are no error), the
    torrents of a tag page, the RSS items added and the date stored (an
    item without a date, a title or a link is skipped), and that the SCGI
    socket is closed.
- pingcontrol runs with stub ubus and ping on an interface without a
  device.
- ssw_schedule.sh switches the SIM slot on a fake GPIO tree with the uci
  stub (the APN of each slot).
- The ssw-get-vars case checks that ssw_track.sh reads the failover
  options as data, ignores the removed option revert, and that the LuCI
  page offers no revert switch for failover.
- The ssw-cron case builds the ssw schedule crontab: a revert past
  midnight moves the weekday and day of month with it.
- deepbot (Lua cases):
  - They check the curl transfer time of each call.
  - They check that the proxy password stays out of the startup log line.
  - They check the stored conversation sent to the API (its SQL query runs
    in sqlite3 when installed).
  - They check that the system prompt opens every request and is never
    stored, and that a system row of an older version is not sent again.
  - They check that the same first message of an empty history is
    answered by the API again.
  - They check the pause of the long poll after an answer that is not ok,
    the cut of long texts at a character boundary, the case of a group
    prompt, the UTC day of the token usage, and the database directory
    and open failure.
- luci-app-smstools3:
  - The smstools3.user case reads the sender from the From: header only.
  - The smscommand case checks the optional secret word of the root phone
    section (`<secret> <command>`) and that sender and modem come from the
    header only.
- luci-app-ota:
  - The ota.sh check case runs two checks against a stub wget (the second
    sees the newer server files); a check that fails or finds no update
    leaves no update lock; a board not in profiles.json prints "No updates
    for this board".
  - The ota view test runs "Check for Updates" with stub check outputs: the
    version block shows the reason ota.sh printed last, and "No updates
    available" when it printed only its first line or found the firmware
    current; an update lock with profiles.json offers the update also
    without a changelog, and then no earlier changelog is kept.
  - The ota-upgrade-download case runs the upgrade download with a stub
    uclient-fetch: a failed download reports "Download failed".
  - The ota-remove-files case checks that remove_files returns 0 also
    without changelog.txt, so a failed upgrade step ends the upgrade.
  - The ota-upgrade-aborted case runs ota.sh upgrade without a url and on
    x86: the progress file says "error aborted", a final state stays, and
    a check writes no progress file.
- openvpn: the openvpn-dns-down case runs 90-dns up and down with the uci
  stub (which keeps list values) and checks the lists and the marker
  under /etc/openvpn-dns: values set by hand stay, an up after a reboot
  replaces the pushed DNS, the old /var/run marker still works, and the
  interface is the one whose device is the tun device as a whole (tun1, not
  tun10).
- opera-proxy: the opera-proxy-args case runs the init script's
  start_service with stub procd calls, and checks that service_triggers
  adds a reload trigger for the opera-proxy config and that reload is the
  procd default.
- accel-ppp:
  - The accel-ppp-config-depends case checks that every Config.in switch
    and kmod package switch the accel-ppp Makefile reads is in its
    PKG_CONFIG_DEPENDS.
  - The accel-ppp-log-bound case checks in the text of patch 0009
    (CVE-2026-123205) that do_log() caps a log line at LOG_MAX_SIZE and
    that the tcp, syslog and pgsql log targets copy it with
    log_unpack_msg().
- LuCI themes and templates:
  - The css-hex-colors case checks the hex colours of the LuCI style
    sheets.
  - The css-syntax case (node) checks that the LuCI style sheets hold
    no text a browser drops: a stray "}" or ";", a declaration without a
    property or value, a "!" other than !important, an empty list item
    (tests/lib/css-check.js).
  - The theme-css-urls case checks that each url() of a theme style
    sheet names a file of the theme or the luci-base icons/loading.svg.
  - The themes-postrm case checks that every theme removes the
    luci.themes entry its uci-defaults script adds.
  - The html-entities case checks that the character references of the
    LuCI templates end with a semicolon.
  - The themes-luci-js-once case checks that no theme header loads
    luci.js (luci-base header.ut loads it after the theme header).
  - The routerich-menu-class case renders the routerich main menu in node
    with stand-ins and checks the li classes (skipped without node).
  - The routerich-icons case checks that the icons of the routerich
    manifest are shipped and that no unlinked browserconfig.xml is
    shipped.
  - The routerich-polyfill case checks that the empty polyfill.min.js is
    neither shipped nor loaded by the routerich templates.
- luci-app-ttl:
  - The ttl-ipt-chains case sources the luci-app-ttl iptables backend the
    way ttl.sh does and checks that it makes and hooks its chains.
  - The ttl-proxy-ipv6 case runs the proxy method of both luci-app-ttl
    backends with an IPv6 lan address and an [ipv6]:port proxy, and checks
    that the nft backend jumps to FIXPROXY only for the lan device when no
    iface is set and that both take the first of several IPv4 addresses.
  - The ttl-stop case runs stop_service of the init script with stub nft
    and iptables and checks that it removes the chains and hooks, also
    when nothing is set up.
- torrserver:
  - The torrserver-go-build case checks that the torrserver build neither
    cleans the host Go cache nor runs go mod tidy.
  - The torrserver-goarm case evaluates the GOARM rule with make and
    checks GOARM 5 for a CPU type without an FPU, 6 for vfp and 7 for
    later FPUs.
- n2n: the n2n-configure-target case checks that n2n runs configure
  through Build/Configure/Default.
- luci-proto-hev2socks:
  - The h2s-ui-no-socket case checks that the form offers no Unix socket
    mode, which h2s.sh refuses.
  - The h2s-unix-socket case runs the h2s proto setup and checks that a
    username without a password, or a password without a username, is
    refused, and that a mark that is not a number is reported as
    INVALID_MARK without a config file.
- telegrambot:
  - The telegrambot-daemon case runs the daemon with a stub Bot API and
    checks among others that a command, an answer without "ok" and a
    config without the enabled option print no shell test errors, and
    that /start names every built-in command and every shipped plugin.
  - The telegrambot-long-reply case sends a plugin answer of 9000
    characters in a ``` block and a line of 5000 Cyrillic characters, and
    checks that they arrive in parts of at most 4096 characters (each part
    a closed block, no character cut), that a reply of 60000 characters
    stops after 10 messages with a "truncated" line, that parts go out 1 s
    apart, that a rate limit answer (429) is waited out for its retry_after
    (at most 60 s) and the part sent again, and that a reply Telegram
    refuses as Markdown is sent again as plain text.
  - The telegrambot-reboot case runs /reboot with the Bot API out of reach:
    after 180 s of uptime the device reboots anyway, before it never does.
  - The telegrambot-plugins-list case checks that /plugins lists each
    plugin as its whole file name without ".sh".
  - The telegrambot-429-status case checks that a text still refused with
    429 after the 3rd try returns status 1 and is not sent again as plain
    text.
  - The telegrambot-opkg-apk case runs the /opkg plugin with only apk
    installed: each command calls its apk counterpart and run-upgrade is
    refused. With stub apk and opkg that fail, install and remove report
    the exit code, list of a package opkg does not know names the
    package, and list-installed with a name or pattern lists only the
    matching packages.
  - The telegrambot-uci-mask case checks that /uci show and get print the
    values of keys, passwords, passphrases, tokens, the SIM PIN, the VLESS URI and the
    user part of proxy URLs as *** and other values as they are.
  - The telegrambot-wol case runs the /wol plugin with one word and with
    an interface and a MAC address, and checks the /wol line of the help
    text.
- teleproxy:
  - The teleproxy-init case runs the init script with stub procd calls
    and checks that the MTProto secret and the SOCKS credentials go to a
    0600 TOML file, not the command line, that a config change reloads the
    service and that an unset direct option is relay mode.
  - The teleproxy-i386-flags case checks that the i386 build of teleproxy
    uses the target CPU and adds SSSE3/PCLMUL to the CRC objects only.
  - The teleproxy-x86_64-flags case checks that teleproxy on x86_64 is
    built for the target CPU, with SSSE3 and PCLMUL for the CRC objects
    only.
  - The teleproxy-x86-subtargets case checks that teleproxy is not offered
    on the x86 subtargets whose CPUs lack SSE2.
  - The teleproxy-refresh-socks5 case runs teleproxy-config-refresh.sh
    with a SOCKS proxy without credentials and checks the proxy URL curl
    gets.
- asterisk-chan-quectel:
  - The asterisk-chan-quectel-source case checks that
    asterisk-chan-quectel has a commit pin, a mirror hash and a version
    apk accepts.
  - The asterisk-chan-quectel-gcc14 case checks the GCC 14 cast patch of
    asterisk-chan-quectel.
- tun2socks:
  - The tun2socks-socket-flag case runs the t2s proto setup with socket 0
    and 1 (with and without a sockpath) and checks the proxy and the
    errors, and that a configuration error starts nothing.
  - The tun2socks-proto case also checks that ss without a password, ssh
    without key or password and an unknown proxy type start nothing, and
    that the ssh key file and passphrase are percent-encoded. A key login
    puts the username in the URL unless the host already holds user@. An
    http proxy gets the percent-encoded username and password in the URL
    when both are set.
  - The tun2socks-getaddr-prefix case runs getaddr of t2s.sh with a fixed
    rand() on /24 to /32 networks and checks that the /30 stays inside the
    network.
  - The tun2socks-getaddr-seed case calls getaddr of t2s.sh 8 times in a
    row and checks that the generated /30s differ.
- luci-app-atinout: the atinout-helper cases check that an AT command
  reaches atinout unchanged (a "*" is not glob-expanded) and that atinout
  is the process rpcd kills when its exec timeout expires.
- cellled: the cellled-init case checks that a stale pid file does not
  stop a start; cellled-no-signal and cellled-no-timeout check that
  cellled.sh waits its timeout (5 s when unset) without a signal value;
  cellled-empty-qmi that an empty qmicli/uqmi answer is no signal value;
  cellled-use-pwm that the PWM flag dims the RGB level; cellled-rgb-range
  that a level range of one value lights the LED fully.
- dnsd: the dnsd-init case runs the init script and checks that the proxy
  credentials reach dnsd in the instance environment, not on its command
  line.
- 3proxy: the 3proxy-procd case checks that the shipped config does not
  make 3proxy fork into the background under procd.
- luci-app-ifb-shaper: the ifb-shaper-leaf-retain case checks that the
  hidden leaf_qdisc option is kept on save.
- imei_generator: the imei-generator-m-no-value case compiles
  imei_generator and runs it with "-m" and no value (skipped without a C
  compiler).
- mwan3-autobalancer: the mwan3-autobalancer-reload case checks the procd
  file param that makes a config change restart the daemon, and that the
  shipped config starts no daemon and has observe mode on.
- luci-app-mwan3-ledhelper-nft: the mwan3-led-interfaces case (node)
  checks that the LED page finds mwan3 interfaces written with single
  quotes, double quotes or none.
- nat64: the nat64-icmpv6-checksum case checks that the ICMPv6 checksum of
  a translated packet uses csum_ipv6_magic and that no patch sums the
  sk_buff itself.
- natflow: the natflow-no-kmod case checks that natflow-boot start and stop
  write no files at the /dev control node paths without kmod-natflow.
- ndpi-netfilter: the ndpi-murmurhash-tail case checks that the MurmurHash
  tail switch falls through, ndpi-userid-count that USE_HACK_USERID can be
  enabled, and ndpi-broken that both packages depend on BROKEN.
- vless-core-cli: the vless-core-init case checks one procd instance per
  enabled section, with the VLESS URI passed in a 0600 file on fd 3, not on
  the command line.
- libbrotli: the libbrotli-private-staging case checks that libbrotli is
  staged under usr/lib/libbrotli and that vless-core-cli builds against it
  there.

Update feeds and compile singe package

```
./scripts/feeds update -a; ./scripts/feeds install -a
make -j$((`nproc` + 1)) package/feeds/modemfeed/<package_name>/compile
```

or `make menuconfig` menu to include package(s) firmware in Buildroot

# Precompiled packages 21,23,24,25 branch

http://openwrt.132lan.ru/packages/

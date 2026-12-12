'use strict';
// luci-app-wizzard: device and hook strings must reach the page as text.
// LuCI's E() assigns a bare string child to innerHTML (luci-base luci.js
// dom.append), so a modem label reported by the modem or a hook's output
// must be passed as an array child. selectInput is cut out of the module and
// rendered with the E() stand-in of tests/lib/luci-dom.js; the notification
// and apply-preview sinks sit inside a closure and are checked by source
// shape only, as is the step error box. The Wi-Fi and DNS checks (wifiError,
// dnsError) are run against the limits of the wifi scripts and netifd.
// Usage: node tests/luci-wizzard.js   (exit status 1 on any failure)

const fs = require('fs');
const path = require('path');
const { E, html } = require('./lib/luci-dom.js');

const SRC = path.join(__dirname, '..', 'luci/applications/luci-app-wizzard/htdocs/luci-static/resources/wizzard/wizard.js');
const src = fs.readFileSync(SRC, 'utf8');
let failed = 0;
let passed = 0;

function ok(name, got, want) {
	if (got === want) { passed++; return; }
	failed++;
	console.log('FAIL ' + name + ': expected ' + JSON.stringify(want) + ', got ' + JSON.stringify(got));
}

const m = src.match(/^function selectInput\([\s\S]*?^}\n/m);
ok('selectInput found', !!m, true);
if (m) {
	const selectInput = new Function('E', m[0] + '\nreturn selectInput;')(E);
	const label = 'Example <img src=x onerror=alert(1)> & Co (#0)';
	const out = html(selectInput({ modem: '/sys/devices/x' }, 'modem', [ [ '/sys/devices/x', label ] ]));
	ok('modem label markup in the option', /<img/.test(out), false);
	ok('modem label shown as text', out.includes('Example &#60;img src=x onerror=alert(1)&#62; &#38; Co (#0)'), true);
}

// The Wi-Fi step must refuse what OpenWrt's wifi scripts reject: an SSID of
// more than 32 bytes (hostapd config_file.c "invalid SSID") and a key that is
// neither 8-63 characters nor 64 hex digits (hostapd.sh INVALID_WPA_PSK,
// wifi ap.uc key_kind), counted in UTF-8 bytes; 64 hex digits are a raw
// PSK only WPA2 can use. wifiError is cut out of the module.
const w = src.match(/^function utf8Length\([\s\S]*?^}\n\nfunction wifiError\([\s\S]*?^}\n/m);
ok('wifiError found', !!w, true);
if (w) {
	const wifiError = new Function('_', w[0] + '\nreturn wifiError;')(s => s);
	const err = (ssid, enc, key) => !!wifiError({ ssid, enc, key });
	ok('ASCII SSID of 32 bytes accepted', err('a'.repeat(32), 'psk2', 'password1'), false);
	ok('SSID of 20 Cyrillic letters (40 bytes) refused', err('\u0441'.repeat(20), 'psk2', 'password1'), true);
	ok('empty SSID refused', err('', 'psk2', 'password1'), true);
	ok('key of 7 characters refused', err('ex', 'psk2', 'k'.repeat(7)), true);
	ok('key of 63 characters accepted', err('ex', 'psk2', 'k'.repeat(63)), false);
	ok('key of 64 hex digits accepted', err('ex', 'psk2', 'a1'.repeat(32)), false);
	ok('key of 64 other characters refused', err('ex', 'psk2', 'k'.repeat(64)), true);
	ok('key of 70 characters refused', err('ex', 'sae', 'k'.repeat(70)), true);
	ok('key of 40 Cyrillic letters (80 bytes) refused', err('ex', 'psk2', '\u0441'.repeat(40)), true);
	ok('key of 31 Cyrillic letters (62 bytes) accepted', err('ex', 'psk2', '\u0441'.repeat(31)), false);
	ok('64 hex digits refused for SAE', err('ex', 'sae', 'a1'.repeat(32)), true);
	ok('64 hex digits refused for WPA2/WPA3', err('ex', 'sae-mixed', 'a1'.repeat(32)), true);
	// shape: the Wi-Fi step uses it
	ok('shape: Wi-Fi step validate calls wifiError', /var e = wifiError\(r\);\s*if \(e\) return e;/.test(src), true);
	ok('open network needs no key', err('ex', 'none', ''), false);
}

// Static uplink DNS servers: netifd silently drops every entry inet_pton
// rejects (netifd interface-ip.c interface_add_dns_server), so the wizard
// must refuse them. dnsError is cut out of the module with isIPv4/isIPv6.
const d = src.match(/^function isIPv4\([\s\S]*?^function isIPv6\([\s\S]*?^}\n/m) ||
	src.match(/^function isIPv4\([\s\S]*?^}\n/m);
const de = src.match(/^function dnsError\([\s\S]*?^}\n/m);
ok('dnsError found', !!(d && de), true);
if (d && de) {
	// LuCI's String.prototype.format stand-in: the message names the entries
	const fmt = s => ({ format: (...a) => s.replace('%s', a.join(' ')) });
	const dnsError = new Function('_', d[0] + de[0] + '\nreturn dnsError;')(fmt);
	ok('no DNS servers accepted', !!dnsError(''), false);
	ok('IPv4 and IPv6 servers accepted', !!dnsError('192.0.2.53, 2001:db8::53'), false);
	ok('host name refused', !!dnsError('192.0.2.53 dns.example.com'), true);
	ok('mistyped address refused', !!dnsError('192.0.2.300'), true);
	// netifd parses with inet_pton (musl src/network/inet_pton.c): no
	// leading zeros in IPv4 octets, eight IPv6 groups or one "::"
	ok('IPv4 with a leading zero refused', !!dnsError('192.0.2.053'), true);
	ok('IPv6 of two groups refused', !!dnsError('1:2'), true);
	ok('IPv6 with two "::" refused', !!dnsError('2001:db8::1::2'), true);
	ok('IPv6 group of five digits refused', !!dnsError('2001:db8::12345'), true);
	ok('full IPv6 accepted', !!dnsError('2001:db8:0:0:0:0:0:53'), false);
	ok('IPv6 with an IPv4 tail accepted', !!dnsError('::ffff:192.0.2.53'), false);
	ok('"::1" accepted', !!dnsError('::1'), false);
	ok('message names the bad entry', dnsError('192.0.2.53 dns.example.com'), 'DNS servers must be IPv4 or IPv6 addresses: dns.example.com');
	ok('message carries the typed entry verbatim', dnsError('<img/src=x/onerror=alert(1)>'), 'DNS servers must be IPv4 or IPv6 addresses: <img/src=x/onerror=alert(1)>');
}
ok('shape: static uplink validate calls dnsError', /base === 'static' && dnsError\(u\.dns\)/.test(src), true);

// shape: these children carry hook output, error messages and the user's
// values; each must be an array, not a bare string
const shapes = [
	[ 'hook start error notification', /E\('p', \{\}, \[ _\('Hooks could not be started: %s'\)\.format\(e\.message\) \]\)/ ],
	[ 'hook failure notification', /E\('p', \{\}, \[ _\('Hook %s failed \(exit code %d\): %s'\)\s*\.format\(r\.name, r\.code, r\.output \|\| '-'\) \]\)/ ],
	[ 'apply error notification', /E\('p', \{\}, \[ e\.message \]\)/ ],
	// the step error can carry typed text (dnsError names the bad entries)
	[ 'step error box', /s\.error \? E\('div', \{ 'class': 'wz-error' \}, \[ s\.error \]\) : ''/ ],
	[ 'apply preview', /E\('pre', \{ 'class': 'wz-pre' \}, \[ previewLines\(\)\.join\('\\n'\) \|\| _\('No changes'\) \]\)/ ]
];
for (const [ name, re ] of shapes)
	ok('shape: ' + name + ' as a text child', re.test(src), true);

// ACL: every ubus method the module declares with rpc.declare is granted
// to a wizard login. rpcd checks each ubus call against the session ACL;
// luci-base grants uci add/apply/confirm/delete/order/rename/set (write)
// and changes/get (read), not commit, which setFlags calls directly.
const LUCI_BASE_UCI = [ 'add', 'apply', 'confirm', 'delete', 'order', 'rename', 'set', 'changes', 'get' ];
const wacl = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'luci/applications/luci-app-wizzard/root/usr/share/rpcd/acl.d/luci-app-wizzard.json'), 'utf8'))['luci-app-wizzard'];
const granted = (obj, method) => (obj === 'uci' && LUCI_BASE_UCI.includes(method)) ||
	[ 'read', 'write' ].some(mode => (((wacl[mode] || {}).ubus || {})[obj] || []).includes(method));
const calls = [ ...src.matchAll(/rpc\.declare\(\{\s*object: '([^']+)',\s*method: '([^']+)'/g) ];
ok('rpc.declare calls found', calls.length > 0, true);
for (const [ , obj, method ] of calls)
	ok('ACL grants ubus ' + obj + ' ' + method, granted(obj, method), true);

// doApply stages wizzard.main.done=1 with uci.set before uci.save(), so it is
// part of the apply and its rollback; it was committed at once by rpc
// (setFlags), so a rolled-back apply still left the wizard marked done.
// The uci stand-in follows luci-base uci.js: set() is dropped unless the
// package is loaded and the section exists, unload() drops staged values,
// load() skips a loaded package.
const da = src.match(/^\t\tfunction doApply\(\) \{[\s\S]*?^\t\t\}\n/m);
ok('doApply found', !!da, true);
function runApply(loaded) {
	const log = [];
	const db = { wizzard: { main: {} } };
	const uci = {
		values: loaded ? { wizzard: db.wizzard } : {}, changes: {},
		load(p) { if (!this.values[p]) this.values[p] = db[p]; return Promise.resolve([ p ]); },
		unload(p) { delete this.values[p]; delete this.changes[p]; },
		set(c, sid, o, v) { if (!this.values[c] || !this.values[c][sid]) return; ((this.changes[c] ??= {})[sid] ??= {})[o] = v; },
		save() { log.push('save ' + JSON.stringify(this.changes)); return Promise.resolve(); }
	};
	const deps = {
		ui: { hideModal() {}, addNotification(t, m) { log.push('note ' + html(m)); }, changes: { apply(r) { log.push('apply ' + r); return Promise.resolve(); } } },
		uci, s: { password: '' }, L: { resolveDefault: (p, d) => Promise.resolve(p).catch(() => d) },
		clockEpoch: () => null, callSetLocaltime() {}, callSetPassword() {},
		setFlags(v) { log.push('setFlags ' + JSON.stringify(v)); return Promise.resolve(); },
		callHooks: () => Promise.resolve([]), hookState: () => '{}', E, _: x => x
	};
	const names = Object.keys(deps);
	return new Function(...names, da[0] + '\nreturn doApply();')(...names.map(n => deps[n])).then(() => log);
}
(da ? Promise.all([ runApply(true), runApply(false) ]) : Promise.resolve([ [], [] ])).then(([ a, b ]) => {
	ok('doApply: done staged, saved, then applied', a.join(' | '), 'save {"wizzard":{"main":{"done":"1"}}} | apply true');
	ok('doApply: done staged when wizzard was not loaded', b.join(' | '), 'save {"wizzard":{"main":{"done":"1"}}} | apply true');
	console.log('luci-app-wizzard view tests: ' + passed + ' passed, ' + failed + ' failed');
	process.exit(failed ? 1 : 0);
});

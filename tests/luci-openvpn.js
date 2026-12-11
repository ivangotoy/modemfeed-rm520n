'use strict';
// Loads the luci-proto-openvpn protocol under node and checks its option
// table: every uci option has one widget (two widgets for one option made
// LuCI keep the value of the first, so an edit in the second was lost).
// It also renders the interface form with stand-ins: the values offered for
// status_version, the options hidden without "server", the interface the
// key list is asked for and the uci option Clear removes.
// Usage: node tests/luci-openvpn.js   (exit status 1 on any failure)

const fs = require('fs');
const path = require('path');

const FILE = path.join(__dirname, '..', 'luci/protocols/luci-proto-openvpn/htdocs/luci-static/resources/protocol/openvpn.js');
let failed = 0;
let passed = 0;

function ok(name, cond) {
	if (cond) { passed++; return; }
	failed++;
	console.log('FAIL ' + name);
}

const deps = {
	form: { Value: 'Value', Flag: 'Flag', ListValue: 'ListValue', DynamicList: 'DynamicList', FileUpload: 'FileUpload', TextValue: 'TextValue', DummyValue: 'DummyValue', Button: 'Button', MultiValue: 'MultiValue' },
	fs: { remove: () => Promise.resolve() }, uci: {}, ui: {},
	L: { bind: (fn, self) => fn.bind(self) },
	network: { registerPatternVirtual: () => {}, registerProtocol: (n, o) => o },
	rpc: { declare: () => () => Promise.resolve({}) },
	_: s => s
};
// the option table is module scope: hand it out before the protocol is registered
const src = fs.readFileSync(FILE, 'utf8').replace(/\nreturn network\.registerProtocol\(/, '\nglobalThis.openvpnOptions = openvpnOptions;\nreturn network.registerProtocol(');
const names = Object.keys(deps);
new Function(...names, src)(...names.map(n => deps[n]));

const opts = globalThis.openvpnOptions || [];
ok('option table loaded', opts.length > 100);
const seen = {};
opts.forEach(o => { seen[o.name] = (seen[o.name] || 0) + 1; });
const dups = Object.keys(seen).filter(n => seen[n] > 1);
ok('options with more than one widget: ' + dups.join(' '), dups.length === 0);
ok('port checked as a port', opts.filter(o => o.name === 'port').every(o => o.datatype === 'port'));


// The interface form, run with stand-ins: s.taboption records each widget
// with the values it offers; rpc calls and uci.unset are recorded.
const rpcCalls = [];
deps.rpc.declare = d => (...a) => { rpcCalls.push(d.method + ' ' + a.join()); return Promise.resolve({ skeys: [] }); };
const unsets = [];
deps.uci.unset = (...a) => unsets.push(a.join());
const widgets = {};
const sect = {
	section: 'vpn1', tabs: {}, map: { save: () => {} },
	tab() {},
	taboption(tab, cls, name) {
		const w = { name, values: [], deps: [], value(k) { this.values.push(String(k)); }, depends(d) { this.deps.push(d); },
			getUIElement: () => ({ setValue() {}, node: null }) };
		widgets[name] = w;
		return w;
	}
};
const proto = new Function(...names, fs.readFileSync(FILE, 'utf8'))(...names.map(n => deps[n]));
proto.renderFormOptions(sect);
// status_version is stored as the number openvpn takes (1 or 2); the list
// stored the index of the choice (0 or 1)
ok('status_version values (' + widgets.status_version.values.join() + ')', widgets.status_version.values.join() === '1,2');
// client options (pull, auth_user_pass, remote_random, redirect_gateway,
// ...) show without "server": hidden behind it, a client config lost them
// on save (form.js parse() removes an inactive option)
const behindServer = Object.values(widgets).filter(w => w.deps.some(d => d && typeof d === 'object' && 'server' in d)).map(w => w.name);
ok('options shown only with server: ' + behindServer.join(' '), behindServer.length === 0);

setImmediate(() => {
	// the key list is asked for the interface of this form
	ok('getSKeys asked for the interface (' + rpcCalls.join(' / ') + ')', rpcCalls.includes('getSKeys vpn1'));
	// Clear removes the config option of the interface in /etc/config/network
	widgets._clear.onclick(null, 'vpn1');
	setImmediate(() => {
		ok('Clear unsets network.vpn1.config (' + unsets.join(' / ') + ')', unsets.includes('network,vpn1,config'));
		console.log('luci-proto-openvpn option tests: ' + passed + ' passed, ' + failed + ' failed');
		process.exit(failed ? 1 : 0);
	});
});

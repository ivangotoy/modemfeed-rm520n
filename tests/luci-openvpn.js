'use strict';
// Loads the luci-proto-openvpn protocol under node and checks its option
// table: every uci option has one widget (two widgets for one option made
// LuCI keep the value of the first, so an edit in the second was lost).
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
	fs: {}, uci: {}, ui: {},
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

console.log('luci-proto-openvpn option tests: ' + passed + ' passed, ' + failed + ' failed');
process.exit(failed ? 1 : 0);

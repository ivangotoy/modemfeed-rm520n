'use strict';
// Renders the luci-app-pingcontrol view under node and saves the Enabled
// flag. Saving it on enables the init script through rpcd rc.init
// {name, action} (LuCI dropped luci.setInitAction in 2026). rpc.declare
// takes an array of params as the argument names, filled from the call
// arguments in order (luci-base rpc.js); the view named the values
// themselves and called with no arguments, so the ubus call got {} and
// the service was never enabled.
// Usage: node tests/luci-pingcontrol.js   (exit status 1 on any failure)

const fs = require('fs');
const path = require('path');

const VIEW = path.join(__dirname, '..', 'luci/applications/luci-app-pingcontrol/htdocs/luci-static/resources/view/pingcontrol/pingcontrol.js');
const src = fs.readFileSync(VIEW, 'utf8');
let failed = 0;
let passed = 0;

function ok(name, got, want) {
	if (got === want) { passed++; return; }
	failed++;
	console.log('FAIL ' + name + ': expected ' + JSON.stringify(want) + ', got ' + JSON.stringify(got));
}

// ubus calls as JSON, built the way luci-base rpc.js builds them
const calls = [];
const rpc = {
	declare(d) {
		return (...args) => {
			const params = {};
			if (Array.isArray(d.params))
				d.params.forEach((n, i) => { params[n] = args[i]; });
			calls.push(d.object + '.' + d.method + ' ' + JSON.stringify(params));
			return Promise.resolve({});
		};
	}
};
const opts = {};
const form = {
	Map: class { constructor() {} section() { return section; } render() { return null; } },
	GridSection: 'GridSection', Flag: 'Flag', Value: 'Value', DynamicList: 'DynamicList', ListValue: 'ListValue', TextValue: 'TextValue'
};
const section = {
	tab() {},
	taboption(tab, cls, name) { const o = { name, value() {}, depends() {} }; opts[name] = o; return o; },
	option(cls, name) { return this.taboption(null, cls, name); }
};
const sets = [];
const deps = {
	form, rpc, view: { extend: o => o }, widgets: { NetworkSelect: 'NetworkSelect' },
	uci: { set: (...a) => { sets.push(a.join()); }, get: () => '' },
	L: { bind: (fn, self) => fn.bind(self) }, _: s => s, E: () => null
};
const names = Object.keys(deps);
const v = new Function(...names, src)(...names.map(n => deps[n]));
v.render();

opts.enabled.write('cfg01', '1');
ok('save enabled=1: ubus calls', calls.join(' / '), 'rc.init {"name":"pingcontrol","action":"enable"}');
ok('save enabled=1: uci set', sets.join(' / '), 'pingcontrol,cfg01,enabled,1');
calls.length = 0;
opts.enabled.write('cfg01', '0');
ok('save enabled=0: ubus calls', calls.join(' / '), '');

console.log('luci-app-pingcontrol view tests: ' + passed + ' passed, ' + failed + ' failed');
process.exit(failed ? 1 : 0);

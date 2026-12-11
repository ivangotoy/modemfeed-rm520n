'use strict';
// Renders the luci-app-cellled settings view under node with a form
// stand-in that records each option and its depends. The daemon
// (cellled.sh) picks the RGB or the linear mode of every signal row from
// the global rgb_led option of the device section, so a row shows its LED
// for the linear mode and its quality for the RGB mode by that option and
// keeps both values on save (retain); a per-row RGB flag that the daemon
// never read hid the quality of a row in RGB mode, and LuCI removed it on
// save.
// Usage: node tests/luci-cellled.js   (exit status 1 on any failure)

const fs = require('fs');
const path = require('path');

const VIEW = path.join(__dirname, '..', 'luci/applications/luci-app-cellled/htdocs/luci-static/resources/view/cellled.js');
let failed = 0;
let passed = 0;

function ok(name, got, want) {
	if (got === want) { passed++; return; }
	failed++;
	console.log('FAIL ' + name + ': expected ' + JSON.stringify(want) + ', got ' + JSON.stringify(got));
}

const sections = {};
class Section {
	constructor(type) { this.type = type; this.opts = {}; sections[type] = this; }
	option(cls, name) {
		const o = { name, deps: [], value() {}, depends(a, b) { this.deps.push(typeof a === 'object' ? a : { [a]: b }); } };
		this.opts[name] = o;
		return o;
	}
	taboption(tab, cls, name) { return this.option(cls, name); }
	tab() {}
}
const form = {
	Map: class { section(cls, type) { return new Section(type); } render() { return null; } },
	TypedSection: 'TypedSection', GridSection: 'GridSection', NamedSection: 'NamedSection',
	Flag: 'Flag', ListValue: 'ListValue', Value: 'Value', DummyValue: 'DummyValue'
};
const deps = {
	form, view: { extend: o => o }, fs: {}, widgets: {}, _: s => s, L: {},
	rpc: { declare: () => () => Promise.resolve({}) },
	uci: { load: () => Promise.resolve(), sections: (c, t) => (c === 'cellled' && t === 'device') ? [ { '.name': 'cfg01' } ] : [] }
};
const names = Object.keys(deps);
const view = new Function(...names, fs.readFileSync(VIEW, 'utf8'))(...names.map(n => deps[n]));
view.render([ {} ]);

const rows = (sections.rssi_led || {}).opts || {};
ok('signal rows: no per-row RGB flag', 'rgb' in rows, false);
ok('row LED shown for the linear mode', JSON.stringify((rows.led || {}).deps), JSON.stringify([ { 'cellled.cfg01.rgb_led': '0' } ]));
ok('row quality shown for the RGB mode', JSON.stringify((rows.type || {}).deps), JSON.stringify([ { 'cellled.cfg01.rgb_led': '1' } ]));
ok('row LED and quality kept on save', !!(rows.led || {}).retain && !!(rows.type || {}).retain, true);

console.log('luci-app-cellled view tests: ' + passed + ' passed, ' + failed + ' failed');
process.exit(failed ? 1 : 0);

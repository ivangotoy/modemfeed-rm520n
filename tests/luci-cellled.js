'use strict';
// Renders the luci-app-cellled settings view under node with a form
// stand-in that records each option of each section. The daemon
// (cellled.sh) picks the RGB or the linear mode of every signal row from
// the global rgb_led option of the device section, so a row offers its
// quality in RGB mode and its LED otherwise; a per-row RGB flag that the
// daemon never read hid the quality of a row in RGB mode, and LuCI removed
// it on save. The row editor is a modal map holding the row alone, so no
// row option may depend on an option of another section.
// Usage: node tests/luci-cellled.js   (exit status 1 on any failure)

const fs = require('fs');
const path = require('path');

const VIEW = path.join(__dirname, '..', 'luci/applications/luci-app-cellled/htdocs/luci-static/resources/view/cellled.js');
const src = fs.readFileSync(VIEW, 'utf8');
let failed = 0;
let passed = 0;

function ok(name, got, want) {
	if (got === want) { passed++; return; }
	failed++;
	console.log('FAIL ' + name + ': expected ' + JSON.stringify(want) + ', got ' + JSON.stringify(got));
}

// render with the device sections DEVICES; the options of the signal rows
function rows(devices) {
	const sections = {};
	class Section {
		constructor(type) { this.opts = {}; sections[type] = this; }
		option(cls, name) {
			const o = { name, deps: [], value() {}, depends(a, b) { this.deps.push(typeof a === 'object' ? a : { [a]: b }); } };
			this.opts[name] = o;
			return o;
		}
	}
	const form = {
		Map: class { section(cls, type) { return new Section(type); } render() { return null; } },
		TypedSection: 'TypedSection', GridSection: 'GridSection',
		Flag: 'Flag', ListValue: 'ListValue', Value: 'Value'
	};
	const deps = {
		form, view: { extend: o => o }, fs: {}, widgets: {}, _: s => s, L: {},
		rpc: { declare: () => () => Promise.resolve({}) },
		uci: { load: () => Promise.resolve(), sections: (c, t) => (c === 'cellled' && t === 'device') ? devices : [] }
	};
	const names = Object.keys(deps);
	new Function(...names, src)(...names.map(n => deps[n])).render([ {} ]);
	return (sections.rssi_led || {}).opts || {};
}

for (const [ name, devices, want ] of [
	[ 'RGB LEDs on', [ { '.name': 'cfg01', rgb_led: '1' } ], 'type' ],
	[ 'RGB LEDs off', [ { '.name': 'cfg01', rgb_led: '0' } ], 'led' ],
	[ 'rgb_led unset', [ { '.name': 'cfg01' } ], 'led' ],
	[ 'no device section', [], 'led' ] ]) {
	const r = rows(devices);
	ok(name + ': row field', [ 'led', 'type' ].filter(n => n in r).join(), want);
	ok(name + ': no per-row RGB flag', 'rgb' in r, false);
	const outside = Object.values(r).filter(o => o.deps.some(d => Object.keys(d).some(k => k.includes('.')))).map(o => o.name);
	ok(name + ': row options depending on another section', outside.join(), '');
}

console.log('luci-app-cellled view tests: ' + passed + ' passed, ' + failed + ' failed');
process.exit(failed ? 1 : 0);

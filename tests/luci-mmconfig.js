'use strict';
// Runs the info panel code of the luci-app-mmconfig bands view under node:
// the panel is rawhtml, so the operator name (set by the network or the
// SIM), the modem model and the access modes must be HTML-escaped.
// The block from "if (modemObj && modemObj.generic) {" to
// "infoPanel.default = html;" is cut out of the view and run with stand-ins;
// String.prototype.format implements LuCI's %h (luci.js String.format).
// Usage: node tests/luci-mmconfig.js   (exit status 1 on any failure)

const fs = require('fs');
const path = require('path');

const VIEW = path.join(__dirname, '..', 'luci/applications/luci-app-mmconfig/htdocs/luci-static/resources/view/modem/bands.js');
const EVIL = '<img src=x onerror=alert(1)>';
let failed = 0;
let passed = 0;

function ok(name, cond) {
	if (cond) { passed++; return; }
	failed++;
	console.log('FAIL ' + name);
}

String.prototype.format = function(arg) {
	return this.replace(/%h/, () => String(arg).replace(/[<>"'&]/g, c => '&#' + c.charCodeAt(0) + ';'));
};

const src = fs.readFileSync(VIEW, 'utf8');
const start = src.indexOf('if (modemObj && modemObj.generic) {');
const end = src.indexOf('infoPanel.default = html;', start);
ok('info panel block found', start >= 0 && end > start);
const block = src.slice(start, end) + 'infoPanel.default = html; } return infoPanel && infoPanel.default;';

function panel(modemObj) {
	let infoPanel;
	const s = { option: () => (infoPanel = {}) };
	return new Function('modemObj', 's', 'form', '_', 'var infoPanel;' + block.replace(/var infoPanel =/, 'infoPanel ='))(
		modemObj, s, { DummyValue: 'DummyValue' }, x => x);
}

const out = panel({ generic: { manufacturer: EVIL, model: EVIL, 'current-modes': EVIL },
	'3gpp': { 'operator-name': EVIL } }) || '';
ok('panel rendered', out.indexOf('modem-operator') >= 0);
ok('operator, model and modes escaped', out.indexOf('<img') < 0 && out.indexOf('&#60;img') >= 0);

// Network Mode without supported-modes from ModemManager (no modem, or the
// helper failed): Save must not be refused ("must not be empty") and a
// stored preffer must stay. The block from "// network preffered" to
// "// bands select" is run with stand-ins; save() follows LuCI form.js
// AbstractValue.parse: a select shows the stored value only when it is a
// choice (else its first choice), DummyValue writes and removes nothing.
const pstart = src.indexOf('// network preffered');
const pend = src.indexOf('// bands select', pstart);
ok('network mode block found', pstart >= 0 && pend > pstart);
function modeOption(modemObj, section) {
	let opt;
	const s = { option: (cls, name) => (opt = { cls, name, choices: [], value(k) { this.choices.push(k); } }) };
	new Function('modemObj', 'section', 'currentModeText', 's', 'form', '_', 'var o;' + src.slice(pstart, pend))(
		modemObj, section, '', s, { ListValue: 'ListValue', DummyValue: 'DummyValue' }, x => x);
	return opt;
}
function save(o, stored) {
	const dummy = o.cls === 'DummyValue';
	const fval = dummy ? (stored != null ? stored : o.default)
		: (o.choices.includes(stored) ? stored : o.choices[0]);
	if (fval == null || fval === '' || (fval == o.default && (o.optional || o.rmempty))) {
		if (o.rmempty !== false || o.optional)
			return dummy ? 'kept' : 'removed';
		return 'refused';
	}
	return (fval === stored || dummy) ? 'kept' : 'written ' + fval;
}
const nomodes = modeOption({ generic: {} }, {});
ok('no supported-modes, nothing stored: Save not refused', save(nomodes, undefined) !== 'refused');
ok('no supported-modes, stored mode kept', save(modeOption(null, { preffer: '4g' }), '4g') === 'kept');
const modes = modeOption({ generic: { 'supported-modes': [ 'allowed: 4g; preferred: none' ] } }, {});
ok('supported-modes: mode list stored', modes.cls === 'ListValue' && modes.rmempty === false &&
	save(modes, undefined) === 'written allowed: 4g; preferred: none');


// a stored mode that is not in supported-modes (other firmware, or set by
// hand) is offered and kept; the select showed the first mode and Save
// wrote it
const other = modeOption({ generic: { 'supported-modes': [ 'allowed: 4g; preferred: none' ] } }, { preffer: 'allowed: 3g, 4g; preferred: 4g' });
ok('stored mode not in supported-modes: kept', save(other, 'allowed: 3g, 4g; preferred: 4g') === 'kept');
// No modem section in /etc/config/mmconfig: the hint must reach the page.
// A form.NamedSection renders its options only for a uci section of that
// name (form.js CBINamedSection.renderContents), so a hint in a NamedSection
// 'info' that the config does not have never shows; the map description
// does. The block from "if (configSections.length === 0)" to
// "return m.render();" is run with stand-ins.
const wstart = src.indexOf('if (configSections.length === 0)');
const wend = src.indexOf('return m.render();', wstart);
ok('no-config block found', wstart >= 0 && wend > wstart);
{
	const sections = [];
	const map = { description: 'Select bands for modem operation.', section(cls, name) {
		const sec = { name, opts: [], option() { const o = {}; this.opts.push(o); return o; } };
		sections.push(sec);
		return sec;
	} };
	new Function('configSections', 'm', 'form', '_', src.slice(wstart, wend))(
		[], map, { NamedSection: 'NamedSection', DummyValue: 'DummyValue' }, x => x);
	// no uci section exists in this case: only the description is shown
	const shown = map.description;
	ok('no-config hint shown', shown.includes('/etc/init.d/mmconfig start'));
	ok('no-config hint: code element closed', shown.includes('<code>/etc/init.d/mmconfig start</code>'));
}

// ACL: bands.js runs mmcli only through luci-proto-modemmanager's helper,
// whose own ACL grants cgi-io exec and the mmcli commands; the view calls
// no ubus file exec and no init script (cgi-io exec, ubus file exec and
// /etc/init.d/mmconfig exec were granted here without a caller)
const acl = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'luci/applications/luci-app-mmconfig/root/usr/share/rpcd/acl.d/luci-app-mmconfig.json'), 'utf8'))['luci-app-mmconfig'];
for (const mode of [ 'read', 'write' ]) {
	const m = acl[mode] || {};
	ok('ACL ' + mode + ': no cgi-io exec', !(m['cgi-io'] || []).includes('exec'));
	ok('ACL ' + mode + ': no ubus file exec', !((m.ubus || {}).file || []).includes('exec'));
	ok('ACL ' + mode + ': no file exec grants', Object.keys(m.file || {}).length === 0);
}

console.log('luci-app-mmconfig view tests: ' + passed + ' passed, ' + failed + ' failed');
process.exit(failed ? 1 : 0);

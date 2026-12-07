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

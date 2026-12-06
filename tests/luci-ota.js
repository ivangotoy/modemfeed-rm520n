'use strict';
// Runs the changelog modal of the luci-app-ota view under node: the
// changelog comes from the update server and must reach the page as text
// (E() stand-in: tests/lib/luci-dom.js).
// Usage: node tests/luci-ota.js   (exit status 1 on any failure)

const fs = require('fs');
const path = require('path');

const VIEW = path.join(__dirname, '..', 'luci/applications/luci-app-ota/htdocs/luci-static/resources/view/system/ota.js');
const EVIL = '<img src=x onerror=alert(1)>';
let failed = 0;
let passed = 0;

function ok(name, cond) {
	if (cond) { passed++; return; }
	failed++;
	console.log('FAIL ' + name);
}

const { E, html } = require('./lib/luci-dom.js');
let modal = null;
const deps = {
	dom: {}, fs: {}, view: { extend: o => o },
	ui: { showModal: (t, c) => { modal = c; }, hideModal: () => {} },
	E, _: s => s
};
const names = Object.keys(deps);
const view = new Function(...names, fs.readFileSync(VIEW, 'utf8'))(...names.map(n => deps[n]));

view.changelog = EVIL;
view.showChangelog();
const out = modal ? modal.map(html).join('') : '';
ok('changelog modal rendered', out.indexOf('<pre>') >= 0);
ok('changelog is escaped', out.indexOf('<img') < 0);

// rpcd ACL: ota.sh and ota-launch.sh run as root and download and flash
// firmware, so only the write section may grant exec.
{
	const acl = JSON.parse(fs.readFileSync(path.join(__dirname, '..',
		'luci/applications/luci-app-ota/root/usr/share/rpcd/acl.d/luci-app-ota.json'), 'utf8'))['luci-app-ota'];
	const execs = Object.entries(acl.read.file || {}).filter(([ , p ]) => p.includes('exec')).map(([ f ]) => f);
	ok('ACL read section grants no exec (' + execs.join(' ') + ')', execs.length === 0);
}

console.log('luci-app-ota view tests: ' + passed + ' passed, ' + failed + ' failed');
process.exit(failed ? 1 : 0);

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
	ui: { showModal: (t, c) => { modal = c; }, hideModal: () => {}, createHandlerFn: () => () => {} },
	// nodes get a style object (the version block sets display and colour)
	E: (...a) => Object.assign(E(...a), { style: {} }), _: s => s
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

// "Check for Updates" with no update found shows the reason ota.sh check
// printed last (it always showed "No updates available"); a check output of
// only its first line, or an update lock, keeps that text.
(async () => {
	let stdout = '', lock = false;
	deps.fs.exec = () => Promise.resolve({ code: 0, stdout });
	deps.fs.stat = f => (lock && (f === '/tmp/update.lock' || f === '/tmp/profiles.json')) ? Promise.resolve({}) : Promise.reject(new Error('no file'));
	deps.fs.read = () => Promise.reject(new Error('no file'));
	view.render('');
	const check = async out => { stdout = out; await view.handleCheck(); return view.verAvailVal.textContent; };
	ok('reason: server without files', await check('Check updates from https://example.com/latest\n\nUpdates not available from this server.\n')
		=== 'Updates not available from this server.');
	ok('reason: board not listed', await check('Check updates from https://example.com/latest\n\nNo updates for this board: example,board\n')
		=== 'No updates for this board: example,board');
	ok('only the first line: old text', await check('Check updates from https://example.com/latest\n\n') === 'No updates available');
	ok('firmware current: old text', await check('Check updates from https://example.com/latest\n\nUpdate not found!\n') === 'No updates available');
	// an update found by the check (profiles and lock) is offered also
	// without a changelog (its download failed): it was never offered
	lock = true;
	view.changelog = 'text of an earlier check';
	ok('update lock without changelog: update offered', await check('Please run script again for download and install update!\n') === '—'
		&& view.upgradeButton.disabled === false && view.versionBlock.className === 'alert-message success');
	ok('changelog of an earlier check not kept', view.changelog === '');
	console.log('luci-app-ota view tests: ' + passed + ' passed, ' + failed + ' failed');
	process.exit(failed ? 1 : 0);
})();

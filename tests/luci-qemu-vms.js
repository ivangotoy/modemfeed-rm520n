'use strict';
// Renders the luci-app-qemu-vms passthrough tables under node and checks that
// device strings reported by the host (PCI/USB names, driver) are inserted
// as text (E() stand-in: tests/lib/luci-dom.js).
// Usage: node tests/luci-qemu-vms.js   (exit status 1 on any failure)

const fs = require('fs');
const path = require('path');
const { E, html } = require('./lib/luci-dom.js');

const VIEW = path.join(__dirname, '..', 'luci/applications/luci-app-qemu-vms/htdocs/luci-static/resources/view/qemu-vms/passthrough.js');
const EVIL = '<img src=x onerror=alert(1)>';
let failed = 0;
let passed = 0;

function ok(name, cond) {
	if (cond) { passed++; return; }
	failed++;
	console.log('FAIL ' + name);
}

// LuCI's String.prototype.format, reduced to %s
String.prototype.format = function() {
	const args = Array.prototype.slice.call(arguments);
	return this.replace(/%s/g, () => String(args.shift()));
};

let modal = null;
const deps = {
	L: {}, dom: {}, ui: { createHandlerFn: () => () => {}, showModal: (t, c) => { modal = c; }, hideModal: () => {} },
	rpc: { declare: () => () => Promise.resolve({ log: EVIL }) },
	uci: { sections: () => [] },
	view: { extend: o => o },
	E, _: s => s
};
const names = Object.keys(deps);
const view = new Function(...names, fs.readFileSync(VIEW, 'utf8'))(...names.map(n => deps[n]));

const pci = html(view.renderPciTable([ { addr: '0000:01:00.0', vendor_name: EVIL, device_name: EVIL, driver: EVIL } ]));
ok('PCI table rendered', pci.indexOf('0000:01:00.0') >= 0);
ok('PCI vendor/device/driver are escaped', pci.indexOf('<img') < 0);

const usb = html(view.renderUsbTable([ { bus: '001', dev: '002', id: '1d6b:0002', description: EVIL } ]));
ok('USB table rendered', usb.indexOf('1d6b:0002') >= 0);
ok('USB description is escaped', usb.indexOf('<img') < 0);

// the instance log holds QEMU's stderr, which quotes names taken from
// disk images: the log modal shows it as text
const statusDeps = Object.assign({}, deps, { poll: {}, form: {}, fs: {}, network: {} });
const statusNames = Object.keys(statusDeps);
const status = new Function(...statusNames, fs.readFileSync(path.join(path.dirname(VIEW), 'status.js'), 'utf8'))(...statusNames.map(n => statusDeps[n]));
status.handleLog('vm1').then(() => {
	const log = modal ? modal.map(html).join('') : '';
	ok('log modal rendered', log.indexOf('<pre>') >= 0);
	ok('log text is escaped', log.indexOf('<img') < 0);

	// saveEdit of a new VM stages its uci section only after the memory,
	// SMP and VNC port checks: a section staged before a failed check made
	// the next Save say "A VM with this name already exists"
	const fields = { 'edit-name': 'vm2', 'edit-memory': 'abc', 'edit-smp': '1', 'edit-display': 'vnc', 'edit-vnc-port': '5901' };
	global.document = { getElementById: id => ({ value: fields[id] || '', checked: false }), querySelectorAll: () => [] };
	const added = [];
	const notes = [];
	Object.assign(deps.uci, { add: (c, t, n) => added.push(n), get: () => null, set: () => {}, unset: () => {}, save: () => new Promise(() => {}) });
	deps.ui.addNotification = (t, m) => notes.push(html(m));
	status.saveEdit(null);
	fields['edit-memory'] = '256'; fields['edit-vnc-port'] = '80';
	status.saveEdit(null);
	ok('no section staged before a failed check', added.length === 0 && notes.length === 2);
	fields['edit-vnc-port'] = '5901';
	status.saveEdit(null);
	ok('section staged once the checks pass', added.join() === 'vm2');
	console.log('luci-app-qemu-vms view tests: ' + passed + ' passed, ' + failed + ' failed');
	process.exit(failed ? 1 : 0);
});

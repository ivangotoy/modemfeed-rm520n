'use strict';
// Renders the luci-app-smstools3 views under node: inbox and outbox insert SMS
// fields as text, send.js reports the send result and offers an empty first
// phonebook entry, cmd.js shows the secret word as a password field (E()
// stand-in: tests/lib/luci-dom.js).
// Usage: node tests/luci-smstools3.js   (exit status 1 on any failure)

const fs = require('fs');
const path = require('path');

const VIEWS = path.join(__dirname, '..', 'luci/applications/luci-app-smstools3/htdocs/luci-static/resources/view/smstools3');
const EVIL = '<img src=x onerror=alert(1)>';
let failed = 0;
let passed = 0;

function ok(name, cond) {
	if (cond) { passed++; return; }
	failed++;
	console.log('FAIL ' + name);
}

const { E, html } = require('./lib/luci-dom.js');

function render(file, data) {
	const deps = {
		L: { resolveDefault: (p, d) => Promise.resolve(p).catch(() => d) },
		dom: {}, form: {}, fs: {}, uci: {},
		ui: { createHandlerFn: () => () => {} },
		view: { extend: o => o },
		E, _: s => s
	};
	const names = Object.keys(deps);
	const src = fs.readFileSync(path.join(VIEWS, file), 'utf8');
	const view = new Function(...names, src)(...names.map(n => deps[n]));
	return view.render(JSON.stringify(data));
}

// the element whose text child equals TEXT
function holder(n, text) {
	if (!n || !n.kids) return null;
	if (n.kids.some(k => k.text === text)) return n;
	for (const k of n.kids) { const h = holder(k, text); if (h) return h; }
	return null;
}

const inbox = html(render('in.js', { recv: [ { filename: 'GSM1.example', modem: 'GSM1',
	srecv: '26-11-14 10:00:00', drecv: '26-11-14 10:00:05', from: EVIL, content: EVIL } ] }));
ok('in.js: message rendered', inbox.indexOf('GSM1') >= 0);
ok('in.js: sender and text are escaped', inbox.indexOf('<img') < 0);

const outbox = html(render('out.js', { sent: [ { filename: 'GSM1.example', modem: 'GSM1',
	sent: '26-11-14 10:00:00', time: '5', to: EVIL, content: EVIL } ] }));
ok('out.js: message rendered', outbox.indexOf('GSM1') >= 0);
ok('out.js: recipient and text are escaped', outbox.indexOf('<img') < 0);

// msg_control gives the inbox text with line breaks; the cell keeps them
const lines = 'line one\nline two';
const cell = holder(render('in.js', { recv: [ { filename: 'GSM1.example', modem: 'GSM1',
	srecv: '26-11-14 10:00:00', drecv: '26-11-14 10:00:05', from: '491700000001', content: lines } ] }), lines);
ok('in.js: line breaks of the message kept (white-space: pre-wrap)',
	!!cell && /white-space:\s*pre-wrap/.test((cell.attrs || {}).style || ''));

const sentCell = holder(render('out.js', { sent: [ { filename: 'GSM1.example', modem: 'GSM1',
	sent: '26-11-14 10:00:00', time: '5', to: '491700000002', content: lines } ] }), lines);
ok('out.js: line breaks of the message kept (white-space: pre-wrap)',
	!!sentCell && /white-space:\s*pre-wrap/.test((sentCell.attrs || {}).style || ''));

// rpcd ACL: send_sms, msg_control and led.sh run as root and change state
// (send, delete, move files), so only the write section may grant exec.
{
	const aclfile = require('path').join(__dirname, '..',
		'luci/applications/luci-app-smstools3/root/usr/share/rpcd/acl.d/luci-app-smstools3.json');
	const rd = JSON.parse(require('fs').readFileSync(aclfile, 'utf8'))['luci-app-smstools3'].read;
	const execs = Object.entries(rd.file || {}).filter(([ , p ]) => p.includes('exec')).map(([ f ]) => f);
	ok('ACL read section grants no exec (' + execs.join(' ') + ')', execs.length === 0);
	ok('ACL read section grants no ubus file exec', !((rd.ubus || {}).file || []).includes('exec'));
}

// send.js reports the result of send_sms: "Message sent" only for exit
// code 0, else its last output line (it said "Message sent" before the
// call and ignored the exit code)
String.prototype.format = function() {
	const args = Array.prototype.slice.call(arguments);
	return this.replace(/%s/g, () => String(args.shift()));
};
function sendWith(res) {
	const notes = [];
	const deps = {
		L: {}, dom: {}, form: {}, uci: {},
		fs: { exec: () => Promise.resolve(res) },
		ui: { createHandlerFn: () => () => {}, addNotification: (t, m, c) => notes.push(c + ': ' + html(m)) },
		view: { extend: o => o },
		E, _: s => s
	};
	const fields = { textvalue: 'hello', phonevalue: '+491700000003', modemvalue: 'GSM1' };
	global.document = { querySelectorAll: () => [], getElementById: id => ({ value: fields[id] }) };
	const names = Object.keys(deps);
	const view = new Function(...names, fs.readFileSync(path.join(VIEWS, 'send.js'), 'utf8'))(...names.map(n => deps[n]));
	return view.handleGo().then(() => notes);
}
// send.js phonebook: the first entry is empty, so picking the first contact
// fires "change" and copies its number (it was preselected and could not be
// picked)
function find(n, f) {
	if (!n || !n.kids) return null;
	if (f(n)) return n;
	for (const k of n.kids) { const r = find(k, f); if (r) return r; }
	return null;
}
{
	const deps = {
		L: {}, dom: {}, form: {}, fs: {},
		uci: { sections: () => [] },
		ui: { createHandlerFn: () => () => {} },
		view: { extend: o => o },
		E, _: s => s
	};
	global.document = { getElementById: () => null, querySelectorAll: () => [] };
	const names = Object.keys(deps);
	const view = new Function(...names, fs.readFileSync(path.join(VIEWS, 'send.js'), 'utf8'))(...names.map(n => deps[n]));
	const tk = find(view.render(['Alice;+491700000001\nBob;+491700000002', null]), n => n.attrs && n.attrs.id === 'tk');
	const opts = tk ? tk.kids.map(o => o.attrs.value) : [];
	ok('send.js: phonebook starts with an empty entry (' + opts.join(',') + ')', opts.join(',') === ',+491700000001,+491700000002');
}

// cmd.js: the secret word field is a password field
{
	const opts = {};
	const section = { option: (cls, name) => (opts[name] = { name, value() {}, depends() {} }) };
	const form = { Map: function() { this.section = () => section; this.render = () => null; },
		TypedSection: 'TypedSection', GridSection: 'GridSection', Value: 'Value', Flag: 'Flag', ListValue: 'ListValue', DynamicList: 'DynamicList' };
	const deps = { form, rpc: {}, fs: {}, view: { extend: o => o }, uci: { sections: () => [] }, ui: {}, widgets: {}, _: s => s };
	const names = Object.keys(deps);
	const view = new Function(...names, fs.readFileSync(path.join(VIEWS, 'cmd.js'), 'utf8'))(...names.map(n => deps[n]));
	view.render();
	ok('cmd.js: secret word is a password field', opts.secret && opts.secret.password === true);
}

sendWith({ code: 1, stdout: 'Text: hello\nError: No modems found in configuration and no modem specified.\n', stderr: '' }).then(n1 => {
	ok('send.js: failed send reported (' + n1.join(' / ') + ')', n1.length === 1 && n1[0].indexOf('error: ') === 0 &&
		n1[0].indexOf('No modems found') > 0 && n1[0].indexOf('Message sent') < 0);
	return sendWith({ code: 0, stdout: 'Message queued: /var/spool/sms/outgoing/send_x\n', stderr: '' });
}).then(n0 => {
	ok('send.js: sent message reported (' + n0.join(' / ') + ')', n0.length === 1 && n0[0].indexOf('info: ') === 0 && n0[0].indexOf('Message sent') > 0);
	console.log('luci-app-smstools3 view tests: ' + passed + ' passed, ' + failed + ' failed');
	process.exit(failed ? 1 : 0);
});

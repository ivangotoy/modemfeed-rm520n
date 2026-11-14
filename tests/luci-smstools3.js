'use strict';
// Renders the luci-app-smstools3 inbox and outbox views under node and checks
// that SMS fields are inserted as text. The E() stand-in follows LuCI's
// dom.append(): array items become text nodes, a bare string is assigned to
// innerHTML (luci-base luci.js).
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

const esc = s => s.replace(/[&<>"]/g, c => '&#' + c.charCodeAt(0) + ';');
const isNode = x => x && typeof x === 'object' && Array.isArray(x.kids);

function add(node, c) {
	if (Array.isArray(c))
		c.forEach(x => node.kids.push(isNode(x) ? x : { text: x == null ? '' : String(x) }));
	else if (isNode(c))
		node.kids.push(c);
	else if (c != null)
		node.kids.push({ raw: String(c) });
}

function E(tag, attrs, children) {
	if (Array.isArray(attrs) || isNode(attrs) || typeof attrs === 'string') {
		children = attrs;
		attrs = {};
	}
	const node = { tag, kids: [], append(c) { add(this, isNode(c) ? c : [ c ]); } };
	add(node, children);
	return node;
}

function html(n) {
	if (n.raw != null) return n.raw;
	if (n.text != null) return esc(n.text);
	return '<' + n.tag + '>' + n.kids.map(html).join('') + '</' + n.tag + '>';
}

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
	return html(view.render(JSON.stringify(data)));
}

const inbox = render('in.js', { recv: [ { filename: 'GSM1.example', modem: 'GSM1',
	srecv: '26-11-14 10:00:00', drecv: '26-11-14 10:00:05', from: EVIL, content: EVIL } ] });
ok('in.js: message rendered', inbox.indexOf('GSM1') >= 0);
ok('in.js: sender and text are escaped', inbox.indexOf('<img') < 0);

const outbox = render('out.js', { sent: [ { filename: 'GSM1.example', modem: 'GSM1',
	sent: '26-11-14 10:00:00', time: '5', to: EVIL, content: EVIL } ] });
ok('out.js: message rendered', outbox.indexOf('GSM1') >= 0);
ok('out.js: recipient and text are escaped', outbox.indexOf('<img') < 0);

console.log('luci-app-smstools3 view tests: ' + passed + ' passed, ' + failed + ' failed');
process.exit(failed ? 1 : 0);

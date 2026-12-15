'use strict';
// Runs luci-app-modeminfo view code under node with minimal LuCI stand-ins
// and checks that modem-provided strings are not inserted as HTML.
// Usage: node tests/luci-modeminfo.js   (exit status 1 on any failure)

const fs = require('fs');
const path = require('path');

const RES = path.join(__dirname, '..', 'luci/applications/luci-app-modeminfo/htdocs/luci-static/resources');
const EVIL = '<img src=x onerror=alert(1)>';
const MODEM = { device: 'Example Modem', cops: EVIL, mode: 'LTE', csq_per: '70', csq_col: 'green', lteca: '0' };
let failed = 0;
let passed = 0;

function ok(name, cond) {
	if (cond) { passed++; return; }
	failed++;
	console.log('FAIL ' + name);
}

// LuCI's String.format, reduced to the %s conversion the views use.
String.format = function(fmt) {
	const args = Array.prototype.slice.call(arguments, 1);
	return fmt.replace(/%s/g, function() { return String(args.shift()); });
};

function load(file, deps) {
	const names = Object.keys(deps);
	const src = fs.readFileSync(path.join(RES, file), 'utf8');
	return new Function(...names, src)(...names.map(n => deps[n]));
}

function L(extra) {
	return Object.assign({
		resolveDefault: (p, d) => Promise.resolve(p).catch(() => d),
		resource: p => '/luci-static/resources/' + p,
		Class: { extend: o => o },
		bind: (fn, self) => fn.bind(self)
	}, extra);
}

async function indicator() {
	const shown = { innerHTML: '' };
	const execs = [];
	const deps = {
		L: L(),
		ui: { showIndicator() {}, hideIndicator() {} },
		poll: { add() {} },
		uci: { load: () => Promise.resolve(), sections: () => [ { index: '2' } ], get_first: () => undefined },
		fs: {
			exec_direct: (cmd, args) => {
				execs.push(cmd);
				return Promise.resolve(cmd === '/usr/bin/modeminfo' ? JSON.stringify({ modem: [ MODEM ] }) : '2\n');
			}
		},
		document: { querySelector: () => shown },
		window: { location: { pathname: '/cgi-bin/luci/admin/status/overview' } },
		setTimeout: fn => fn()
	};
	load('modem-indicator.js', deps);
	await new Promise(r => setImmediate(r));
	await new Promise(r => setImmediate(r));
	ok('modem-indicator.js: indicator rendered', shown.innerHTML.indexOf('LTE') >= 0);
	ok('modem-indicator.js: operator name is escaped', shown.innerHTML.indexOf('<img') < 0);
	ok('modem-indicator.js: only /usr/bin/modeminfo is executed', execs.join() === '/usr/bin/modeminfo');
}

// Every file the ACL lets the app execute must be one its views execute.
function acl() {
	const app = path.join(RES, '../../..');
	const grants = JSON.parse(fs.readFileSync(path.join(app, 'root/usr/share/rpcd/acl.d/luci-app-modeminfo.json'), 'utf8'));
	const used = new Set();
	// ubus calls of the views: rpc.declare objects/methods and the fs.*
	// wrappers of the rpcd file object
	const calls = new Set();
	const FS_UBUS = { read: 'read', read_direct: 'read', lines: 'read', trimmed: 'read', write: 'write', remove: 'remove', list: 'list', stat: 'stat', exec: 'exec' };
	(function walk(dir) {
		for (const f of fs.readdirSync(dir, { withFileTypes: true })) {
			const p = path.join(dir, f.name);
			if (f.isDirectory()) walk(p);
			else if (p.endsWith('.js')) {
				const src = fs.readFileSync(p, 'utf8');
				for (const m of src.matchAll(/fs\.exec(?:_direct)?\(\s*'([^']+)'/g)) used.add(m[1]);
				for (const m of src.matchAll(/object:\s*'([^']+)',\s*method:\s*'([^']+)'/g)) calls.add(m[1] + '.' + m[2]);
				for (const m of src.matchAll(/\bfs\.([a-z_]+)\(/g)) if (FS_UBUS[m[1]]) calls.add('file.' + FS_UBUS[m[1]]);
			}
		}
	})(path.join(app, 'htdocs'));
	for (const [ name, acl ] of Object.entries(grants))
		for (const mode of [ 'read', 'write' ]) {
			for (const [ file, perms ] of Object.entries((acl[mode] || {}).file || {}))
				if (perms.includes('exec'))
					ok('ACL ' + name + ' ' + mode + ': exec grant ' + file + ' is used by a view', used.has(file));
			// the ubus grants of the app's own ACL (luci getConntrackHelpers,
			// file read/write were granted without any caller)
			for (const [ obj, methods ] of Object.entries((acl[mode] || {}).ubus || {}))
				for (const meth of methods)
					ok('ACL ' + name + ' ' + mode + ': ubus grant ' + obj + '.' + meth + ' is called by a view', calls.has(obj + '.' + meth));
		}
}

function overview() {
	const created = [];
	const deps = {
		L: L(),
		baseclass: { extend: o => o },
		form: {}, fs: {}, ui: {},
		uci: { sections: () => [ { index: '1' } ] },
		E: (tag, attrs, children) => ({ tag, attrs, children, append() {} }),
		_: s => s,
		document: { createElement: tag => { const el = { tag, innerHTML: '' }; created.push(el); return el; } }
	};
	const view = load('view/status/include/26_modeminfo.js', deps);
	view.render(JSON.stringify({ modem: [ MODEM ] }));
	const html = created.map(e => e.innerHTML).join('');
	ok('26_modeminfo.js: badge rendered', html.indexOf('LTE') >= 0);
	ok('26_modeminfo.js: operator name is escaped', html.indexOf('<img src=x') < 0);
}

// Network page poll: LAC/CID and ARFCN cells must be filled as text.
async function network(extra, check) {
	const els = {};
	const el = id => els[id] || (els[id] = { id, textContent: '', innerHTML: '', style: {}, firstElementChild: { style: {} },
		closest: () => null, querySelector: () => null, setAttribute() {} });
	let pollFn;
	const modem = Object.assign({}, MODEM, { lac: EVIL, cid: '1F2E3D', arfcn: '1300', enbid: '', reg: '1' }, extra);
	const deps = {
		L: L(),
		baseclass: {}, form: {}, ui: {}, dom: {}, widgets: {},
		uci: { load: () => Promise.resolve(), get_first: () => undefined },
		view: { extend: o => o },
		poll: { add: fn => { pollFn = fn; } },
		fs: { exec_direct: () => Promise.resolve(JSON.stringify({ modem: [ modem ] })) },
		E: (tag, attrs, children) => ({ outerHTML: '<' + tag + '>' }),
		_: s => s,
		document: { getElementById: el, querySelector: () => null }
	};
	const view = load('view/modem/main.js', deps);
	await view.load();
	await pollFn();
	if (check)
		return check(els);
	ok('main.js: LAC/CID cell filled', (els.lac0 || {}).textContent.indexOf('1F2E3D') >= 0
		|| (els.lac0 || {}).innerHTML.indexOf('1F2E3D') >= 0);
	ok('main.js: LAC/CID is not inserted as HTML', (els.lac0 || {}).innerHTML.indexOf('<img') < 0);
}

// A poll without RSSI must keep the inner div of the RSSI progress bar, which
// the next poll with an RSSI value sets the width of.
async function rssiBar() {
	const bar = { attrs: {}, firstElementChild: { style: {} }, setAttribute(k, v) { this.attrs[k] = v; } };
	Object.defineProperty(bar, 'textContent', { set() { this.firstElementChild = null; } });
	const els = {};
	const el = id => id === 'rssi0' ? bar : (els[id] || (els[id] = { textContent: '', innerHTML: '', style: {} }));
	let pollFn, rssi = '';
	const view = load('view/modem/main.js', {
		L: L(), baseclass: {}, form: {}, ui: {}, dom: {}, widgets: {},
		uci: { load: () => Promise.resolve(), get_first: () => undefined },
		view: { extend: o => o },
		poll: { add: fn => { pollFn = fn; } },
		fs: { exec_direct: () => Promise.resolve(JSON.stringify({ modem: [ Object.assign({}, MODEM, { arfcn: '1300', reg: '1', rssi }) ] })) },
		E: (tag) => ({ outerHTML: '<' + tag + '>' }),
		_: s => s,
		document: { getElementById: el, querySelector: sel => sel === '#rssi0' ? bar : null }
	});
	await view.load();
	await pollFn();
	ok('main.js: RSSI bar shows -- without RSSI', bar.attrs.title === '--');
	rssi = '-70';
	let err = null;
	try { await pollFn(); } catch (e) { err = e; }
	ok('main.js: RSSI bar set after a poll without RSSI (' + err + ')',
		!err && bar.firstElementChild && bar.firstElementChild.style.width === '66%');
}

// EN-DC: the NR leg gets its own rows (band/ARFCN/PCI, RSRP, RSRQ, SINR bars),
// hidden without NR values: LTE only, an empty NR key (no NR resources), an
// absent key (other backends) and 5G SA (its values are the main rows).
async function nrRows(extra) {
	const els = {};
	const el = id => els[id] || (els[id] = { id, textContent: '', innerHTML: '', style: {}, attrs: {},
		firstElementChild: { style: {} }, parentElement: { parentElement: { style: { display: 'none' } } },
		setAttribute(k, v) { this.attrs[k] = v; } });
	let pollFn;
	const view = load('view/modem/main.js', {
		L: L(), baseclass: {}, form: {}, ui: {}, dom: {}, widgets: {},
		uci: { load: () => Promise.resolve(), get_first: () => undefined },
		view: { extend: o => o },
		poll: { add: fn => { pollFn = fn; } },
		fs: { exec_direct: () => Promise.resolve(JSON.stringify({ modem: [ Object.assign({}, MODEM, { arfcn: '1300', reg: '1' }, extra) ] })) },
		E: (tag) => ({ outerHTML: '<' + tag + '>' }),
		_: s => s,
		document: { getElementById: el, querySelector: sel => el(sel.slice(1)) }
	});
	await view.load();
	await pollFn();
	const shown = id => el(id).parentElement.parentElement.style.display === '';
	return { shown, els, el };
}

async function nrLeg() {
	const NSA = { mode: 'LTE+NR', nr_rsrp: '-90', nr_rsrq: '-11', nr_sinr: '20', nr_arfcn: '627264', nr_band: '78', nr_pci: '456' };
	let r = await nrRows(NSA);
	ok('main.js: EN-DC NR rows shown', [ 'nrcell0', 'nrrsrp0', 'nrrsrq0', 'nrsinr0' ].every(r.shown));
	ok('main.js: EN-DC NR band/ARFCN/PCI (' + r.el('nrcell0').textContent + ')', r.el('nrcell0').textContent === 'n78 / 627264 / 456');
	ok('main.js: EN-DC NR RSRP bar value', r.el('nrrsrp0').attrs.title === '-90 dBm');
	ok('main.js: EN-DC NR SINR bar value', r.el('nrsinr0').attrs.title === '20 dB');
	ok('main.js: EN-DC NR RSRQ bar value', r.el('nrrsrq0').attrs.title === '-11 dB');
	for (const [ name, extra ] of [
		[ 'LTE only', { mode: 'LTE' } ],
		[ 'EN-DC without NR resources', { mode: 'LTE+NR', nr_rsrp: '', nr_rsrq: '', nr_sinr: '', nr_arfcn: '', nr_band: '', nr_pci: '' } ],
		[ '5G SA', { mode: '5GNR', arfcn: '627264', nr_arfcn: '627264', nr_band: '78', nr_rsrp: '' } ] ]) {
		r = await nrRows(extra);
		ok('main.js: no NR rows for ' + name, ![ 'nrcell0', 'nrrsrp0', 'nrrsrq0', 'nrsinr0' ].some(r.shown));
	}
	// 5G SA: the band the modem reports before the table's (NR-ARFCN 627264
	// lies in n77 and n78; the band field of the modem decides)
	r = await nrRows({ mode: '5GNR', arfcn: '627264', nr_arfcn: '627264', nr_band: '77' });
	ok('main.js: SA band from nr_band (' + r.el('mode0').textContent + ')', /n77\b/.test(r.el('mode0').textContent));
}

// The serial port list of the setup page comes sorted.
function serialPorts() {
	const declared = [];
	load('view/modem/setup.js', {
		L: L(), form: {}, fs: {}, uci: {}, ui: {}, widgets: {}, _: s => s,
		rpc: { declare: o => { declared.push(o); return () => Promise.resolve(); } },
		view: { extend: o => o }
	});
	const serial = declared.find(o => o.filter && String(o.filter).indexOf('ttyUSB') >= 0);
	const got = serial ? serial.filter([ { name: 'ttyUSB2' }, { name: 'wwan0at0' }, { name: 'ttyUSB0' }, { name: 'ttyACM0' } ], { path: '/dev/' }) : [];
	ok('setup.js: serial ports sorted (' + got.join() + ')', got.join() === '/dev/ttyACM0,/dev/ttyUSB0,/dev/ttyUSB2,/dev/wwan0at0');
}

// The "delay" option of the general section sets the poll interval of the
// Network and Hardware pages and of the menubar indicator: minimum 5 s, the
// former interval (LuCI default, indicator 10 s) when unset or invalid.
async function intervals() {
	const cases = [ [ undefined, undefined, 10 ], [ '2', 5, 5 ], [ '30', 30, 30 ], [ 'abc', undefined, 10 ] ];
	for (const [ delay, page, ind ] of cases) {
		const uci = {
			load: () => Promise.resolve(),
			get_first: (c, t, o) => (c === 'modeminfo' && t === 'general' && o === 'delay') ? delay : undefined,
			sections: () => [ { index: '0', delay } ]
		};
		for (const file of [ 'view/modem/main.js', 'view/modem/hw.js' ]) {
			const added = [];
			const view = load(file, {
				L: L(), baseclass: {}, form: {}, ui: {}, dom: {}, widgets: {}, uci,
				view: { extend: o => o },
				poll: { add: (fn, i) => { added.push(i); } },
				fs: { exec_direct: () => Promise.resolve('{"modem": []}') },
				E: () => ({}), _: s => s, document: {}
			});
			await view.load();
			ok(file + ': poll interval for delay=' + delay, added.length === 1 && added[0] === page);
		}
		const added = [];
		load('modem-indicator.js', {
			L: L(), ui: { showIndicator() {}, hideIndicator() {} }, uci,
			poll: { add: (fn, i) => { added.push(i); } },
			fs: { exec_direct: () => Promise.resolve('{"modem": []}') },
			document: { querySelector: () => null },
			window: { location: { pathname: '/cgi-bin/luci/admin/status/overview' } },
			setTimeout: fn => fn()
		});
		await new Promise(r => setImmediate(r));
		await new Promise(r => setImmediate(r));
		ok('modem-indicator.js: poll interval for delay=' + delay, added.length === 1 && added[0] === ind);
	}
}

// An empty modem list (no modem section, a wrong port, qminfo missing)
// renders a hint on the Network and Hardware pages instead of an empty page;
// with a modem there is no hint. form stand-in: options rendered in order.
function emptyPages() {
	const { E, html } = require('./lib/luci-dom.js');
	const HINT = 'No modem data: check the modem devices and their data port on the Setup page.';
	class Map {
		constructor() { this.opts = []; }
		section() {
			const opts = this.opts, add = () => { const o = {}; opts.push(o); return o; };
			return { option: add, taboption: add, tab() {} };
		}
		render() { return this.opts.map(o => o.render ? html(o.render()) : '').join(''); }
	}
	for (const file of [ 'view/modem/main.js', 'view/modem/hw.js' ]) {
		const view = load(file, {
			L: L(), baseclass: {}, ui: {}, dom: {}, widgets: {}, fs: {}, poll: {}, uci: {},
			form: { Map, TypedSection: {}, HiddenValue: {}, DummyValue: {} },
			view: { extend: o => o }, E, _: s => s, document: {}
		});
		ok(file + ': hint for an empty modem list', view.render('{"modem": []}').indexOf(HINT) >= 0);
		ok(file + ': hint for data that is not JSON', view.render('').indexOf(HINT) >= 0);
		// JSON without a modem list threw a TypeError (json.modem.length)
		for (const d of [ 'null', '{}' ]) {
			let out = '';
			try { out = view.render(d); } catch (e) { out = 'threw ' + e.message; }
			ok(file + ': hint for ' + d, out.indexOf(HINT) >= 0);
		}
		ok(file + ': no hint with a modem', view.render(JSON.stringify({ modem: [ MODEM ] })).indexOf(HINT) < 0);
	}
}

// The Hardware page poll: a value the backend could not read ("N/A" from
// QUECTEL for the chip temperature) shows "--", not "N/A °C"
async function hwMissing() {
	const cells = {};
	const view = load('view/modem/hw.js', {
		L: L(), baseclass: {}, ui: {}, dom: {}, widgets: {}, poll: {}, uci: {}, form: {}, view: { extend: o => o },
		E: () => ({}), _: s => s,
		fs: { exec_direct: () => Promise.resolve(JSON.stringify({ modem: [ { chiptemp: 'N/A' }, { chiptemp: '45' } ] })) },
		document: { getElementById: id => (cells[id] = cells[id] || { textContent: '' }) }
	});
	await view.polldata();
	ok('hw.js: chip temperature N/A|45', cells.chiptemp0.textContent + '|' + cells.chiptemp1.textContent === '--|45 °C');
}

(async function() {
	emptyPages();
	await hwMissing();
	await indicator();
	overview();
	acl();
	await network();
	// 5G SA: both backends send the NR-ARFCN in "arfcn" (QUECTEL also in nr_arfcn)
	await network({ mode: '5GNR', arfcn: '627264' }, els =>
		ok('main.js: 5G NR channel shown with its frequency', /^627264 \(\d+\.\d MHz\)$/.test((els.arfcn0 || {}).textContent)));
	// NR-ARFCN to frequency, 3GPP TS 38.104 5.4.2.1: 5 kHz steps below
	// 3000 MHz, 15 kHz steps from 3000 MHz (NR-ARFCN 600000)
	for (const [ arfcn, mhz ] of [ [ '627264', '3409.0' ], [ '368500', '1842.5' ] ])
		await network({ mode: '5GNR', arfcn }, els =>
			ok('main.js: NR-ARFCN ' + arfcn + ' is ' + mhz + ' MHz (' + (els.arfcn0 || {}).textContent + ')',
				(els.arfcn0 || {}).textContent === arfcn + ' (' + mhz + ' MHz)'));
	// downlink frequencies: LTE band 31 (3GPP TS 36.101 5.7.3, DL 462.5 MHz at
	// EARFCN 9870) and UMTS band VIII (TS 25.101 5.4, DL 340 MHz + UARFCN / 5);
	// LTE band 5 is 869-894 MHz, EARFCN 2400-2649
	for (const [ mode, arfcn, mhz ] of [ [ 'LTE', '9900', '465.5' ], [ 'WCDMA', '3012', '942.4' ], [ 'LTE', '2600', '889.0' ] ])
		await network({ mode, arfcn }, els =>
			ok('main.js: ' + mode + ' channel ' + arfcn + ' is ' + mhz + ' MHz (' + (els.arfcn0 || {}).textContent + ')',
				(els.arfcn0 || {}).textContent === arfcn + ' (' + mhz + ' MHz)'));
	// bands the tables did not name: downlink ranges of 3GPP TS 36.101 table
	// 5.7.3-1 (B12 729 MHz at EARFCN 5010, B66 2110 MHz at 66436) and TS
	// 38.101-1 table 5.4.2.3-1 (n28 151600-160600, 5 kHz raster; n30
	// 470000-472000 lies inside n40 460000-480000, n40 is the common one)
	for (const [ mode, arfcn, band, mhz ] of [ [ 'LTE', '5100', 'B12', '738.0' ], [ 'LTE', '66500', 'B66', '2116.4' ],
		[ '5GNR', '158000', 'n28', '790.0' ], [ '5GNR', '470000', 'n40', '2350.0' ] ])
		await network({ mode, arfcn }, els =>
			ok('main.js: ' + mode + ' channel ' + arfcn + ' is ' + band + ' at ' + mhz + ' MHz (' + (els.mode0 || {}).textContent
				+ ', ' + (els.arfcn0 || {}).textContent + ')',
				new RegExp(band + '\\b').test((els.mode0 || {}).textContent) && (els.arfcn0 || {}).textContent === arfcn + ' (' + mhz + ' MHz)'));
	await rssiBar();
	await nrLeg();
	serialPorts();
	await intervals();
	console.log('luci-app-modeminfo view tests: ' + passed + ' passed, ' + failed + ' failed');
	process.exit(failed ? 1 : 0);
})();

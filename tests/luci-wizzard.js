'use strict';
// luci-app-wizzard: device and hook strings must reach the page as text.
// LuCI's E() assigns a bare string child to innerHTML (luci-base luci.js
// dom.append), so a modem label reported by the modem or a hook's output
// must be passed as an array child. selectInput is cut out of the module and
// rendered with the E() stand-in of tests/lib/luci-dom.js; the notification
// and apply-preview sinks sit inside a closure and are checked by source
// shape only.
// Usage: node tests/luci-wizzard.js   (exit status 1 on any failure)

const fs = require('fs');
const path = require('path');
const { E, html } = require('./lib/luci-dom.js');

const SRC = path.join(__dirname, '..', 'luci/applications/luci-app-wizzard/htdocs/luci-static/resources/wizzard/wizard.js');
const src = fs.readFileSync(SRC, 'utf8');
let failed = 0;
let passed = 0;

function ok(name, got, want) {
	if (got === want) { passed++; return; }
	failed++;
	console.log('FAIL ' + name + ': expected ' + JSON.stringify(want) + ', got ' + JSON.stringify(got));
}

const m = src.match(/^function selectInput\([\s\S]*?^}\n/m);
ok('selectInput found', !!m, true);
if (m) {
	const selectInput = new Function('E', m[0] + '\nreturn selectInput;')(E);
	const label = 'Example <img src=x onerror=alert(1)> & Co (#0)';
	const out = html(selectInput({ modem: '/sys/devices/x' }, 'modem', [ [ '/sys/devices/x', label ] ]));
	ok('modem label markup in the option', /<img/.test(out), false);
	ok('modem label shown as text', out.includes('Example &#60;img src=x onerror=alert(1)&#62; &#38; Co (#0)'), true);
}

// shape: these children carry hook output, error messages and the user's
// values; each must be an array, not a bare string
const shapes = [
	[ 'hook start error notification', /E\('p', \{\}, \[ _\('Hooks could not be started: %s'\)\.format\(e\.message\) \]\)/ ],
	[ 'hook failure notification', /E\('p', \{\}, \[ _\('Hook %s failed \(exit code %d\): %s'\)\s*\.format\(r\.name, r\.code, r\.output \|\| '-'\) \]\)/ ],
	[ 'apply error notification', /E\('p', \{\}, \[ e\.message \]\)/ ],
	[ 'apply preview', /E\('pre', \{ 'class': 'wz-pre' \}, \[ previewLines\(\)\.join\('\\n'\) \|\| _\('No changes'\) \]\)/ ]
];
for (const [ name, re ] of shapes)
	ok('shape: ' + name + ' as a text child', re.test(src), true);

console.log('luci-app-wizzard view tests: ' + passed + ' passed, ' + failed + ' failed');
process.exit(failed ? 1 : 0);

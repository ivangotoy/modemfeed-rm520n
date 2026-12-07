'use strict';
// Loads the luci-app-telegrambot settings view under node and checks how its
// "Enable" flag maps to the uci option. The daemon runs unless enabled is
// '0' (an install set up from the README has no enabled option), so an
// unset option must show as checked and unchecking must store '0'.
// The Flag stand-in follows LuCI form.js FlagValue: enabled '1', disabled
// '0', default disabled; render uses the default for an unset option; parse
// removes the option when the value equals the default and rmempty is set.
// Usage: node tests/luci-telegrambot.js   (exit status 1 on any failure)

const fs = require('fs');
const path = require('path');

const VIEW = path.join(__dirname, '..', 'luci/applications/luci-app-telegrambot/htdocs/luci-static/resources/view/telegrambot.js');
let failed = 0;
let passed = 0;

function ok(name, got, want) {
	if (got === want) { passed++; return; }
	failed++;
	console.log('FAIL ' + name + ': expected ' + JSON.stringify(want) + ', got ' + JSON.stringify(got));
}

const options = {};
class AbstractValue {
	constructor(name) { this.option = name; this.rmempty = true; this.optional = false; }
}
class Flag extends AbstractValue {
	constructor(name) { super(name); this.enabled = '1'; this.disabled = '0'; this.default = this.disabled; }
	checkedFor(cfgvalue) { return ((cfgvalue != null) ? cfgvalue : this.default) == this.enabled; }
	parse(checked) {
		const fval = checked ? this.enabled : this.disabled;
		return (fval == this.default && (this.optional || this.rmempty)) ? 'remove' : 'write ' + fval;
	}
}
class Value extends AbstractValue {}
const section = {
	option(cls, name) { const o = new cls(name); options[name] = o; return o; }
};
const form = {
	Flag, Value,
	Map: class { section() { return section; } render() { return null; } },
	TypedSection: class {}
};

const deps = { form, view: { extend: o => o }, _: s => s, L: {} };
const names = Object.keys(deps);
const src = fs.readFileSync(VIEW, 'utf8');
const view = new Function(...names, src)(...names.map(n => deps[n]));
view.render();

const en = options.enabled;
ok('enabled option exists', en instanceof Flag, true);
ok('unset enabled shows checked', en.checkedFor(undefined), true);
ok('enabled 0 shows unchecked', en.checkedFor('0'), false);
ok('unchecking stores 0', en.parse(false), 'write 0');
ok('checking removes the option (daemon default: run)', en.parse(true), 'remove');

// log_file: without the option the daemon sends curl's output to its own
// fallback (log_file=/dev/null in /usr/lib/telegrambot/telegrambot); the
// view must not show a default the daemon does not use, and saving an
// untouched field must not store one.
const daemon = fs.readFileSync(path.join(__dirname, '..', 'packages/net/telegrambot/root/usr/lib/telegrambot/telegrambot'), 'utf8');
const fallback = (daemon.match(/^\tlog_file=(\S+)$/m) || [])[1];
ok('daemon log_file fallback found', fallback, '/dev/null');
ok('log_file has no default', options.log_file.default, undefined);
ok('log_file placeholder is the daemon fallback', options.log_file.placeholder, fallback);

console.log('luci-app-telegrambot view tests: ' + passed + ' passed, ' + failed + ' failed');
process.exit(failed ? 1 : 0);

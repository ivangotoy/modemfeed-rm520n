'use strict';
// For every LuCI app in this repo: each file "exec" grant in its rpcd ACL must
// have a caller in the app's own sources (views, Lua, ucode, templates). A
// caller is the literal path, or, for a grant in rpcd's default PATH
// (/bin, /usr/bin, /sbin, /usr/sbin), the quoted bare command name, because
// rpcd resolves relative commands through PATH before the ACL check
// (rpcd file.c rpc_file_exec_lookup).
// Usage: node tests/luci-acl.js   (exit status 1 on any failure)

const fs = require('fs');
const path = require('path');

const TOP = path.join(__dirname, '..');
const RPCD_PATH = [ '/bin', '/usr/bin', '/sbin', '/usr/sbin' ];
let failed = 0;
let passed = 0;

function ok(name, cond) {
	if (cond) { passed++; return; }
	failed++;
	console.log('FAIL ' + name);
}

function sources(dir) {
	let out = '';
	for (const f of fs.readdirSync(dir, { withFileTypes: true })) {
		const p = path.join(dir, f.name);
		if (f.isDirectory()) {
			if (f.name !== 'acl.d' && f.name !== 'po')
				out += sources(p);
		}
		else if (/\.(js|lua|uc|htm|ut)$/.test(f.name)) {
			// a path named in a translated message (a hint to the user) is
			// not a caller: drop the strings inside _()
			out += fs.readFileSync(p, 'utf8').replace(/\b_\(\s*('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")/g, '_(""');
		}
	}
	return out;
}

// The read section of an ACL is for logins that may only look: it must not
// grant exec of a root helper that changes state (init scripts, AT commands,
// mmcli, mkdir). READ_EXEC lists the read-only helpers that may stay there.
// smstools3 and ota are left out here: luci-smstools3.js and luci-ota.js
// assert their read sections, so each change reverts on its own.
const READ_EXEC = [ '/usr/bin/modeminfo' ];
for (const group of [ 'luci/applications', 'luci/protocols' ]) {
	for (const app of fs.readdirSync(path.join(TOP, group))) {
		const acldir = path.join(TOP, group, app, 'root/usr/share/rpcd/acl.d');
		if (!fs.existsSync(acldir) || app === 'luci-app-smstools3' || app === 'luci-app-ota')
			continue;
		for (const f of fs.readdirSync(acldir))
			for (const [ name, def ] of Object.entries(JSON.parse(fs.readFileSync(path.join(acldir, f), 'utf8'))))
				for (const [ grant, perms ] of Object.entries((def.read || {}).file || {}))
					if (perms.includes('exec'))
						ok(app + ' read: exec grant ' + grant + ' is a read-only helper', READ_EXEC.includes(grant));
	}
}

for (const group of [ 'luci/applications', 'luci/protocols' ]) {
	for (const app of fs.readdirSync(path.join(TOP, group))) {
		const dir = path.join(TOP, group, app);
		const acldir = path.join(dir, 'root/usr/share/rpcd/acl.d');
		if (!fs.existsSync(acldir))
			continue;
		const src = sources(dir);
		for (const f of fs.readdirSync(acldir)) {
			const acl = JSON.parse(fs.readFileSync(path.join(acldir, f), 'utf8'));
			for (const [ name, def ] of Object.entries(acl))
				for (const mode of [ 'read', 'write' ])
					for (const [ grant, perms ] of Object.entries((def[mode] || {}).file || {})) {
						if (!perms.includes('exec'))
							continue;
						const cmd = grant.split(' ')[0];
						const bare = path.basename(cmd);
						const called = src.includes(cmd) ||
							(RPCD_PATH.includes(path.dirname(cmd)) &&
							 (src.includes("'" + bare + "'") || src.includes('"' + bare + '"')));
						ok(app + ' ' + mode + ': exec grant ' + grant + ' has a caller', called);
					}
		}
	}
}

// Lua controller pages run their CBI code as root in the LuCI process; the
// dispatcher checks a page's ACL only when the node or a parent names one
// (dispatcher.uc check_acl_depends), so each Lua controller must set
// acl_depends to an ACL that its app defines.
for (const app of fs.readdirSync(path.join(TOP, 'luci/applications'))) {
	const dir = path.join(TOP, 'luci/applications', app);
	const ctldir = path.join(dir, 'luasrc/controller');
	if (!fs.existsSync(ctldir))
		continue;
	const acldir = path.join(dir, 'root/usr/share/rpcd/acl.d');
	const names = [];
	if (fs.existsSync(acldir))
		for (const f of fs.readdirSync(acldir))
			names.push(...Object.keys(JSON.parse(fs.readFileSync(path.join(acldir, f), 'utf8'))));
	for (const f of fs.readdirSync(ctldir)) {
		const src = fs.readFileSync(path.join(ctldir, f), 'utf8');
		const deps = [ ...src.matchAll(/acl_depends\s*=\s*\{([^}]*)\}/g) ]
			.flatMap(m => [ ...m[1].matchAll(/"([^"]+)"/g) ].map(n => n[1]));
		ok(app + ' ' + f + ': sets acl_depends', deps.length > 0);
		for (const d of deps)
			ok(app + ' ' + f + ': acl_depends ' + d + ' is defined', names.includes(d));
	}
}

console.log('LuCI ACL exec grant tests: ' + passed + ' passed, ' + failed + ' failed');
process.exit(failed ? 1 : 0);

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
			out += fs.readFileSync(p, 'utf8');
		}
	}
	return out;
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

console.log('LuCI ACL exec grant tests: ' + passed + ' passed, ' + failed + ' failed');
process.exit(failed ? 1 : 0);

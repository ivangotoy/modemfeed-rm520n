'use strict';
// css-check.js FILE.css...: one line per text a browser drops from a
// stylesheet (CSS Syntax 3 error recovery): a "}" without a rule, a ";"
// in a selector (the browser drops the rule and the rule after it), a
// declaration without a property name, a "!" other than !important, a
// declaration without a value or with an empty list item ("rgba(255,,").
// Exit status 1 if any line is printed.
const fs = require('fs');

function lint(file) {
	const src = fs.readFileSync(file, 'utf8').replace(/\/\*[\s\S]*?\*\//g, m => m.replace(/[^\n]/g, ' '));
	const out = [];
	let i = 0;
	const line = p => src.slice(0, p).split('\n').length;
	const say = (p, m) => out.push(file + ':' + line(p) + ': ' + m);

	// a string from src[i] (a quote) to its closing quote
	function str() {
		const q = src[i];
		let t = q;
		for (i++; i < src.length && src[i] !== q; i++) t += src[i];
		i++;
		return t + q;
	}

	// rules up to the "}" that closes the block (nested) or to the end
	function block(nested) {
		for (;;) {
			const start = i;
			let pre = '';
			while (i < src.length && !'{};'.includes(src[i])) pre += (src[i] === '"' || src[i] === "'") ? str() : src[i++];
			const p = pre.trim();
			if (i >= src.length) {
				if (p) say(start, 'unterminated: ' + p.slice(0, 60));
				if (nested) out.push(file + ': unclosed block');
				return;
			}
			if (src[i] === '}') {
				i++;
				if (p) say(start, 'rule without block: ' + p.slice(0, 60));
				if (nested) return;
				say(i - 1, 'stray }');
				continue;
			}
			if (src[i] === ';') {
				i++;
				if (!p.startsWith('@')) say(start, 'stray ;: ' + p.slice(0, 60));
				continue;
			}
			i++;
			if (/^@(media|supports|document|-moz-document|layer|container|(-webkit-|-moz-)?keyframes)/.test(p)) block(true);
			else decls(start, p);
		}
	}

	// the declarations of the rule SEL, up to its "}"
	function decls(start, sel) {
		let d = '', s = i;
		for (;;) {
			if (i >= src.length) { say(start, 'unclosed rule ' + sel.slice(0, 40)); return; }
			const c = src[i];
			if (c === '"' || c === "'") { d += str(); continue; }
			if (c === '(') {
				let n = 0;
				do { if (src[i] === '(') n++; else if (src[i] === ')') n--; d += src[i++]; } while (n > 0 && i < src.length);
				continue;
			}
			if (c === '{') { say(i, 'nested { in ' + sel.slice(0, 40)); i++; continue; }
			if (c === ';' || c === '}') {
				const t = d.trim();
				if (!t) {}
				else if (!/^(--[\w-]+|[*_]?-?[a-zA-Z][a-zA-Z-]*)\s*:/.test(t)) say(s, 'bad declaration in ' + sel.slice(0, 40) + ': ' + t.slice(0, 60));
				else if (t.includes('!') && !/!\s*important\s*$/i.test(t)) say(s, 'bad ! in ' + sel.slice(0, 40) + ': ' + t.slice(0, 60));
				else if ((/:\s*$/.test(t) && !t.startsWith('--')) || /,\s*,/.test(t)) say(s, 'bad value in ' + sel.slice(0, 40) + ': ' + t.slice(0, 60));
				d = '';
				i++;
				s = i;
				if (c === '}') return;
				continue;
			}
			d += c;
			i++;
		}
	}

	block(false);
	return out;
}

let all = [];
for (const f of process.argv.slice(2)) all = all.concat(lint(f));
if (all.length) console.log(all.join('\n'));
process.exit(all.length ? 1 : 0);

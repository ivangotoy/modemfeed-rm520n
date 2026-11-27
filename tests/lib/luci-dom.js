'use strict';
// E() stand-in that follows LuCI's dom.append() (luci-base luci.js): array
// items become text nodes, a bare string is assigned to innerHTML. html()
// serializes a tree so tests can check what reached the page as markup.
// Nodes keep their attributes in .attrs (html() leaves them out).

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
	const node = { tag, attrs, kids: [], append(c) { add(this, isNode(c) ? c : [ c ]); } };
	add(node, children);
	return node;
}

function html(n) {
	if (n.raw != null) return n.raw;
	if (n.text != null) return esc(n.text);
	return '<' + n.tag + '>' + n.kids.map(html).join('') + '</' + n.tag + '>';
}

module.exports = { E, html };

# Check that every unified-diff hunk of a patch file has the line counts its @@ header states.
# Prints "FILE:LINE" for each bad hunk (used by tests/scripts.sh, case patch-hunks).
function bad(l) { printf "%s:%d ", FILENAME, l; }
FNR == 1 { if (inh) bad(hl); inh = 0; post = 0 }
# after a complete hunk only a new hunk, a new file or the signature may
# follow; a further diff line means the hunk is longer than its header
post {
	if ($0 ~ /^(@@ |diff --git |--- |\+\+\+ |index )/) post = 0
	else if ($0 == "-- ") { post = 0; next }
	else if ($0 ~ /^[-+ ]/) { bad(hl); post = 0; next }
}
inh {
	c = substr($0, 1, 1)
	if ($0 == "-- " || $0 ~ /^--- a\// || $0 ~ /^diff --git /) { bad(hl); inh = 0; next }
	if (c == "\\") next
	if (c == " " || $0 == "") { ob--; nb-- }
	else if (c == "-") ob--
	else if (c == "+") nb--
	else { bad(hl); inh = 0 }
	if (inh && (ob < 0 || nb < 0)) { bad(hl); inh = 0 }
	else if (inh && ob == 0 && nb == 0) { inh = 0; post = 1 }
	next
}
/^@@ -[0-9]+(,[0-9]+)? \+[0-9]+(,[0-9]+)? @@/ {
	h = $0; sub(/^@@ -/, "", h); split(h, a, " ")
	o = a[1]; n = a[2]; sub(/^\+/, "", n)
	ob = (o ~ /,/) ? substr(o, index(o, ",") + 1) + 0 : 1
	nb = (n ~ /,/) ? substr(n, index(n, ",") + 1) + 0 : 1
	hl = FNR; inh = (ob + nb > 0)
}
END { if (inh) bad(hl) }

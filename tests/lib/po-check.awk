# po-check.awk FILE.po: one line per defect that makes po2lmo (LuCI) lose a
# translation: a msgid without a quoted msgstr, a msgid given twice (po2lmo
# keeps both, which one LuCI finds is not defined), a backslash escape
# other than \" \\ \n \t (po2lmo keeps the backslash, so the msgid no longer
# matches the string of the source code), or a line that is none of these.
function bad(m) { bad2(FNR, m) }
function bad2(n, m) { print FILENAME ":" n ": " m }
function flush() {
	if (have && !str) bad2(idline, "msgid without msgstr: " id)
	else if (have && id != "\"\"" && seen[id]++) bad2(idline, "duplicate msgid: " id)
	have = 0; str = 0
}
# trailing blanks and CR (CRLF files) are not part of a line
{ sub(/[ \t\r]+$/, "") }
{
	t = $0; gsub(/\\[\\"nt]/, "", t)
	if (index(t, "\\")) bad("backslash escape po2lmo keeps")
}
/^msgid / { flush(); have = 1; idline = FNR; id = substr($0, 7); mode = "id"; next }
/^msgid_plural / { mode = "plural"; next }
/^msgstr(\[[0-9]+\])? / {
	v = $0; sub(/^msgstr(\[[0-9]+\])? /, "", v)
	if (v !~ /^".*"$/) bad("msgstr not quoted after " id)
	str = 1; mode = "str"; next
}
/^"/ { if (mode == "id") id = id $0; next }
/^#/ || /^[ \t]*$/ { next }
{ bad("not a po line: " $0) }
END { flush() }

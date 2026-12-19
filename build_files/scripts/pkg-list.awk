# pkg-list.awk - print the string values of one array from packages.toml.
# Usage: awk -v section=NAME -v key=KEY -f pkg-list.awk packages.toml
# Only the constrained TOML subset used by packages.toml is supported:
# section headers, key = [ ... ] arrays of quoted strings, and # comments.

BEGIN {
    if (section == "" || key == "") {
        printf "pkg-list.awk: section and key are required\n" > "/dev/stderr"
        bad_args = 1
        exit 2
    }
}

function trim(s) {
    sub(/^[[:space:]]+/, "", s)
    sub(/[[:space:]]+$/, "", s)
    return s
}

# Remove a # comment and, when reading an array, stop at its closing bracket.
# Quotes are tracked so that neither marker is recognized inside a value.
function clean_line(s, stop_bracket,    i, c, out, in_quote) {
    out = ""
    in_quote = 0
    saw_close = 0
    for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (c == "\"") {
            in_quote = !in_quote
        } else if (!in_quote && c == "#") {
            break
        } else if (stop_bracket && !in_quote && c == "]") {
            saw_close = 1
            break
        }
        out = out c
    }
    return out
}

function emit_values(s,    rest, value) {
    rest = s
    while (match(rest, /"[^"]*"/)) {
        value = substr(rest, RSTART + 1, RLENGTH - 2)
        print value
        rest = substr(rest, RSTART + RLENGTH)
    }
}

{
    if (done) next

    if (in_array) {
        line = clean_line($0, 1)
        emit_values(line)
        if (saw_close) {
            in_array = 0
            done = 1
        }
        next
    }

    line = clean_line($0, 0)
    t = trim(line)

    if (t ~ /^\[[^]]*\]$/) {
        current = substr(t, 2, length(t) - 2)
        in_section = (current == section)
        if (in_section) found_section = 1
        next
    }

    if (!in_section) next

    if (match(t, /^[A-Za-z_][A-Za-z0-9_]*[[:space:]]*=/)) {
        name = substr(t, 1, RLENGTH)
        sub(/[[:space:]]*=$/, "", name)
        rest = clean_line(trim(substr(t, RLENGTH + 1)), 1)
        if (name == key && rest ~ /^\[/) {
            found_key = 1
            in_array = 1
            emit_values(rest)
            if (saw_close) {
                in_array = 0
                done = 1
            }
        }
    }
}

END {
    if (bad_args) exit 2
    if (!found_section) {
        printf "pkg-list.awk: section [%s] not found in %s\n", section, FILENAME > "/dev/stderr"
        exit 1
    }
    if (!found_key) {
        printf "pkg-list.awk: key %s not found in [%s]\n", key, section > "/dev/stderr"
        exit 1
    }
    if (in_array) {
        printf "pkg-list.awk: unterminated %s array in [%s]\n", key, section > "/dev/stderr"
        exit 1
    }
}

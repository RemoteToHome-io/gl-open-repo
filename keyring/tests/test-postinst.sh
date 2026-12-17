#!/bin/sh
# Tests for keyring/postinst. Invoke as:
#   PI_SHELL=dash          dash        keyring/tests/test-postinst.sh
#   PI_SHELL="busybox ash" busybox ash keyring/tests/test-postinst.sh
# PI_SHELL controls which interpreter runs POSTINST ITSELF (default: sh). Naming the outer
# interpreter alone is not enough: postinst carries its own "#!/bin/sh" shebang, so invoking it as
# a bare "$POSTINST" always execs THAT line and gets whatever /bin/sh resolves to on this host --
# dash, here -- regardless of which shell is running this test file around it. Reproduced directly
# before fixing: running this file under `busybox ash` with the old direct-exec call still ran
# postinst under /usr/bin/dash every time.
#
# EVERY invocation of a script in this file -- postinst itself, and the interpreter probe below --
# goes through the single run_script() helper, which is what run_postinst() itself calls. This
# matters, and was not true of an earlier version of this file: an interpreter probe that runs
# `$PI_SHELL -c '...'` directly, rather than going through run_postinst's own mechanism, proves
# only that $PI_SHELL and RUN_PATH work in isolation -- it does NOT prove postinst is invoked
# through them. Reproduced directly: with run_postinst mutated back to a bare
# `IPKG_INSTROOT="$1" PATH="$RUN_PATH" "$POSTINST"` (no $PI_SHELL at all), busybox mode still
# passed every case, INCLUDING that older probe, which kept reporting "really runs under busybox"
# -- because it never called run_postinst to find out. The probe is now a script FILE, invoked via
# run_script exactly as postinst is, so a regression in run_script/run_postinst breaks the probe
# the same way it would break every other case in this file.
#
# In "busybox" mode (PI_SHELL mentioning busybox), a temp dir of busybox-dispatched applets
# (grep, mkdir, dirname, cat, printf, sh) is put FIRST on PATH for that invocation only, so
# postinst's own external tool calls resolve to BusyBox's applets, not GNU coreutils on this dev
# host -- BusyBox dispatches on argv[0], so a symlink named "grep" pointing at the busybox binary
# behaves as the grep applet. Without this, GL routers ship BusyBox for all of these too, not just
# the shell, so testing under "busybox ash" with GNU grep/mkdir/dirname still is not testing what
# a router actually runs. The applet symlinks point at PI_SHELL's OWN first word resolved to an
# absolute path, not at a separately-located "busybox" on PATH: PI_SHELL="/some/other/busybox ash"
# must get applets from THAT binary, not whichever busybox happens to be first on the plain PATH.
set -eu

SELF_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
# POSTINST may be overridden (e.g. to point at a mutated scratch copy for mutation testing);
# defaults to this package's real postinst.
POSTINST="${POSTINST:-$SELF_DIR/../postinst}"
PI_SHELL="${PI_SHELL:-sh}"

FEED_URL_OPKG_LINE="src/gz gl_open_repo https://gl-repo.remotetohome.io/opkg/all"
FEED_URL_OPKG="https://gl-repo.remotetohome.io/opkg/all"
FEED_URL_APK="https://gl-repo.remotetohome.io/apk/noarch/packages.adb"

fail() {
    # printf, not echo: dash's own echo interprets backslash escapes in its argument by default,
    # which previously made a "got" block and an "expected" block that were ACTUALLY different
    # print identically once either contained a backslash sequence -- reproduced directly.
    printf '%s\n' "FAIL: $*" >&2
    exit 1
}

pass() {
    printf '%s\n' "ok - $*"
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT INT TERM

# --- Resolve the PATH postinst itself will run under. In busybox mode, applet symlinks go first,
# pointing at PI_SHELL's OWN binary (its first word, resolved to an absolute path), not at
# whichever "busybox" happens to be first on the plain PATH. ---------------------------------------
RUN_PATH="$PATH"
case "$PI_SHELL" in
    *busybox*)
        pi_shell_bin=${PI_SHELL%% *}
        busybox_bin=$(which "$pi_shell_bin" 2>/dev/null || true)
        [ -n "$busybox_bin" ] || fail "PI_SHELL='$PI_SHELL': '$pi_shell_bin' not found (checked via which)"
        bbshim="$tmp/bbshim"
        mkdir -p "$bbshim"
        for applet in sh grep mkdir dirname cat printf; do
            ln -s "$busybox_bin" "$bbshim/$applet"
        done
        RUN_PATH="$bbshim:$PATH"
        ;;
esac

# run_script SCRIPT [IPKG_INSTROOT]: the ONE mechanism every invocation in this file goes through
# -- postinst itself (via run_postinst) and the interpreter probe both call this, never a bare
# exec of a file, which would just pick up the file's own shebang instead of $PI_SHELL.
run_script() {
    IPKG_INSTROOT="${2:-}" PATH="$RUN_PATH" $PI_SHELL "$1"
}

run_postinst() {
    run_script "$POSTINST" "$1"
}

# --- 0: interpreter probe -- a PERMANENT, self-verifying guard that PI_SHELL and RUN_PATH really
# govern what postinst runs under, exercised through run_script itself (see the file header for
# why running $PI_SHELL -c directly, instead of through run_script, does not prove this). The probe
# is a script FILE containing plain commands, not a one-liner: `readlink /proc/$$/exe` plus where
# grep, mkdir and dirname each resolve, covering every external tool postinst itself calls.
#
# The probe is built to behave exactly as postinst does under a bare exec: it carries postinst's
# own first line (its shebang) and postinst's 0755 mode. Without the execute bit, a bare exec of
# the probe fails outright, so the probe goes red only because nothing ran. Without a shebang, a
# bare exec hits ENOEXEC and the CALLING shell runs the file itself, so in busybox mode the probe
# reports busybox even though postinst, which has a shebang, would run under /bin/sh. With both,
# a bare exec runs the probe under the shebang's interpreter, the same one it would run postinst
# under, and the busybox-mode check below sees that interpreter.
postinst_shebang=$(sed -n '1p' "$POSTINST")
case "$postinst_shebang" in
    '#!'*) : ;;
    *) fail "interpreter probe: the first line of $POSTINST is not a shebang: '$postinst_shebang'" ;;
esac
probe_script="$tmp/probe.sh"
{
    printf '%s\n' "$postinst_shebang"
    cat <<'EOF'
readlink /proc/$$/exe
which grep
which mkdir
which dirname
EOF
} > "$probe_script"
chmod 0755 "$probe_script"
# Routed through run_postinst ITSELF, not run_script directly: run_postinst is the function every
# real postinst invocation in this file goes through, and it is the one that could regress to a
# bare exec. Calling run_script directly here would only prove run_script works in isolation.
# $POSTINST is swapped to the probe script for the one call, so it travels through the identical
# code path. The probe's stderr is kept, not discarded: every failure below prints it.
_saved_postinst="$POSTINST"
POSTINST="$probe_script"
probe_err="$tmp/probe.err"
probe_status=0
probe_output=$(run_postinst "" 2>"$probe_err") || probe_status=$?
POSTINST="$_saved_postinst"
[ "$probe_status" -eq 0 ] || fail "interpreter probe: exited $probe_status; stderr: $(cat "$probe_err")"
probe_exe=$(printf '%s\n' "$probe_output" | sed -n '1p')
probe_grep=$(printf '%s\n' "$probe_output" | sed -n '2p')
probe_mkdir=$(printf '%s\n' "$probe_output" | sed -n '3p')
probe_dirname=$(printf '%s\n' "$probe_output" | sed -n '4p')
# An empty field means the probe did not run, or one of its lookups found nothing: never a pass.
for field in "exe:$probe_exe" "grep:$probe_grep" "mkdir:$probe_mkdir" "dirname:$probe_dirname"; do
    [ -n "${field#*:}" ] || fail "interpreter probe: the ${field%%:*} field is empty; output: [$probe_output]; stderr: $(cat "$probe_err")"
done
case "$PI_SHELL" in
    *busybox*)
        case "$probe_exe" in
            *busybox*) : ;;
            *) fail "interpreter probe: PI_SHELL='$PI_SHELL' should run scripts under busybox, but /proc/\$\$/exe resolved to '$probe_exe'" ;;
        esac
        for pair in "grep:$probe_grep" "mkdir:$probe_mkdir" "dirname:$probe_dirname"; do
            name=${pair%%:*}; resolved=${pair#*:}
            case "$resolved" in
                "$bbshim"/*) : ;;
                *) fail "interpreter probe: $name resolved to '$resolved', not the busybox shim at $bbshim/$name" ;;
            esac
        done
        pass "interpreter probe: PI_SHELL='$PI_SHELL' really runs scripts under busybox ($probe_exe); grep, mkdir and dirname are all the busybox shim"
        ;;
    *)
        case "$probe_exe" in
            *busybox*) fail "interpreter probe: PI_SHELL='$PI_SHELL' unexpectedly resolved to busybox ('$probe_exe')" ;;
            *) : ;;
        esac
        pass "interpreter probe: PI_SHELL='$PI_SHELL' resolves to '$probe_exe' (not busybox); grep='$probe_grep' mkdir='$probe_mkdir' dirname='$probe_dirname'"
        ;;
esac

# Each call must return a FRESH, distinct directory. A counter variable incremented inside a
# function invoked via `$(...)` does not work here -- command substitution runs the function in
# a subshell, so the increment is discarded the moment the subshell exits and every call would
# return the same path. Reproduced directly: with a `next_root` built that way, every single call
# returned "root-1", silently aliasing every test in this file onto one shared directory. `mktemp
# -d` sidesteps the whole class of bug by not needing any counter at all.
next_root() {
    mktemp -d "$tmp/root-XXXXXX"
}

# assert_exact_file FILE LABEL: FILE must be byte-for-byte identical to stdin (a heredoc at the
# call site). A real `cmp`, not a count of matching lines: a substring count (grep -c on the feed
# URL) passes a wrong source name, "src" instead of "src/gz", or an extra prefix on the apk line,
# since each of those still contains the bare URL.
exact_seq=0
assert_exact_file() {
    file=$1; label=$2
    exact_seq=$((exact_seq + 1))
    expected="$tmp/expected-$exact_seq"
    cat > "$expected"
    cmp -s "$file" "$expected" || fail "$label: content mismatch
  actual:
$(cat "$file" 2>/dev/null)
  expected:
$(cat "$expected")"
    pass "$label"
}

# count_matches FILE PATTERN: number of lines in FILE containing PATTERN, as a plain integer. Used
# only where an exact whole-file comparison does not apply. Never a bare `n=$(grep -c ...)`: grep
# -c exits 1 (while still printing "0") when there is no match, and a bare command-substitution
# assignment under `set -e` would abort the whole script right there, silently, before any
# assertion below ever runs.
count_matches() {
    grep -cF "$2" "$1" 2>/dev/null || true
}

# --- 1a: opkg root via bin/opkg, fresh install ----------------------------------------------------
r=$(next_root)
mkdir -p "$r/bin" "$r/etc/opkg"
: > "$r/bin/opkg"; chmod +x "$r/bin/opkg"
run_postinst "$r"
assert_exact_file "$r/etc/opkg/customfeeds.conf" "opkg root via bin/opkg: exact file content" <<EOF
$FEED_URL_OPKG_LINE
EOF
[ ! -e "$r/etc/apk/repositories.d/customfeeds.list" ] || fail "opkg root: an apk file was created"
pass "opkg root via bin/opkg: no apk file created"

# --- 1b: opkg root via usr/bin/opkg (the OTHER half of the opkg detection) ------------------------
r=$(next_root)
mkdir -p "$r/usr/bin"
: > "$r/usr/bin/opkg"; chmod +x "$r/usr/bin/opkg"
run_postinst "$r"
assert_exact_file "$r/etc/opkg/customfeeds.conf" "opkg root via usr/bin/opkg: exact file content" <<EOF
$FEED_URL_OPKG_LINE
EOF

# --- 2: apk root via usr/bin/apk -----------------------------------------------------------------
r=$(next_root)
mkdir -p "$r/usr/bin"
: > "$r/usr/bin/apk"; chmod +x "$r/usr/bin/apk"
run_postinst "$r"
assert_exact_file "$r/etc/apk/repositories.d/customfeeds.list" "apk root via usr/bin/apk: exact file content" <<EOF
$FEED_URL_APK
EOF
[ ! -e "$r/etc/opkg/customfeeds.conf" ] || fail "apk root (usr/bin/apk): an opkg file was created"
pass "apk root via usr/bin/apk: no opkg file created"

# --- 3: apk root via bin/apk (the OTHER half of the apk detection) -------------------------------
r=$(next_root)
mkdir -p "$r/bin"
: > "$r/bin/apk"; chmod +x "$r/bin/apk"
run_postinst "$r"
assert_exact_file "$r/etc/apk/repositories.d/customfeeds.list" "apk root via bin/apk: exact file content" <<EOF
$FEED_URL_APK
EOF

# --- 4: both opkg and apk present: both lines written, each file exact --------------------------
r=$(next_root)
mkdir -p "$r/bin" "$r/usr/bin"
: > "$r/bin/opkg"; chmod +x "$r/bin/opkg"
: > "$r/usr/bin/apk"; chmod +x "$r/usr/bin/apk"
run_postinst "$r"
assert_exact_file "$r/etc/opkg/customfeeds.conf" "both present: opkg file exact content" <<EOF
$FEED_URL_OPKG_LINE
EOF
assert_exact_file "$r/etc/apk/repositories.d/customfeeds.list" "both present: apk file exact content" <<EOF
$FEED_URL_APK
EOF

# --- 5: neither present: clear stderr message, non-zero exit, no file created -------------------
r=$(next_root)
mkdir -p "$r"
err="$tmp/neither.err"
if run_postinst "$r" >"$tmp/neither.out" 2>"$err"; then
    fail "neither opkg nor apk present: postinst exited 0, expected non-zero"
fi
grep -qi "opkg\|apk" "$err" || fail "neither present: stderr does not name opkg/apk (got: $(cat "$err"))"
[ ! -e "$r/etc" ] || fail "neither present: an etc/ tree was created despite refusing"
pass "neither opkg nor apk present: refused with a message, no file created"

# --- 6: the 4.11 case -- etc/apk/repositories.d exists, but only an opkg binary is executable ----
r=$(next_root)
mkdir -p "$r/bin" "$r/etc/apk/repositories.d"
: > "$r/bin/opkg"; chmod +x "$r/bin/opkg"
run_postinst "$r"
assert_exact_file "$r/etc/opkg/customfeeds.conf" "4.11 case: opkg file exact content" <<EOF
$FEED_URL_OPKG_LINE
EOF
[ ! -e "$r/etc/apk/repositories.d/customfeeds.list" ] \
    || fail "4.11 case: an apk customfeeds.list was created even though no apk binary is executable"
pass "4.11 case (apk directory present, no apk binary): opkg line only, detection is by binary"

# --- 7: unterminated last line, opkg target --------------------------------------------------
r=$(next_root)
mkdir -p "$r/bin" "$r/etc/opkg"
: > "$r/bin/opkg"; chmod +x "$r/bin/opkg"
printf 'src/gz existing https://example.test/no-newline-at-eof' > "$r/etc/opkg/customfeeds.conf"
run_postinst "$r"
assert_exact_file "$r/etc/opkg/customfeeds.conf" "opkg unterminated last line: exact file content" <<EOF
src/gz existing https://example.test/no-newline-at-eof
$FEED_URL_OPKG_LINE
EOF

# --- 8: unterminated last line, apk target -------------------------------------------------------
r=$(next_root)
mkdir -p "$r/usr/bin" "$r/etc/apk/repositories.d"
: > "$r/usr/bin/apk"; chmod +x "$r/usr/bin/apk"
printf 'some-other-source-no-newline' > "$r/etc/apk/repositories.d/customfeeds.list"
run_postinst "$r"
assert_exact_file "$r/etc/apk/repositories.d/customfeeds.list" "apk unterminated last line: exact file content" <<EOF
some-other-source-no-newline
$FEED_URL_APK
EOF

# --- 9: a commented-out feed line is left alone, not re-enabled ----------------------------------
r=$(next_root)
mkdir -p "$r/bin" "$r/etc/opkg"
: > "$r/bin/opkg"; chmod +x "$r/bin/opkg"
printf '# %s\n' "$FEED_URL_OPKG_LINE" > "$r/etc/opkg/customfeeds.conf"
run_postinst "$r"
assert_exact_file "$r/etc/opkg/customfeeds.conf" "commented-out line: file untouched exactly" <<EOF
# $FEED_URL_OPKG_LINE
EOF

# --- 10: the same URL under a different source name is left alone -------------------------------
r=$(next_root)
mkdir -p "$r/bin" "$r/etc/opkg"
: > "$r/bin/opkg"; chmod +x "$r/bin/opkg"
printf 'src/gz my_custom_name %s\n' "$FEED_URL_OPKG" > "$r/etc/opkg/customfeeds.conf"
run_postinst "$r"
assert_exact_file "$r/etc/opkg/customfeeds.conf" "renamed source: file untouched exactly" <<EOF
src/gz my_custom_name $FEED_URL_OPKG
EOF

# --- 11: an empty file gets the line appended cleanly --------------------------------------------
r=$(next_root)
mkdir -p "$r/bin" "$r/etc/opkg"
: > "$r/bin/opkg"; chmod +x "$r/bin/opkg"
: > "$r/etc/opkg/customfeeds.conf"
run_postinst "$r"
assert_exact_file "$r/etc/opkg/customfeeds.conf" "empty file: exact content after append" <<EOF
$FEED_URL_OPKG_LINE
EOF

# --- 12: a missing file is created and gets the line ----------------------------------------------
r=$(next_root)
mkdir -p "$r/bin"
: > "$r/bin/opkg"; chmod +x "$r/bin/opkg"
[ ! -e "$r/etc/opkg/customfeeds.conf" ] || fail "test setup bug: customfeeds.conf pre-exists"
run_postinst "$r"
assert_exact_file "$r/etc/opkg/customfeeds.conf" "missing file: exact content after creation" <<EOF
$FEED_URL_OPKG_LINE
EOF

# --- 13: idempotency across two runs (opkg), and distfeeds is never touched ----------------------
r=$(next_root)
mkdir -p "$r/bin" "$r/etc/opkg"
: > "$r/bin/opkg"; chmod +x "$r/bin/opkg"
echo "src/gz base_line https://downloads.openwrt.org/unrelated" > "$r/etc/opkg/customfeeds.conf"
printf 'src/gz openwrt_core https://example.test/dist\n' > "$r/etc/opkg/distfeeds.conf"
cp "$r/etc/opkg/distfeeds.conf" "$tmp/distfeeds-before"

run_postinst "$r"
run_postinst "$r"

assert_exact_file "$r/etc/opkg/customfeeds.conf" "opkg idempotency (2 runs): exact file content" <<EOF
src/gz base_line https://downloads.openwrt.org/unrelated
$FEED_URL_OPKG_LINE
EOF
cmp -s "$tmp/distfeeds-before" "$r/etc/opkg/distfeeds.conf" \
    || fail "idempotency: distfeeds.conf is not byte-identical after running postinst twice"
pass "opkg idempotency: distfeeds.conf untouched across two runs"

# --- 14: apk idempotency across THREE runs. An apk idempotency check that never actually matches
# still leaves exactly 1 line after a SINGLE run (there is nothing to de-duplicate yet), so a
# single-run apk case cannot catch it. Three runs, not two, for a clear margin. --------------------
r=$(next_root)
mkdir -p "$r/usr/bin"
: > "$r/usr/bin/apk"; chmod +x "$r/usr/bin/apk"
run_postinst "$r"
run_postinst "$r"
run_postinst "$r"
assert_exact_file "$r/etc/apk/repositories.d/customfeeds.list" "apk idempotency (3 runs): exact file content" <<EOF
$FEED_URL_APK
EOF

# --- 15-17: each guarded write in postinst must, when it fails, make postinst exit non-zero WITH
# ITS OWN MESSAGE -- never exit 0 with nothing written. Each case forces exactly one guard to
# fail, using a failure that also holds when this suite runs as root (in a container, or under
# `unshare -r`). Permission bits do not stop root, so a read-only file or directory would let
# every one of these writes succeed there and postinst exit 0.
#   - mkdir guard: a regular file sits on the path to the target's parent directory (ENOTDIR).
#   - create guard: the target path is itself a directory (EISDIR).
#   - newline guard and append guard: the target is an existing regular file that is already
#     larger than the file-size limit postinst runs under, so any write to it fails (EFBIG).
# Each assertion checks the LAST line of stderr: the failing command may print its own diagnostic
# first (dash says "cannot create ..." or "printf: I/O error"; BusyBox ash words it differently or
# prints nothing), which these cases do not test. postinst's own message must be the final line.

# run_postinst_limited ROOT: run_postinst under a file-size limit of 8 blocks (4096 bytes: dash
# and BusyBox ash both count `ulimit -f` in 512-byte blocks), with SIGXFSZ ignored so that a write
# past the limit fails with EFBIG instead of the kernel killing postinst. The subshell confines
# both to this one run. postinst's stderr goes to a file as well, and fits well within 4096 bytes.
run_postinst_limited() {
    (
        trap '' XFSZ
        ulimit -f 8
        run_postinst "$1"
    )
}

# write_filler FILE: 120 unrelated feed lines, none containing our feed URL, so that FILE is
# larger than run_postinst_limited's 4096-byte limit before postinst touches it.
write_filler() {
    : > "$1"
    i=0
    while [ "$i" -lt 120 ]; do
        i=$((i + 1))
        printf 'src/gz filler_%03d https://example.test/filler\n' "$i" >> "$1"
    done
    [ "$(wc -c < "$1")" -gt 4096 ] || fail "test setup bug: $1 is not larger than the 4096-byte limit"
}

# --- 15a: the append guard -- an existing, newline-terminated file postinst cannot write to. ----
r=$(next_root)
mkdir -p "$r/bin" "$r/etc/opkg"
: > "$r/bin/opkg"; chmod +x "$r/bin/opkg"
write_filler "$r/etc/opkg/customfeeds.conf"
err="$tmp/append.err"
if run_postinst_limited "$r" >"$tmp/append.out" 2>"$err"; then
    fail "append guard: postinst exited 0, expected non-zero"
fi
expected="postinst: could not write to $r/etc/opkg/customfeeds.conf"
actual=$(tail -n1 "$err")
[ "$actual" = "$expected" ] || fail "append guard: stderr's last line mismatch
  got:      $actual
  expected: $expected
  full stderr: $(cat "$err")"
pass "an existing customfeeds.conf that cannot be written makes postinst exit non-zero with its own message"

# --- 15b: the create guard -- customfeeds.conf does not exist as a file and cannot be created,
# because a directory already has that name. ------------------------------------------------------
r=$(next_root)
mkdir -p "$r/bin" "$r/etc/opkg/customfeeds.conf"
: > "$r/bin/opkg"; chmod +x "$r/bin/opkg"
err="$tmp/create.err"
if run_postinst "$r" >"$tmp/create.out" 2>"$err"; then
    fail "create guard: postinst exited 0, expected non-zero"
fi
expected="postinst: could not create $r/etc/opkg/customfeeds.conf"
actual=$(tail -n1 "$err")
[ "$actual" = "$expected" ] || fail "create guard: stderr's last line mismatch
  got:      $actual
  expected: $expected
  full stderr: $(cat "$err")"
pass "a customfeeds.conf that cannot be created makes postinst exit non-zero with its own message"

# --- 16: the mkdir guard -- a regular file named etc sits where the target's grandparent
# directory would be, so mkdir -p must create etc/opkg and cannot. ------------------------------
r=$(next_root)
mkdir -p "$r/bin"
: > "$r/bin/opkg"; chmod +x "$r/bin/opkg"
: > "$r/etc"
err="$tmp/mkdir.err"
if run_postinst "$r" >"$tmp/mkdir.out" 2>"$err"; then
    fail "mkdir guard: postinst exited 0, expected non-zero"
fi
expected="postinst: could not create directory for $r/etc/opkg/customfeeds.conf"
actual=$(tail -n1 "$err")
[ "$actual" = "$expected" ] || fail "mkdir guard: stderr's last line mismatch
  got:      $actual
  expected: $expected
  full stderr: $(cat "$err")"
pass "a directory that cannot be created makes the mkdir guard exit non-zero with its own message"

# --- 17: the trailing-newline guard -- an existing file whose last line is unterminated (so the
# newline-insertion printf runs before the append) and that postinst cannot write to, so THAT
# printf, not the final append, is what fails. ----------------------------------------------------
r=$(next_root)
mkdir -p "$r/bin" "$r/etc/opkg"
: > "$r/bin/opkg"; chmod +x "$r/bin/opkg"
write_filler "$r/etc/opkg/customfeeds.conf"
printf 'no newline at eof' >> "$r/etc/opkg/customfeeds.conf"
err="$tmp/newline.err"
if run_postinst_limited "$r" >"$tmp/newline.out" 2>"$err"; then
    fail "newline guard: postinst exited 0, expected non-zero"
fi
expected="postinst: could not write to $r/etc/opkg/customfeeds.conf (adding a missing trailing newline)"
actual=$(tail -n1 "$err")
[ "$actual" = "$expected" ] || fail "newline guard: stderr's last line mismatch
  got:      $actual
  expected: $expected
  full stderr: $(cat "$err")"
pass "an unterminated customfeeds.conf that cannot be written makes the newline guard exit non-zero with its own message"

echo "all test-postinst.sh assertions passed"

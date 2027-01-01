#!/bin/sh
# Tests for kit/gl-open-repo-setup.sh and kit/fetch-keyring.sh. Offline. Run under both shells:
#
#   dash kit/tests/test-setup.sh
#   busybox ash kit/tests/test-setup.sh
#
# The scripts under test are started with the same shell. opkg, apk, curl and id are stand-ins put
# first in PATH. They show what the script does for a given answer from a package manager, never
# that a router's package manager gives that answer. KIT_DIR may point at another copy of kit/.
set -eu
umask 077

fail() { printf '%s\n' "FAIL: $*" >&2; exit 1; }
count=0
pass() { count=$((count + 1)); printf '%s\n' "ok - $*"; }

KIT_DIR=${KIT_DIR:-$(cd -- "$(dirname -- "$0")/.." && pwd)}
exe=$(readlink "/proc/$$/exe")
case "$exe" in
    */busybox*) shell="$exe ash" ;;
    *) shell=$exe ;;
esac

tmp=$(mktemp -d)
trap 'rm -rf "${tmp:?}"' EXIT
trap 'exit 1' HUP INT TERM
# gone PATH: remove something below the temporary directory, and nothing else.
gone() {
    case "$1" in "${tmp:?}"/?*) rm -rf "${1:?}" ;; *) fail "refusing to remove '$1'" ;; esac
}
bin=$tmp/bin
mkdir "$bin"
printf '%s\n' y y y y y y y y > "$tmp/typed"
state=$tmp/state
export STATE="$state"

# --- Stand-ins. $STATE/log gets one line per call, arguments in brackets; $STATE/cwd the directory
# an install was made in. Files in $STATE that steer them: installed, usable (for opkg, holding the
# name of the source that gets a list), fail-<call>, fail-after-update, install-lies.
cat > "$bin/opkg" <<'STUB'
#!/bin/sh
line=opkg
for a in "$@"; do line="$line [$a]"; done
printf '%s\n' "$line" >> "$STATE/log"
case "$1" in
    list-installed)
        [ ! -e "$STATE/installed" ] || echo "$2 - 1.0.2"
        exit 0 ;;
    install) pwd > "$STATE/cwd" ;;
esac
echo "opkg noise on standard output"
# The tests offer some input; a call must be given none.
if read -r _; then echo "$1" > "$STATE/stdin-was-open"; fi
[ ! -e "$STATE/fail-$1" ] || exit 255
case "$1" in
    install) [ -e "$STATE/install-lies" ] || : > "$STATE/installed" ;;
    update)
        if [ -e "$STATE/usable" ]; then
            mkdir -p "$GL_OPEN_REPO_ROOT/var/lists"
            echo data > "$GL_OPEN_REPO_ROOT/var/lists/$(cat "$STATE/usable")"
        fi
        [ ! -e "$STATE/fail-after-update" ] || exit 1 ;;
esac
exit 0
STUB
cat > "$bin/apk" <<'STUB'
#!/bin/sh
line=apk
for a in "$@"; do line="$line [$a]"; done
printf '%s\n' "$line" >> "$STATE/log"
url=https://gl-repo.remotetohome.io/apk/noarch/packages.adb
case "$1" in
    list)
        [ ! -e "$STATE/installed" ] || echo "$3-1.0.2 noarch {$3} (GPL-3.0-or-later) [installed]"
        exit 0 ;;
    policy)
        printf '%s\n' "$2 policy:" "  1.0.2:" "    lib/apk/db/installed"
        if [ -e "$STATE/usable" ]; then printf '%s\n' "  1.0.2:" "    $url"
        else echo "WARNING: opening $url: UNTRUSTED signature" >&2; fi
        exit 0 ;;
esac
echo "apk noise on standard output"
if read -r _; then echo "$1" > "$STATE/stdin-was-open"; fi
call=$1
if [ "$1" = add ] && [ "$2" = --allow-untrusted ]; then call=install; pwd > "$STATE/cwd"; fi
[ ! -e "$STATE/fail-$call" ] || exit 1
[ "$call" != install ] || [ -e "$STATE/install-lies" ] || : > "$STATE/installed"
[ "$call" != update ] || [ ! -e "$STATE/fail-after-update" ] || exit 1
exit 0
STUB
cat > "$bin/id" <<'STUB'
#!/bin/sh
cat "$STATE/uid"
STUB
# Serves $STATE/served/<name>; any other use fails.
cat > "$bin/curl" <<'STUB'
#!/bin/sh
[ "$#" -eq 4 ] && [ "$1" = -fsS ] && [ "$2" = -o ] || exit 99
printf '%s\n' "$4" >> "$STATE/curl-log"
cp "$STATE/served/${4##*/}" "$3"
STUB
chmod 755 "$bin"/*
PATH=$bin:$PATH
export PATH

# Some BusyBox builds run their own `id` whatever PATH says. There, root comes from a user
# namespace and "not root" from being an ordinary user.
mkdir "$state"
echo 4242 > "$state/uid"
as_root=
# shellcheck disable=SC2086 # $shell and $as_root are command lines, here and below
if [ "$($shell -c 'id -u')" != 4242 ]; then
    as_root="unshare -r"
    [ "$($as_root $shell -c 'id -u')" = 0 ] || fail "these tests need a way to act as root"
    [ "$($shell -c 'id -u')" != 0 ] || fail "these tests need a way to act as an ordinary user"
fi

# A kit with small made-up keyring files, and a KEYRING that matches them.
IPK=gl-open-repo-keyring_9.9.9_all.ipk
APK=gl-open-repo-keyring-9.9.9.apk
make_dir() {  # DIR
    mkdir -p "$1"
    echo "made-up ipk" > "$1/$IPK"
    echo "made-up apk" > "$1/$APK"
    ipk_sum=$(sha256sum < "$1/$IPK"); ipk_sum=${ipk_sum%% *}
    apk_sum=$(sha256sum < "$1/$APK"); apk_sum=${apk_sum%% *}
    L1="version 9.9.9"; L2="ipk $IPK $ipk_sum"; L3="apk $APK $apk_sum"
    printf '%s\n' "$L1" "$L2" "$L3" > "$1/KEYRING"
    cp "$KIT_DIR/gl-open-repo-setup.sh" "$1/"
}

# fresh PROGRAM...: a new router root holding these programs, and a new carried directory.
n=0
fresh() {
    n=$((n + 1))
    gone "$state"; mkdir "$state"; : > "$state/log"; echo 0 > "$state/uid"
    root=$tmp/root$n
    mkdir -p "$root/etc/opkg" "$root/etc/apk" "$root/bin" "$root/usr/bin"
    printf '%s\n' "dest root /" "lists_dir ext /var/lists" "option overlay_root /overlay" \
        > "$root/etc/opkg.conf"
    printf '%s\n' "# a comment" "src/gz other https://example.invalid/x" \
        "src/gz gl_open_repo https://gl-repo.remotetohome.io/opkg/all" \
        > "$root/etc/opkg/customfeeds.conf"
    for program in "$@"; do : > "$root/$program"; chmod 755 "$root/$program"; done
    d=$tmp/dir$n
    make_dir "$d"
}

run_script() {  # a whole command line
    rc=0
    GL_OPEN_REPO_ROOT="$root" "$@" > "$tmp/out" 2> "$tmp/err" < "$tmp/typed" || rc=$?
}
# shellcheck disable=SC2086
setup() { run_script $as_root $shell "$d/gl-open-repo-setup.sh" "$@"; }
# shellcheck disable=SC2086
setup_as_user() { echo 1000 > "$state/uid"; run_script $shell "$d/gl-open-repo-setup.sh" "$@"; }

expect() {  # LABEL EXIT-CODE STATUS-WORD
    if [ -n "$3" ]; then printf '%s\n' "$3" > "$tmp/want"; else : > "$tmp/want"; fi
    [ "$rc" -eq "$2" ] || fail "$1: exit $rc, expected $2; standard error: $(cat "$tmp/err")"
    cmp -s "$tmp/out" "$tmp/want" || fail "$1: standard output '$(cat "$tmp/out")', expected '$3'"
    [ ! -e "$state/stdin-was-open" ] || fail "$1: a call could read standard input"
    pass "$1: exit $2, standard output '$3'"
}
expect_calls() {  # LABEL CALL...
    label=$1; shift
    : > "$tmp/want"
    for c in "$@"; do printf '%s\n' "$c" >> "$tmp/want"; done
    cmp -s "$state/log" "$tmp/want" || fail "$label: calls were:
$(cat "$state/log")
expected:
$(cat "$tmp/want")"
    pass "$label: exactly the expected calls, in order"
}
expect_err() {  # LABEL TEXT
    grep -qF -- "$2" "$tmp/err" || fail "$1: standard error lacks '$2': $(cat "$tmp/err")"
    pass "$1: standard error says '$2'"
}
expect_from() {  # LABEL DIR
    [ "$(cat "$state/cwd")" = "$2" ] || fail "$1: installed from $(cat "$state/cwd"), not $2"
    pass "$1: the file installed is the one in DIR"
}

P=gl-open-repo-keyring
O_LIST="opkg [list-installed] [$P]"
O_INST="opkg [install] [./$IPK]"
O_UP="opkg [update]"
O_UPG="opkg [upgrade] [$P]"
A_LIST="apk [list] [--installed] [$P]"
A_INST="apk [add] [--allow-untrusted] [./$APK]"
A_UP="apk [update]"
A_ADD="apk [add] [$P]"
A_POL="apk [policy] [$P]"
A_UPG="apk [upgrade] [$P]"

# --- Usage ---------------------------------------------------------------------------------------
for args in "" "remove" "--help" "add a b" "status a b"; do
    fresh bin/opkg
    # shellcheck disable=SC2086
    setup $args
    expect "usage: '$args'" 64 ""
    expect_calls "usage: '$args'"
done
fresh bin/opkg
setup add ""
expect "usage: an empty DIR" 64 ""
expect_calls "usage: an empty DIR"

# --- status --------------------------------------------------------------------------------------
for where in bin/opkg usr/bin/opkg bin/apk usr/bin/apk; do
    case "$where" in *opkg) list=$O_LIST ;; *) list=$A_LIST ;; esac
    fresh "$where"
    setup status
    expect "status, $where, not installed" 0 absent
    expect_calls "status, $where" "$list"
    : > "$state/installed"
    setup status
    expect "status, $where, installed" 0 present
done
fresh bin/opkg
setup_as_user status
expect "status as an ordinary user" 0 absent
fresh
setup status
expect "status, no package manager" 2 ""
expect_calls "status, no package manager"

# --- add: refusals before anything is done ---------------------------------------------------------
fresh
setup add
expect "add, no package manager" 2 ""
expect_calls "add, no package manager"
fresh bin/opkg
setup_as_user add
expect "add, not root" 77 ""
expect_calls "add, not root"
fresh bin/opkg
mv "$bin/opkg" "$tmp/opkg-away"
setup add
mv "$tmp/opkg-away" "$bin/opkg"
expect "add, opkg not in PATH" 2 ""

for pm in opkg apk; do
    case $pm in opkg) list=$O_LIST ;; *) list=$A_LIST ;; esac
    fresh usr/bin/$pm
    : > "$state/installed"
    setup add
    expect "add, $pm, already installed" 0 present
    expect_calls "add, $pm, already installed" "$list"
done

# --- add: the whole run ----------------------------------------------------------------------------
fresh bin/opkg
echo gl_open_repo > "$state/usable"
setup add
expect "add, opkg" 0 added
expect_calls "add, opkg" "$O_LIST" "$O_INST" "$O_LIST" "$O_UP" "$O_UPG"
expect_from "add, opkg" "$d"
expect_err "add, opkg: the package manager's own output" "opkg noise"

fresh usr/bin/apk
: > "$state/usable"
setup add
expect "add, apk" 0 added
expect_calls "add, apk" "$A_LIST" "$A_INST" "$A_LIST" "$A_UP" "$A_ADD" "$A_POL" "$A_UPG"
[ "$(grep -c allow-untrusted "$state/log")" -eq 1 ] || fail "--allow-untrusted is not used once"
pass "add, apk: --allow-untrusted is used exactly once, on the file"
expect_from "add, apk" "$d"
expect_err "add, apk: the package manager's own output" "apk noise"

grep -v '^ *#' "$KIT_DIR/gl-open-repo-setup.sh" > "$tmp/code"
[ "$(grep -c -e '--allow-untrusted' "$tmp/code")" -eq 1 ] ||
    fail "--allow-untrusted is not in the code exactly once"
if grep -q -e '--force' -e '--no-check' -e '--nodeps' "$tmp/code"; then
    fail "the code holds another override option"
fi
pass "the code holds --allow-untrusted once and no other override option"

# --- Both package managers -------------------------------------------------------------------------
fresh bin/opkg usr/bin/apk
: > "$root/etc/apk/world"; : > "$state/usable"
setup add
expect "both, with /etc/apk/world" 0 added
expect_err "both, with /etc/apk/world" "Using apk"
if grep -q '^opkg' "$state/log"; then fail "both, with /etc/apk/world: opkg was called"; fi
pass "both, with /etc/apk/world: opkg is not called"
fresh bin/opkg usr/bin/apk
echo gl_open_repo > "$state/usable"
setup add
expect "both, without /etc/apk/world" 0 added
expect_err "both, without /etc/apk/world" "Using opkg"
if grep -q '^apk' "$state/log"; then fail "both, without /etc/apk/world: apk was called"; fi
pass "both, without /etc/apk/world: apk is not called"

# --- Bad carried files -----------------------------------------------------------------------------
# refused LABEL: for each package manager, after the change that `spoil` makes to $d, nothing is
# installed. `spoil` may use $file, the keyring file that package manager needs.
refused() {
    for pm in opkg apk; do
        case $pm in opkg) list=$O_LIST; file=$IPK ;; *) list=$A_LIST; file=$APK ;; esac
        fresh bin/$pm
        spoil
        setup add
        expect "$1, $pm" 3 ""
        expect_calls "$1, $pm" "$list"
    done
}
lines() { printf '%s\n' "$@" > "$d/KEYRING"; }
upper() { printf '%s\n' "$1" | tr a-f A-F; }

spoil() { gone "$d/KEYRING"; }
refused "no KEYRING"
spoil() { mv "$d/KEYRING" "$d/K"; ln -s K "$d/KEYRING"; }
refused "KEYRING is a link"
spoil() { : > "$d/KEYRING"; }
refused "empty KEYRING"
spoil() { lines "$L1" "$L2"; }
refused "two lines"
spoil() { lines "$L1" "$L2" "$L3" "$L3"; }
refused "four lines"
spoil() { lines "$L1" "$L2" "$L3" ""; }
refused "an empty fourth line"
spoil() { printf x >> "$d/KEYRING"; }
refused "unfinished text after line 3"
spoil() { printf '%s\n%s\n%s' "$L1" "$L2" "$L3" > "$d/KEYRING"; }
refused "no final newline"
spoil() { lines "$L1" "$L3" "$L2"; }
refused "apk line before ipk line"
spoil() { lines "$L2" "$L1" "$L3"; }
refused "version not first"
spoil() { lines "version " "$L2" "$L3"; }
refused "empty version"
spoil() { lines "version 9.9x" "$L2" "$L3"; }
refused "malformed version"
spoil() { lines "version  9.9.9" "$L2" "$L3"; }
refused "two spaces in the version line"
spoil() { lines "$L1" "ipk  $IPK $ipk_sum" "apk  $APK $apk_sum"; }
refused "two spaces before the file name"
spoil() { lines "$L1" "$L2 " "$L3 "; }
refused "trailing space"
spoil() { printf '%s\r\n' "$L1" "$L2" "$L3" > "$d/KEYRING"; }
refused "CRLF line ends"
spoil() { lines "$L1" "ipk $IPK" "apk $APK"; }
refused "no checksum"
spoil() { lines "$L1" "ipk $IPK ${ipk_sum%?}" "apk $APK ${apk_sum%?}"; }
refused "short checksum"
spoil() { lines "$L1" "ipk $IPK ${ipk_sum}0" "apk $APK ${apk_sum}0"; }
refused "long checksum"
spoil() { lines "$L1" "ipk $IPK $(upper "$ipk_sum")" "apk $APK $(upper "$apk_sum")"; }
refused "uppercase checksum"
spoil() { lines "$L1" "ipk $APK $apk_sum" "apk $IPK $ipk_sum"; }
refused "the two file names swapped"
spoil() {
    mkdir "$d/${P}_x"
    cp "$d/$IPK" "$d/$APK" "$d/${P}_x/"
    lines "$L1" "ipk ${P}_x/$IPK $ipk_sum" "apk ${P}_x/$APK $apk_sum"
}
refused "a file name with a directory in it"
spoil() {
    cp "$d/$IPK" "$d/other.ipk"; cp "$d/$APK" "$d/other.apk"
    lines "$L1" "ipk other.ipk $ipk_sum" "apk other.apk $apk_sum"
}
refused "another package's file name"

spoil() { lines "Version 9.9.9" "$L2" "$L3"; }
refused "another word before the version"
spoil() { lines "$L1" "deb $IPK $ipk_sum" "$L3"; }
refused "another word in place of ipk"
spoil() { lines "$L1" "$L2" "deb $APK $apk_sum"; }
refused "another word in place of apk"

# The line this router does not need is checked too. Here no later comparison with a real file can
# hide a checksum that is not well-formed.
other_line() {  # LABEL IPK-CHECKSUM APK-CHECKSUM
    fresh bin/opkg
    lines "$L1" "$L2" "apk $APK $3"
    setup add
    expect "opkg, apk line with $1" 3 ""
    fresh bin/apk
    lines "$L1" "ipk $IPK $2" "$L3"
    setup add
    expect "apk, ipk line with $1" 3 ""
}
other_line "a word as checksum" nonsense nonsense
other_line "a short checksum" "${ipk_sum%?}" "${apk_sum%?}"
other_line "a long checksum" "${ipk_sum}0" "${apk_sum}0"
other_line "an uppercase checksum" "$(upper "$ipk_sum")" "$(upper "$apk_sum")"

spoil() { gone "$d/$file"; }
refused "keyring file missing"
spoil() { mv "$d/$file" "$d/real"; ln -s real "$d/$file"; }
refused "keyring file is a link"
spoil() { gone "$d/$file"; mkdir "$d/$file"; }
refused "keyring file is a directory"
spoil() { echo changed >> "$d/$file"; }
refused "wrong checksum"
# Only the file this router needs has to be there.
fresh bin/opkg
gone "$d/$APK"; echo gl_open_repo > "$state/usable"
setup add
expect "opkg, the apk file is not needed" 0 added

# --- Failures after the checks -----------------------------------------------------------------------
for pm in opkg apk; do
    case $pm in
        opkg) list=$O_LIST; inst=$O_INST ;;
        *) list=$A_LIST; inst=$A_INST ;;
    esac
    fresh bin/$pm
    : > "$state/fail-install"
    setup add
    expect "$pm, the install fails" 4 ""
    expect_calls "$pm, the install fails" "$list" "$inst"
    fresh bin/$pm
    : > "$state/install-lies"
    setup add
    expect "$pm, the install reports success but nothing is installed" 4 ""
    expect_calls "$pm, nothing is installed" "$list" "$inst" "$list"

    # A refresh that fails because of another source, and one that passes without this feed.
    fresh bin/$pm
    echo gl_open_repo > "$state/usable"; : > "$state/fail-after-update"
    setup add
    expect "$pm, the refresh fails but this feed is usable" 0 added
    expect_err "$pm, the refresh fails" "another source"
    fresh bin/$pm
    setup add
    expect "$pm, the refresh passes but this feed is not usable" 5 added-not-refreshed
    expect_err "$pm, not usable" "The keyring is installed"
    expect_err "$pm, not usable" "could not be read"
    expect_err "$pm, not usable" "again later"
    case $pm in
        opkg) expect_calls "opkg, not usable" "$O_LIST" "$O_INST" "$O_LIST" "$O_UP" ;;
        *) expect_calls "apk, not usable" \
            "$A_LIST" "$A_INST" "$A_LIST" "$A_UP" "$A_ADD" "$A_POL" ;;
    esac
    fresh bin/$pm
    : > "$state/fail-update"
    setup add
    expect "$pm, the refresh fails and this feed is not usable" 5 added-not-refreshed

    fresh bin/$pm
    echo gl_open_repo > "$state/usable"; : > "$state/fail-upgrade"
    setup add
    expect "$pm, the keyring upgrade fails" 0 added
    expect_err "$pm, the keyring upgrade fails" "newer keyring failed"
done
fresh bin/apk
: > "$state/usable"; : > "$state/fail-add"
setup add
expect "apk, adding by name fails" 0 added
expect_err "apk, adding by name fails" "apk add $P"

# --- Which opkg list counts -------------------------------------------------------------------------
fresh bin/opkg
echo other > "$state/usable"
setup add
expect "opkg, only another source has a list" 5 added-not-refreshed
fresh bin/opkg
mkdir -p "$root/var/lists"; : > "$root/var/lists/gl_open_repo"
setup add
expect "opkg, this feed's list is empty" 5 added-not-refreshed
fresh bin/opkg
printf 'src/gz my_name https://gl-repo.remotetohome.io/opkg/all/' \
    > "$root/etc/opkg/customfeeds.conf"
echo my_name > "$state/usable"
setup add
expect "opkg, the owner gave this feed another name" 0 added
fresh bin/opkg
echo '#src/gz gl_open_repo https://gl-repo.remotetohome.io/opkg/all' \
    > "$root/etc/opkg/customfeeds.conf"
echo gl_open_repo > "$state/usable"
setup add
expect "opkg, this feed is commented out" 5 added-not-refreshed
fresh bin/opkg
gone "$root/etc/opkg/customfeeds.conf"
setup add
expect "opkg, no source file" 5 added-not-refreshed
fresh bin/opkg
echo "dest root /" > "$root/etc/opkg.conf"
echo gl_open_repo > "$state/usable"
setup add
expect "opkg, no lists_dir" 5 added-not-refreshed

# --- DIR --------------------------------------------------------------------------------------------
for pm in opkg apk; do
    fresh bin/$pm
    echo gl_open_repo > "$state/usable"
    s="$tmp/with a space $n"
    make_dir "$s"
    gone "$d/KEYRING"
    setup add "$s"
    expect "$pm, DIR with a space" 0 added
    expect_from "$pm, DIR with a space" "$s"
done
fresh bin/opkg
echo gl_open_repo > "$state/usable"
make_dir "$tmp/rel/-"
before=$(pwd)
cd "$tmp/rel"
setup add -
cd "$before"
expect "a relative DIR named -" 0 added
expect_from "a relative DIR named -" "$tmp/rel/-"
fresh bin/opkg
echo gl_open_repo > "$state/usable"
cd "$d"
# shellcheck disable=SC2086
run_script $as_root $shell gl-open-repo-setup.sh add
cd "$before"
expect "no DIR, started by its bare name" 0 added
expect_from "no DIR, started by its bare name" "$d"

# --- fetch-keyring.sh ---------------------------------------------------------------------------------
reader() { sed -n '/^# --- KEYRING reader/,/^# --- end of the KEYRING reader/p' "$1"; }
reader "$KIT_DIR/gl-open-repo-setup.sh" > "$tmp/reader1"
reader "$KIT_DIR/fetch-keyring.sh" > "$tmp/reader2"
[ -s "$tmp/reader1" ] || fail "the KEYRING reader was not found"
cmp -s "$tmp/reader1" "$tmp/reader2" || fail "the two KEYRING readers differ"
pass "both scripts hold the same KEYRING reader"

fresh bin/opkg
k=$tmp/kit
make_dir "$k"
mkdir "$tmp/files" "$tmp/work"
mv "$k/$IPK" "$k/$APK" "$tmp/files/"
cp "$KIT_DIR/fetch-keyring.sh" "$k/"
# shellcheck disable=SC2086
fetch() { run_script $shell "$k/fetch-keyring.sh" "$@"; }
# nothing_left LABEL: no DEST, and no temporary directory beside it.
nothing_left() {
    [ -z "$(ls -A "$tmp/work")" ] || fail "$1: left behind: $(ls -A "$tmp/work")"
    pass "$1: nothing is left behind"
}
fetched() {  # LABEL DEST
    printf '%s\n' "$APK" "$IPK" KEYRING gl-open-repo-setup.sh | sort > "$tmp/want"
    find "$2" -mindepth 1 | sed 's|.*/||' | sort > "$tmp/have"
    cmp -s "$tmp/want" "$tmp/have" || fail "$1: DEST holds: $(cat "$tmp/have")"
    for f in "$tmp/files/$APK" "$tmp/files/$IPK" "$k/KEYRING" "$k/gl-open-repo-setup.sh"; do
        cmp -s "$f" "$2/${f##*/}" || fail "$1: ${f##*/} differs"
    done
    pass "$1: DEST holds exactly the four files"
    [ "$(stat -c %a "$2" "$2"/* | sort -u | tr '\n' ' ')" = "644 755 " ] || fail "$1: file modes"
    pass "$1: the modes are 755 and 644"
    [ "$(ls -A "${2%/*}")" = "${2##*/}" ] || fail "$1: something is left beside DEST"
    pass "$1: nothing else is beside DEST"
}

fetch --from "$tmp/files" "$tmp/work/a dest/"
expect "fetch, --from" 0 ""
fetched "fetch, --from" "$tmp/work/a dest"
[ ! -e "$state/curl-log" ] || fail "fetch, --from: something was downloaded"
pass "fetch, --from: nothing is downloaded"
echo gl_open_repo > "$state/usable"
# shellcheck disable=SC2086
run_script $as_root $shell "$tmp/work/a dest/gl-open-repo-setup.sh" add
expect "the fetched directory works for add" 0 added
fetch --from "$tmp/files" "$tmp/work/a dest"
expect "fetch, DEST is not empty" 1 ""
expect_err "fetch, DEST is not empty" "is not an empty directory"
fetched "fetch, DEST is not empty: unchanged" "$tmp/work/a dest"
gone "$tmp/work/a dest"
mkdir "$tmp/work/empty"
fetch "$tmp/work/empty" --from "$tmp/files"
expect "fetch, DEST is an empty directory" 0 ""
fetched "fetch, DEST is an empty directory" "$tmp/work/empty"
gone "$tmp/work/empty"

mkdir "$state/served"
cp "$tmp/files"/* "$state/served/"
fetch "$tmp/work/d"
expect "fetch, downloading with a stand-in curl" 0 ""
fetched "fetch, downloading" "$tmp/work/d"
printf '%s\n' "https://gl-repo.remotetohome.io/opkg/all/$IPK" \
    "https://gl-repo.remotetohome.io/apk/noarch/$APK" > "$tmp/want"
cmp -s "$tmp/want" "$state/curl-log" || fail "fetch: addresses were $(cat "$state/curl-log")"
pass "fetch, downloading: the two addresses are the feed's"
gone "$tmp/work/d"
gone "$state/served/$APK"
fetch "$tmp/work/d"
expect "fetch, a download fails" 1 ""
nothing_left "fetch, a download fails"

for name in "$IPK" "$APK"; do
    cp "$tmp/files/$name" "$tmp/saved"
    echo changed >> "$tmp/files/$name"
    fetch --from "$tmp/files" "$tmp/work/d"
    expect "fetch, wrong $name" 1 ""
    nothing_left "fetch, wrong $name"
    gone "$tmp/files/$name"
    fetch --from "$tmp/files" "$tmp/work/d"
    expect "fetch, missing $name" 1 ""
    nothing_left "fetch, missing $name"
    cp "$tmp/saved" "$tmp/files/$name"
done
echo "version 1" > "$k/KEYRING"
fetch --from "$tmp/files" "$tmp/work/d"
expect "fetch, malformed KEYRING" 1 ""
expect_err "fetch, malformed KEYRING" "malformed"
nothing_left "fetch, malformed KEYRING"
for args in "" "--from" "--from $tmp/files" "--other $tmp/work/d" "$tmp/work/d $tmp/work/e"; do
    # shellcheck disable=SC2086
    fetch $args
    expect "fetch, wrong usage" 64 ""
done
nothing_left "fetch, wrong usage"

# --- The KEYRING this kit ships -----------------------------------------------------------------------
# It is well-formed when the script gets as far as looking for the file it names.
for pm in opkg apk; do
    fresh bin/$pm
    cp "$KIT_DIR/KEYRING" "$d/KEYRING"
    file=$(sed -n "s/^$(echo $pm | sed s/opkg/ipk/) \([^ ]*\) .*/\1/p" "$d/KEYRING")
    setup add
    expect "the shipped KEYRING without its files, $pm" 3 ""
    expect_err "the shipped KEYRING is well-formed, $pm" "$file in "
done

printf '%s\n' "all $count checks passed under: $shell"

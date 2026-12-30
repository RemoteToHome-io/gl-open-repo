#!/bin/sh
# Builds dist/gl-open-repo-keyring_<VERSION>_all.ipk from this directory's VERSION, control and
# postinst files, plus the signing keys named in $KEYS_DIR/FINGERPRINTS. Deterministic given the
# same inputs and SOURCE_DATE_EPOCH: building twice and diffing the two ipks byte-for-byte must
# show no difference.
#
# POSIX sh, no bashisms, no glrepo/Python dependency -- this must run in any clean container that
# has GNU tar (required: --sort, --owner, --group, --numeric-owner, --format=gnu and --mtime=@N
# are GNU extensions, not available from POSIX tar or BSD/bsdtar), gzip and coreutils. It does not
# invoke usign or apk: FINGERPRINTS lines are checked for SHAPE and the referenced key files for
# PRESENCE only, never for cryptographic validity -- signing and verification are the publishing
# pipeline's job, not this script's.
#
# FINGERPRINTS lists the working keys, one 'usign <fingerprint>' or 'apk <key id>' line each, then
# optionally one 'usign-reserve <fingerprint>' and one 'apk-reserve <key id>' line, in that order.
# A reserve key is shipped exactly like a working one: routers trust it, and nothing is signed with it.
#
# Inputs (all optional):
#   KEYS_DIR          default: the "keys" directory beside this repo's root (sibling of keyring/)
#   SOURCE_DATE_EPOCH  default: 0 (digits only)
#   OUT               default: "dist", resolved against the caller's current directory
set -eu

CDPATH=

# Fixed regardless of the caller's environment: mkdir/cp/redirection modes must not depend on the
# build host's umask, or two builds on different machines with the same SOURCE_DATE_EPOCH could
# still differ in mode bits even though every mode this script cares about is set explicitly below
# anyway (chmod on every staged file). This only affects the tar/gzip container files themselves
# (debian-binary, data.tar.gz, control.tar.gz at the outer level) and the directory entries tar
# creates implicitly while archiving "." -- neither is covered by an explicit chmod.
umask 022

die() {
    # printf, not echo: dash's own `echo` interprets backslash escapes in its argument by
    # default (verified directly: `echo "a\nb"` prints a real newline under dash, but the
    # literal two characters under BusyBox ash's `echo` -- the two shells even disagree with
    # each other). A rejected value can contain arbitrary bytes, including literal backslash
    # sequences, and this message must show them exactly as given, not reinterpreted.
    printf '%s\n' "build.sh: $*" >&2
    exit 1
}

# require_regular_file PATH: refuse anything that is not, itself, a plain regular file. -L is
# checked FIRST and separately from -f: -f FOLLOWS a symlink and reports true for a symlink that
# points at a real regular file elsewhere, so a symlinked key, a symlinked postinst, or a
# symlinked control/VERSION file would otherwise be silently packaged with whatever an attacker
# (or a broken checkout) pointed it at -- up to and including files far outside this tree.
require_regular_file() {
    if [ -L "$1" ]; then
        die "refusing a symlink: $1"
    fi
    if [ ! -f "$1" ]; then
        die "missing or not a regular file: $1"
    fi
}

SELF_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(cd -- "$SELF_DIR/.." && pwd)

KEYS_DIR=${KEYS_DIR:-"$REPO_ROOT/keys"}
SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-0}
OUT=${OUT:-dist}

# KEYS_DIR itself must not be a symlink, for the same reason every file under it must not be:
# a symlinked directory would transparently redirect every path this script builds beneath it
# (FINGERPRINTS, every key) to wherever the link points, unchecked by any of the per-file
# require_regular_file calls below, since those only ever see the already-resolved path.
if [ -L "$KEYS_DIR" ]; then
    die "refusing a symlinked KEYS_DIR: $KEYS_DIR"
fi

case "$SOURCE_DATE_EPOCH" in
    ''|*[!0-9]*) die "SOURCE_DATE_EPOCH must be digits only, got: '$SOURCE_DATE_EPOCH'" ;;
esac

require_regular_file "$SELF_DIR/VERSION"
VERSION=$(cat "$SELF_DIR/VERSION")

# Validate VERSION in two passes. The character-set check runs FIRST and examines the value as one
# whole string (a shell `case` glob, not a line-oriented tool): a VERSION file holding more than
# one physical line -- an embedded newline used to smuggle a second control field past a check
# that only looked at the first line -- fails here because the embedded newline itself is a
# character outside [0-9.-], not because anything reads the file line by line. Only after the
# character set is confirmed safe does the second pass check the actual version grammar
# (one or more dot-separated all-digit fields, with an optional final "-digits" release suffix);
# splitting on "-" and then on "." this way sidesteps a well-known `expr STRING : REGEX` pitfall,
# where a pattern containing ANY \(...\) group makes expr return that group's captured text
# instead of a match length, which silently breaks a length-based full-match check.
case "$VERSION" in
    ''|*[!0-9.-]*) die "VERSION must contain only digits, '.' and '-': '$VERSION'" ;;
esac
case "$VERSION" in
    *-*)
        case "$VERSION" in
            *-*-*) die "VERSION may contain at most one '-': '$VERSION'" ;;
        esac
        _dotted=${VERSION%-*}
        _release=${VERSION#*-}
        case "$_release" in
            ''|*[!0-9]*) die "VERSION's '-' suffix must be one or more digits: '$VERSION'" ;;
        esac
        ;;
    *)
        _dotted="$VERSION"
        ;;
esac
[ -n "$_dotted" ] || die "VERSION has nothing before its '-' suffix: '$VERSION'"
case "$_dotted" in
    .*|*.|*..*) die "VERSION has an empty dot-separated field: '$VERSION'" ;;
esac
_saved_ifs=$IFS
IFS=.
# word-splitting on IFS=. is the point: this splits _dotted into its dot-separated fields.
# `set -f` disables pathname expansion for this one line: verified directly that WITHOUT it, an
# unquoted `set -- $_dotted` on a value such as "0*" silently expands to whatever filename in the
# CURRENT DIRECTORY happens to match, rather than raising an error or preserving the literal text
# -- an environment-dependent hazard. _dotted has already passed the [0-9.-] character-set check
# above (which excludes "*"), but `set -f` does not depend on that check having run, so this stays
# safe even if that check were ever removed or changed.
set -f
# shellcheck disable=SC2086
set -- $_dotted
set +f
IFS=$_saved_ifs
for _field in "$@"; do
    case "$_field" in
        ''|*[!0-9]*) die "VERSION field '$_field' is not all-digits: '$VERSION'" ;;
    esac
done

require_regular_file "$KEYS_DIR/FINGERPRINTS"

# A literal carriage-return character, for the CRLF-specific diagnostic below. Checked before the
# generic hex-shape test so a Windows-line-ending FINGERPRINTS file is reported precisely, not as
# an undifferentiated "not lowercase hex".
CR=$(printf '\r')

# --- Parse and shape-validate every line of FINGERPRINTS before touching the filesystem for any
# key it names. The shape check (usign: 16 lowercase hex; apk: 32 lowercase hex) is a security
# boundary, not a formatting nicety: these values become file paths staged into the package
# (etc/opkg/keys/<fp>, etc/apk/keys/gl-open-repo-<keyid>.pem), so a value such as "../../x" must
# be refused before it is ever used to build a path. Every line's shape is checked before any
# file-existence check runs, so a malformed line is refused even if referenced key files are
# never generated at all. A fingerprint or key id listed twice is refused outright: FINGERPRINTS
# drives both the staged file set and the keep.d list, and a silently-deduplicated repeat would
# make those two derivations diverge from what a naive line count implies.
usign_fps=""
apk_ids=""
usign_reserve=""
apk_reserve=""
usign_count=0
apk_count=0
line_no=0

# check_value WHAT VALUE LENGTH: the shape check of one line's fingerprint or key id, on $line_no and
# $fp_line. WHAT names the value in the refusal.
check_value() {
    case "$2" in
        *"$CR"*)
            # The raw line is deliberately not echoed here: it contains the very carriage return
            # this message reports, and printing it verbatim moves the terminal cursor back to
            # column 0, silently overwriting what follows it -- exactly the kind of thing that
            # makes a real CRLF byte invisible to a human reading the output. State the fact and
            # the line number instead.
            die "FINGERPRINTS line $line_no: $1 contains a carriage return (CRLF line ending?)" ;;
    esac
    case "$2" in
        *[!0-9a-f]*|"")
            die "FINGERPRINTS line $line_no: $1 is not lowercase hex: '$fp_line'" ;;
    esac
    [ ${#2} -eq "$3" ] ||
        die "FINGERPRINTS line $line_no: $1 must be $3 lowercase hex characters, got ${#2}: '$fp_line'"
}

# refuse_after_reserve: a working key's line must come before every reserve line, so that the file has
# one form.
refuse_after_reserve() {
    [ -z "$usign_reserve$apk_reserve" ] ||
        die "FINGERPRINTS line $line_no: a working key is listed after a reserve key: '$fp_line'"
}
# `read` cannot represent a NUL byte: the shell's string type is NUL-terminated internally, so
# any NUL in a line is silently dropped from $fp_line rather than raising an error. A
# FINGERPRINTS file containing NUL bytes is already corrupt input by construction (nothing that
# writes this file legitimately would ever emit one), so this is accepted and documented, not
# worked around -- the shape checks below still refuse whatever the NUL-stripped remainder
# looks like, on the same terms as any other malformed line.
while IFS= read -r fp_line || [ -n "$fp_line" ]; do
    line_no=$((line_no + 1))
    [ -n "$fp_line" ] || continue
    case "$fp_line" in
        "usign "*)
            fp=${fp_line#usign }
            check_value "usign fingerprint" "$fp" 16
            refuse_after_reserve
            case " $usign_fps " in
                *" $fp "*) die "FINGERPRINTS line $line_no: duplicate usign fingerprint: $fp" ;;
            esac
            usign_fps="$usign_fps $fp"
            usign_count=$((usign_count + 1))
            ;;
        "apk "*)
            id=${fp_line#apk }
            check_value "apk key id" "$id" 32
            refuse_after_reserve
            case " $apk_ids " in
                *" $id "*) die "FINGERPRINTS line $line_no: duplicate apk key id: $id" ;;
            esac
            apk_ids="$apk_ids $id"
            apk_count=$((apk_count + 1))
            ;;
        "usign-reserve "*)
            fp=${fp_line#usign-reserve }
            check_value "usign-reserve fingerprint" "$fp" 16
            [ -z "$usign_reserve" ] ||
                die "FINGERPRINTS line $line_no: a second usign-reserve line: '$fp_line'"
            [ -z "$apk_reserve" ] ||
                die "FINGERPRINTS line $line_no: usign-reserve is listed after apk-reserve: '$fp_line'"
            case " $usign_fps " in
                *" $fp "*) die "FINGERPRINTS line $line_no: the reserve usign key is also a working key: $fp" ;;
            esac
            usign_reserve=$fp
            ;;
        "apk-reserve "*)
            id=${fp_line#apk-reserve }
            check_value "apk-reserve key id" "$id" 32
            [ -z "$apk_reserve" ] ||
                die "FINGERPRINTS line $line_no: a second apk-reserve line: '$fp_line'"
            case " $apk_ids " in
                *" $id "*) die "FINGERPRINTS line $line_no: the reserve apk key is also a working key: $id" ;;
            esac
            apk_reserve=$id
            ;;
        *)
            die "FINGERPRINTS line $line_no: unrecognized line, must start with 'usign ', 'apk ', 'usign-reserve ' or 'apk-reserve ': '$fp_line'"
            ;;
    esac
done < "$KEYS_DIR/FINGERPRINTS"

[ "$usign_count" -ge 1 ] || die "$KEYS_DIR/FINGERPRINTS has no 'usign' line"
[ "$apk_count" -ge 1 ] || die "$KEYS_DIR/FINGERPRINTS has no 'apk' line"

# From here on a reserve key is one more key to ship, after the working ones of its kind.
usign_fps="$usign_fps $usign_reserve"
apk_ids="$apk_ids $apk_reserve"

# Every referenced key file must exist, be a plain regular file, and not be a symlink -- before
# anything is staged.
for fp in $usign_fps; do
    require_regular_file "$KEYS_DIR/$fp"
done
for id in $apk_ids; do
    require_regular_file "$KEYS_DIR/gl-open-repo-$id.pem"
done

require_regular_file "$SELF_DIR/control"
require_regular_file "$SELF_DIR/postinst"

tmp=$(mktemp -d)
# tmp_pkg is set once the final package's staging path (inside OUT, not $tmp) is known, and
# cleared again once it has been renamed into place -- see the final-package section below for
# why it must be staged inside OUT rather than here.
tmp_pkg=""
trap '[ -z "$tmp_pkg" ] || rm -f "$tmp_pkg"; rm -rf "$tmp"' EXIT INT TERM

# --- data.tar.gz: the keys plus the keep.d file listing every path this package ships, so a
# firmware upgrade's static-keep pass preserves them all.
data_root="$tmp/data"
mkdir -p "$data_root/etc/opkg/keys" "$data_root/etc/apk/keys" "$data_root/lib/upgrade/keep.d"

keepd="$data_root/lib/upgrade/keep.d/gl-open-repo-keyring"
: > "$keepd"
for fp in $usign_fps; do
    cp "$KEYS_DIR/$fp" "$data_root/etc/opkg/keys/$fp"
    chmod 0644 "$data_root/etc/opkg/keys/$fp"
    echo "/etc/opkg/keys/$fp" >> "$keepd"
done
for id in $apk_ids; do
    cp "$KEYS_DIR/gl-open-repo-$id.pem" "$data_root/etc/apk/keys/gl-open-repo-$id.pem"
    chmod 0644 "$data_root/etc/apk/keys/gl-open-repo-$id.pem"
    echo "/etc/apk/keys/gl-open-repo-$id.pem" >> "$keepd"
done
{
    echo "/etc/opkg/customfeeds.conf"
    echo "/etc/apk/repositories.d/customfeeds.list"
    echo "/lib/upgrade/keep.d/gl-open-repo-keyring"
} >> "$keepd"
chmod 0644 "$keepd"

# Every tar runs to a REGULAR FILE, never straight into a `| gzip` pipe. dash has no `pipefail`,
# so `tar ... | gzip -9n` masks a tar failure completely: with a tar that does not understand
# --sort=name, the pipeline printed nothing to say so, exited 0, and gzip happily compressed
# whatever partial (or empty) bytes tar had written before erroring out -- producing a small but
# well-formed, `cmp`-deterministic ipk that a CI determinism gate would wave through as fine.
# Writing to a file makes tar's own exit status visible to `set -e` directly, with nothing in
# between to swallow it. --format=gnu is pinned explicitly rather than left to the installed tar's
# own default, since that default is not guaranteed to be the same format across environments.
data_tar="$tmp/data.tar"
(cd "$data_root" && tar --format=gnu --sort=name --owner=0 --group=0 --numeric-owner \
    --mtime="@${SOURCE_DATE_EPOCH}" -cf "$data_tar" .)

# Installed-Size is the byte count of the UNCOMPRESSED data payload, taken directly from the tar
# file on disk, never the compressed data.tar.gz size.
installed_size=$(wc -c < "$data_tar" | tr -d ' \t')

data_tar_gz="$tmp/data.tar.gz"
gzip -9n -c "$data_tar" > "$data_tar_gz"

# --- control.tar.gz: the control file (Version/Installed-Size substituted) plus postinst.
control_root="$tmp/control"
mkdir -p "$control_root"
sed -e "s#@VERSION@#$VERSION#" -e "s#@INSTALLED_SIZE@#$installed_size#" \
    "$SELF_DIR/control" > "$control_root/control"
chmod 0644 "$control_root/control"
cp "$SELF_DIR/postinst" "$control_root/postinst"
chmod 0755 "$control_root/postinst"

control_tar="$tmp/control.tar"
(cd "$control_root" && tar --format=gnu --sort=name --owner=0 --group=0 --numeric-owner \
    --mtime="@${SOURCE_DATE_EPOCH}" -cf "$control_tar" .)
control_tar_gz="$tmp/control.tar.gz"
gzip -9n -c "$control_tar" > "$control_tar_gz"

# --- outer archive: ./debian-binary, ./data.tar.gz, ./control.tar.gz, in that order -- matches
# the member order real OpenWrt-built .ipk files use (data before control; verified against a
# released package), not the .deb convention (control before data).
outer_root="$tmp/outer"
mkdir -p "$outer_root"
printf '2.0\n' > "$outer_root/debian-binary"
cp "$data_tar_gz" "$outer_root/data.tar.gz"
cp "$control_tar_gz" "$outer_root/control.tar.gz"

outer_tar="$tmp/outer.tar"
(cd "$outer_root" && tar --format=gnu --sort=name --owner=0 --group=0 --numeric-owner \
    --mtime="@${SOURCE_DATE_EPOCH}" -cf "$outer_tar" ./debian-binary ./data.tar.gz ./control.tar.gz)

# The final ipk is staged with mktemp INSIDE OUT itself, then `mv`d (renamed) into its final name
# only after gzip has fully succeeded -- never gzip'd directly to the final path, and NOT staged
# under $tmp either. $tmp (from mktemp -d, under /tmp on this host) and OUT (typically a path
# inside the repo) are ordinarily on DIFFERENT filesystems -- confirmed directly: /tmp is tmpfs,
# the repo's filesystem is ext4 here -- and `mv` across filesystems is not a single rename syscall:
# coreutils implements it as copy-then-delete-source, which is not atomic and can itself leave a
# partial file at the destination if the copy is interrupted (confirmed directly with GNU mv 9.4:
# an interrupted cross-filesystem copy left a 51,200-byte partial file at the destination path,
# not the source's real size). Staging inside OUT from the start means the final rename is always
# on the SAME filesystem as its destination, where POSIX rename() is a single atomic operation.
# A failed gzip itself (disk full, killed mid-write) previously left a short, corrupt file sitting
# at the exact path a caller would look for a successful build's output; reproduced directly with
# a gzip that dies mid-write on this exact stage: the old direct-to-OUT pattern left an 8-byte
# corrupt ipk there, and the trap above removes this staging file too if anything below fails
# before the rename, so nothing -- not even a temp file -- is left behind in OUT either way.
mkdir -p "$OUT"
pkg_name="gl-open-repo-keyring_${VERSION}_all.ipk"
tmp_pkg=$(mktemp "$OUT/.gl-open-repo-keyring.XXXXXX")
# mktemp creates its file mode 0600 (deliberately, for a tool people use for sensitive data);
# `mv`/rename does not change mode bits, so without this the final ipk would silently carry 0600
# (owner-only) instead of a normal, world-readable 0644.
chmod 0644 "$tmp_pkg"
gzip -9n -c "$outer_tar" > "$tmp_pkg"

pkg="$OUT/$pkg_name"
mv "$tmp_pkg" "$pkg"
tmp_pkg=""

echo "$pkg"

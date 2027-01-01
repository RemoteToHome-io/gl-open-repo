#!/bin/sh
# For a plug-in's build machine, never for a router: collects the files a plug-in ships to offer
# "Add gl-open-repo".
#
#   sh fetch-keyring.sh [--from DIR] DEST
#
# Downloads the two keyring files that the KEYRING beside this script names, or takes them from DIR,
# checks each SHA-256, and creates DEST with them, KEYRING and gl-open-repo-setup.sh. DEST must not
# exist yet, or be an empty directory. It is filled in one step at the end, so a failure leaves no
# partial files in it.
set -u
LC_ALL=C
export LC_ALL
umask 022

FEED=https://gl-repo.remotetohome.io

die() { printf '%s\n' "fetch-keyring: $*" >&2; exit 1; }

usage() {
    printf '%s\n' "usage: sh fetch-keyring.sh [--from DIR] DEST" >&2
    exit 64
}

# --- KEYRING reader: the same text is in gl-open-repo-setup.sh and fetch-keyring.sh -------------
# good_name NAME SUFFIX: a plain file name of the keyring package, with no directory in it.
good_name() {
    case "$1" in *[!A-Za-z0-9._+~-]*) return 1 ;; esac
    case "$1" in gl-open-repo-keyring[_-]*"$2") return 0 ;; esac
    return 1
}

good_sha256() {
    case "$1" in *[!0-9a-f]*) return 1 ;; esac
    [ "${#1}" -eq 64 ]
}

# read_keyring FILE: set version, ipk_name, ipk_sum, apk_name and apk_sum. Fails unless FILE is
# exactly the three expected lines, each ending in a newline.
read_keyring() {
    [ -f "$1" ] && [ ! -L "$1" ] && [ -r "$1" ] || return 1
    extra=
    {
        IFS= read -r line1 && IFS= read -r line2 && IFS= read -r line3 || return 1
        if IFS= read -r extra || [ -n "$extra" ]; then return 1; fi
    } < "$1"
    case "$line1" in "version "*) version=${line1#version } ;; *) return 1 ;; esac
    case "$line2" in "ipk "*" "*) line2=${line2#ipk } ;; *) return 1 ;; esac
    case "$line3" in "apk "*" "*) line3=${line3#apk } ;; *) return 1 ;; esac
    case "$version" in [0-9]*) ;; *) return 1 ;; esac
    case "$version" in *[!0-9.-]*) return 1 ;; esac
    ipk_name=${line2%% *}; ipk_sum=${line2#* }
    apk_name=${line3%% *}; apk_sum=${line3#* }
    good_name "$ipk_name" .ipk && good_sha256 "$ipk_sum" &&
        good_name "$apk_name" .apk && good_sha256 "$apk_sum"
}

# has_sha256 FILE SUM: FILE is a regular file, not a link, with that checksum. Fails when
# sha256sum is missing too, because its output is then empty.
has_sha256() {
    [ -f "$1" ] && [ ! -L "$1" ] || return 1
    sum=$(sha256sum < "$1") || return 1
    [ "${sum%% *}" = "$2" ]
}
# --- end of the KEYRING reader ------------------------------------------------------------------

# download URL FILE
download() {
    if command -v curl >/dev/null 2>&1; then
        curl -fsS -o "$2" "$1"
    elif command -v wget >/dev/null 2>&1; then
        wget -q -O "$2" "$1"
    else
        die "neither curl nor wget was found"
    fi
}

# get NAME SUM FEED_DIRECTORY: put one checked keyring file into the stage directory.
get() {
    if [ -n "$from" ]; then
        cp "$from/$1" "$stage/$1" || die "could not copy $1 from $from"
    else
        download "$FEED/$3/$1" "$stage/$1" || die "could not download $FEED/$3/$1"
    fi
    has_sha256 "$stage/$1" "$2" || die "$1 does not have the SHA-256 in KEYRING"
}

from=
dest=
while [ $# -gt 0 ]; do
    case "$1" in
        --from)
            [ -n "${2-}" ] || usage
            from=$2
            shift ;;
        -*|'') usage ;;
        *)
            [ -z "$dest" ] || usage
            dest=$1 ;;
    esac
    shift
done
[ -n "$dest" ] || usage
while [ "$dest" != "${dest%/}" ]; do dest=${dest%/}; done
[ -n "$dest" ] || die "refusing to use / as DEST"
case "$from" in ''|/*) ;; *) from=./$from ;; esac

case "$0" in */*) here=${0%/*} ;; *) here=. ;; esac
read_keyring "$here/KEYRING" || die "$here/KEYRING is missing or malformed"

if [ -e "$dest" ] || [ -L "$dest" ]; then
    if [ ! -d "$dest" ] || [ -L "$dest" ] || [ -n "$(ls -A "$dest")" ]; then
        die "$dest exists and is not an empty directory"
    fi
fi

parent=$(dirname "$dest")
mkdir -p "$parent" || die "could not create $parent"
stage=$(mktemp -d "$dest.XXXXXX") || die "could not create a temporary directory beside $dest"
trap 'rm -rf "${stage:?}"' EXIT
trap 'exit 1' HUP INT TERM

get "$ipk_name" "$ipk_sum" opkg/all
get "$apk_name" "$apk_sum" apk/noarch
cp "$here/KEYRING" "$here/gl-open-repo-setup.sh" "$stage/" || die "could not copy the kit's files"
chmod 644 "$stage"/* || die "could not set the file modes"
chmod 755 "$stage" || die "could not set the directory mode"

if [ -d "$dest" ]; then rmdir "$dest" || die "could not replace $dest"; fi
mv "$stage" "$dest" || die "could not create $dest"
trap - EXIT
printf '%s\n' "fetch-keyring: $dest holds keyring $version" >&2

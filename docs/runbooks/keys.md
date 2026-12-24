# Signing Keys

This feed signs its package indexes so a router can tell a genuine update from a tampered one.
This document describes the two keys involved, where the public halves live, how to check one
against the published record, how a rotation works, and what a rotation does not protect against.

## 1. The Two Keys

There are two keys, because opkg and apk each verify an index with a different scheme:

- **usign key** — signs the opkg index (`Packages`). This is the key format `usign` uses, the
  same signing tool GL's own firmware ships and uses for its stock feeds.
- **apk key** — signs the apk index (`packages.adb`). This is a plain ECDSA key on the P-256
  curve, because that is what `apk`'s own tooling verifies with.

There is exactly one usign key at a time. There can be more than one apk key at a time: during a
rotation (section 5), both the outgoing and incoming apk keys are valid together.

Every public key file is named after its own identity, so the file's name and its contents can be
checked against each other:

- The usign public key file is named by its own fingerprint: 16 lowercase hex characters, as
  printed by `usign -F -p <file>`.
- Each apk public key file is named `gl-open-repo-<keyid>.pem`, where `<keyid>` is 32 lowercase
  hex characters: the first 16 bytes of a SHA-512 hash of the key's uncompressed P-256 point.

The current set of keys is also recorded in `keys/FINGERPRINTS`, one line per key: a line reading
`usign <fingerprint>` for the usign key, and one `apk <keyid>` line for each apk key currently
trusted.

## 2. Where the Public Keys Live

The public halves of every current key are published in two places that should always agree:

- this repository, under `keys/`;
- `https://gl-repo.remotetohome.io/keys/`, alongside `keys/FINGERPRINTS` at the same location.

A router gets its copy of these keys from the `gl-open-repo-keyring` package, which installs the
usign key to `/etc/opkg/keys/` and every current apk key to `/etc/apk/keys/`.

## 3. How Private Keys Are Handled

Both private keys are generated offline, on a machine that is not connected to a network at the
time. Afterward they are kept in the owner's encrypted KeePassXC database. They are exported only
for a signing run, into a private directory of the owner's account, and deleted when that run's step
ends. The database is replicated and backed up, so the loss of one machine does not lose the keys.
They never enter any repository or any CI system.

## 4. Checking a Key

Do not trust a key file's name by itself — a file can be renamed, or replaced, without its name
changing to match. Recompute the key's identity from its actual contents, and compare that to
`keys/FINGERPRINTS` (from this repository, or the same file fetched from
`https://gl-repo.remotetohome.io/keys/FINGERPRINTS`) rather than trusting the name alone.

**usign key.** Print its fingerprint:

```
usign -F -p /etc/opkg/keys/<name>
```

The result must equal the file's own name, and must match the `usign` line in `keys/FINGERPRINTS`:

```
(
list=keys/FINGERPRINTS
if ! current=$(cat "$list"); then
    echo "ERROR: reading $list failed; nothing was checked" >&2
    exit 2
fi
if ! printf '%s\n' "$current" | grep -q '^usign '; then
    echo "ERROR: $list has no usign line, so it is not a current list; nothing was checked" >&2
    exit 2
fi
rc=0
printf '%s\n' "$current" | grep -qxF "usign <fingerprint>" || rc=$?
case $rc in
    0) echo matches ;;
    1) echo "does not match" ;;
    *) echo "ERROR: grep exited $rc; nothing was checked" >&2
       exit 2 ;;
esac
)
```

**apk key.** Print its key id:

```
f=/etc/apk/keys/gl-open-repo-<keyid>.pem
der=$(mktemp)
if openssl ec -pubin -in "$f" -outform DER -out "$der" 2>/dev/null; then
    tail -c 65 "$der" | openssl dgst -sha512 -r | cut -c1-32
else
    echo "could not read an EC public key from $f" >&2
fi
rm -f "$der"
```

The result must equal the `<keyid>` in the file's own name, and must match an `apk` line in
`keys/FINGERPRINTS`:

```
(
list=keys/FINGERPRINTS
if ! current=$(cat "$list"); then
    echo "ERROR: reading $list failed; nothing was checked" >&2
    exit 2
fi
if ! printf '%s\n' "$current" | grep -q '^apk '; then
    echo "ERROR: $list has no apk line, so it is not a current list; nothing was checked" >&2
    exit 2
fi
rc=0
printf '%s\n' "$current" | grep -qxF "apk <keyid>" || rc=$?
case $rc in
    0) echo matches ;;
    1) echo "does not match" ;;
    *) echo "ERROR: grep exited $rc; nothing was checked" >&2
       exit 2 ;;
esac
)
```

Each of these two checks reads the list once, with a checked `cat`, and treats a `grep` exit status
other than 0 (match) and 1 (no match) as an error, as section 6's loop does: the parentheses run
the check in a subshell, so an `ERROR` line exits 2 and leaves your shell open. An `ERROR` line is
not "does not match"; it means nothing was checked.

## 5. Rotating a Key

A rotation replaces the apk key. It runs in five steps:

1. Generate a new apk key pair offline.
2. Publish a keyring release that carries **both** apk keys — the current one and the new one —
   each key file named by its own key id, and both listed as separate `apk` lines in
   `keys/FINGERPRINTS`.
3. Sign the apk index with both keys for an overlap period; the database holds both apk keys
   for it. Because the index carries both signatures, a router holding either key accepts it.
4. After the overlap period ends, publish a keyring release carrying only the new key, and sign
   the index with the new key alone. For that run, replace the apk keys in the database with
   the new key alone, removing the outgoing one (`pages-setup.md` section 6): the release refuses to
   sign unless the apk keys it holds are exactly the `apk` lines of `keys/FINGERPRINTS`.
5. Announce each of these steps publicly when it happens.

**Limits.** State these plainly rather than assume them away:

- A router that does not refresh its packages during the overlap period still holds only the old
  key. Once the index is signed with the new key alone (step 4), that router refuses every index
  published after that point, until its owner reinstalls the keyring on it by hand.
- If the **old** key is the one that was compromised, the new key and the new keyring reach a
  router only inside an index that is still signed by the old, compromised key — that is what the
  overlap period is for. Whoever holds the stolen key can use that same window to publish their
  own signed "keyring update." This procedure does not defend against that. The only mitigation is
  checking a key's fingerprint against a source outside this feed, and that check is not built.
- The usign key is not rotated by this procedure, and no procedure for rotating it is defined.
  Whether a router checks the opkg index signature depends on its firmware: opkg checks it only
  when `check_signature` is set in `/etc/opkg.conf`. This feed does not set it; the firmware does or
  does not. GL-MT3000 firmware 4.11.5 sets it and refuses this feed's index without the key, and
  the GL-MT3000 release images 4.11.0 to 4.11.4 set it too. Firmware 4.8.4 (GL-AXT1800) and 4.9.2
  (GL-MT3600BE) did not set it. So on firmware that checks, a router that lacks a new usign key
  would refuse the feed until its owner installs a keyring that carries it.

## 6. Retired Keys

A firmware upgrade that keeps settings preserves every key file the keyring has ever installed,
including one that a rotation (section 5) has since replaced. That file can keep sitting on a
router, still trusted, with nothing on the router itself flagging that it should go.

Check what is actually installed against the current key list:

```
ls /etc/apk/keys/
```

For each `gl-open-repo-<keyid>.pem` file, check whether its `<keyid>` still appears as an `apk`
line in the current `keys/FINGERPRINTS` (section 4 shows how to recompute the id from the file
itself, if you want to confirm the name matches its contents too). Anything installed that is no
longer listed is retired; remove it:

```
rm /etc/apk/keys/gl-open-repo-<keyid>.pem
```

To check every installed apk key against the current list at once, from the directory that holds
the current `keys/FINGERPRINTS`:

```
(
list=keys/FINGERPRINTS
if [ ! -f "$list" ] || [ ! -r "$list" ]; then
    echo "ERROR: cannot read $list; nothing was checked" >&2
    exit 2
fi
if ! current=$(cat "$list"); then
    echo "ERROR: reading $list failed; nothing was checked" >&2
    exit 2
fi
if ! printf '%s\n' "$current" | grep -q '^apk '; then
    echo "ERROR: $list has no apk line, so it is not a current list; nothing was checked" >&2
    exit 2
fi
for f in /etc/apk/keys/gl-open-repo-*.pem; do
    [ -e "$f" ] || continue
    id=$(basename "$f" .pem); id=${id#gl-open-repo-}
    rc=0
    printf '%s\n' "$current" | grep -qxF "apk $id" || rc=$?
    case $rc in
        0) echo "current : $f" ;;
        1) echo "RETIRED : $f (remove it)" ;;
        *) echo "ERROR: grep exited $rc; stopped at $f" >&2
           exit 2 ;;
    esac
done
)
```

The parentheses run it in a subshell, so an error stops the check, exits 2, and leaves your shell
open. The list is read once, by `cat`, whose exit status is checked, and each key is then matched
against that copy: BusyBox 1.36.1's `grep` on a desktop exited 1, the "no match" status, on a file
it could not read, so a `grep` run on the file itself could have reported a key as retired after a
read error. A current list always holds at least one `apk` line (section 1), so a list with none
is refused too. An `ERROR` line means nothing on that run can be trusted: remove nothing, not even
a key printed as `RETIRED` before the error. Otherwise, no output at all means either nothing is
installed under `/etc/apk/keys/`, or this firmware has no such directory (both are normal on
opkg-only firmware).

## 7. Known Limitations

These are known limitations, not promises to fix:

- **Removing the keyring package leaves its feed line in place.** There is no companion step that
  removes the feed line on uninstall. The key files are removed along with the package. On apk
  firmware the dangling feed line then fails as UNTRUSTED, and on opkg firmware that checks
  signatures (seen on GL-MT3000 4.11.5) the feed fails its signature check and lists no packages.
  Either way there is no valid key left to check the index against, until the keyring package is
  reinstalled from a downloaded file. Delete the source under **Manage Sources** as well if you
  mean to stop using the feed.
- **On apk firmware, a firmware upgrade with Keep Settings can drop the keyring's package
  registration.** On a GL-MT3000 with 4.11.2-op25 the keys and the feed line were kept, the feed
  still verified, and the router no longer listed the keyring as installed. Running
  `apk add gl-open-repo-keyring` registered it again.
- **A Keep Settings upgrade from opkg firmware to apk firmware (an op25 build) preserves the keys
  but not the apk feed line.** The keys survive the upgrade. The apk feed line does not, because
  on opkg firmware the keyring never wrote one: there was no apk package manager to write it for.
  After such an upgrade, add the apk source by hand, or reinstall the keyring package on the new
  firmware. This follows from how the keyring is built; it has not been tested on a router.
- **On opkg firmware that does not set `check_signature`, trust in the feed depends on the
  router's own download tool validating the feed's TLS certificate**, since opkg there checks no
  index signature (section 5 lists which firmware was seen to set it). Firmware that does set it
  checks `Packages.sig` against the keys in `/etc/opkg/keys/` on every refresh. `lab-tests.md`
  section 9 step 7 records how opkg fetches and whether that tool refuses a certificate issued for
  a different name (a name check, with a negative control); it does not test an untrusted or
  expired certificate chain.

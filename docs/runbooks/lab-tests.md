# On-Router Lab Test Runbook

This runbook is used to test the gl-open-repo feed, keyring package, and package signing on
real GL.iNet router hardware. All steps that write to a router require the owner's explicit
consent before proceeding.

## 1. Scope and Preconditions

This runbook covers two firmware legs:

**Sections 2–9: opkg firmware (GL 4.x)**
- A GL.iNet router running firmware 4.x or compatible (AXT1800, MT3000, MT5000, Brume 3,
  Beryl 7, Flint 2, Brume 2, others with opkg package manager)
- SSH access to the router as root
- Network connectivity from the router to `https://gl-repo.remotetohome.io` (ping, DNS,
  HTTPS port reachable)

**Section 10: apk firmware (op25)**
- A GL.iNet router running op25 (OpenWrt 25.12 base, apk package manager)
- Same SSH and network access as above
- **Status: untested — an op25 unit was not available during authoring**

For both legs, you will need:
- `wget` or `curl` on the router to download the keyring package
- Standard Unix tools: `grep`, `ls`, `cat`, `opkg` (opkg leg) or `apk` (apk leg)

**Known Phase 1 limitations.** These are expected outcomes, not failures, so record them as such
rather than treating them as a bug to chase:
- **Removing the keyring package leaves the feed line in place.** `postinst` only appends the feed
  line; there is no companion script that removes it on uninstall. After `opkg remove` or
  `apk del`, `customfeeds.conf` / `customfeeds.list` still names the feed. **On 25.12-based
  (apk) firmware specifically, the key file is removed along with the package, so the dangling
  feed line then fails as UNTRUSTED** on the next `apk update` -- there is no valid key left to
  verify it against, until the keyring package is reinstalled.
- **A 4.x-to-25.12 keep-settings upgrade preserves the keys but not the apk feed line.** The keys
  survive through `keep.d` (both the opkg key and every apk key listed in `FINGERPRINTS` at build
  time -- not only the opkg one). `postinst` runs once, at install time, on the firmware that was
  current then; a keep-settings upgrade to 25.12 never wrote the apk feed line in the first place
  (4.x has no apk to write it for) and does not re-run `postinst` against the new firmware's own
  package manager, so the apk half of the feed is absent on the new firmware until the keyring
  package is (re)installed there directly.

## 2. Install the Keyring from the CLI

This step installs the keyring package directly from the CLI and records whether it adds the
feed and places the key file.

**Read-only diagnostic, recommended on any 4.11 unit before installing:** GL 4.11's own
`plugins.so` contains a `mkdir -p /etc/apk/repositories.d` string and references apk paths even
though 4.11 uses opkg, not apk (the string's presence is what was checked; whether it actually
runs on this unit is what this diagnostic records). `postinst` detects the package manager by
binary, not by that directory, so record which binaries are actually present. `command -v` with
more than one name is not reliable here -- verified directly that both dash 0.5.12 and BusyBox
ash only ever look at the FIRST name given, even when it IS found, and silently ignore every
other operand (`command -v sh grep` prints only `sh`, never touching `grep` at all) -- so check
each exact path `postinst` itself checks, one at a time:
```
ls -d /etc/apk/repositories.d
for p in /bin/opkg /usr/bin/opkg /usr/bin/apk /bin/apk; do
    if [ -x "$p" ]; then echo "x $p"; else echo "- $p"; fi
done
```
On a 4.11 unit, exactly one of the two `opkg` paths should print `x`; both `apk` paths should
print `-`. The `etc/apk/repositories.d` directory itself may or may not exist -- no evidence
found (a targeted search of the firmware knowledge base and prior probe records turned up
nothing either way) confirms it does on 4.11 specifically, only that `plugins.so` contains the
string that would create it. If it exists with no apk binary present, that is consistent with
the string running at some point; if it does not exist, that is consistent with the string never
having run on this unit. Either way, `postinst` detects by binary, so it behaves identically
regardless of which outcome is recorded here. Record the actual output either way.

**Action:**
1. SSH into the router.
2. Download the keyring package:
   ```
   cd /tmp
   wget https://gl-repo.remotetohome.io/opkg/all/gl-open-repo-keyring_<version>_all.ipk
   ```
   Replace `<version>` with the actual version string of the keyring package (e.g.,
   `1.0.0`).
3. Check the downloaded file before installing it. Print its sha256 on the router:
   ```
   sha256sum ./gl-open-repo-keyring_<version>_all.ipk
   ```
   Compare it with the `ipk_sha256` the owner's release record holds for this keyring version, in the
   release's `feed-state.json`: a value that came from the release itself, not from the feed. **Stop
   on any mismatch, before installing.** Whether `sha256sum` exists on a given router is not tested;
   if it is missing, copy the file to the tester's own computer, hash it there, and record which
   machine was used.

4. Install it:
   ```
   opkg install ./gl-open-repo-keyring_<version>_all.ipk
   ```
5. Verify the feed line was added. Match the exact line, not just the source name: a plain
   `grep -c gl_open_repo` also counts a commented-out or otherwise-inactive line containing the
   same name, which would misreport as "present" even if the active line were missing.
   ```
   grep -cxF 'src/gz gl_open_repo https://gl-repo.remotetohome.io/opkg/all' /etc/opkg/customfeeds.conf
   ```
   This command should print exactly `1`. Record the count and the output line.

6. Verify the key file was placed:
   ```
   ls /etc/opkg/keys/
   ```
   Record the contents of the directory. One new file should be present, named by the usign key's
   own fingerprint (`keys.md` § 1).

7. Check that key against the published record, the same way `keys.md` § 4 does. Print its
   fingerprint, on the router if it has `usign`, otherwise on the tester's own computer from a copy
   of the file -- record which machine ran it:
   ```
   usign -F -p /etc/opkg/keys/<name>
   ```
   The printed fingerprint must equal the file's own name. Compare it against the `usign` line in
   this repository's `keys/FINGERPRINTS`, as shown on GitHub -- a copy that came neither from the
   feed nor from the package just installed:
   ```
   fp=<value printed above>
   grep -qxF "usign $fp" <local copy of this repository's keys/FINGERPRINTS> && echo "github: matches" || echo "github: does not match"
   ```
   Record the fingerprint and the verdict. **Stop here on any mismatch** -- this check is the only
   anchor a 4.x router's trust in the key has outside the feed itself.

**Confirms the step if:**
- the downloaded file's sha256 equals the release record's `ipk_sha256` for that version
- `grep -c` prints `1`
- `ls /etc/opkg/keys/` shows a file that was not present before
- the file's name, its `usign -F -p` fingerprint and the `usign` line of `keys/FINGERPRINTS` on
  GitHub are all the same value

## 3. Install a Second Time

This step runs the same install command again and records whether the feed and key remain in
place exactly once.

**Action:**
1. Re-run the install from Step 2:
   ```
   opkg install ./gl-open-repo-keyring_<version>_all.ipk
   ```
2. Verify the feed line count, matching the exact line as in Step 2:
   ```
   grep -cxF 'src/gz gl_open_repo https://gl-repo.remotetohome.io/opkg/all' /etc/opkg/customfeeds.conf
   ```
   Record the count.

3. Verify the key file is still present:
   ```
   ls /etc/opkg/keys/
   ```
   Record the directory listing.

**Confirms the step if:**
- `grep -c` still prints `1` (not `2`)
- `ls /etc/opkg/keys/` shows the same key file as before

## 4. Through the UI

This step installs a test package through GL's Plug-ins user interface to test whether the
feed is accessible from the UI.

**Precondition:** Deploy a fixture package to the feed (name and version TBD) before
starting this step. A fixture is a minimal, harmless package useful only for testing
(does nothing when installed).

**Action:**
1. Open the router's web UI (typically at http://192.168.8.1 or your configured LAN IP).
2. Navigate to **Applications → Plug-ins → Manage Sources**.
3. Verify the custom feed line appears in the list:
   - Feed name should be `gl_open_repo`
   - Feed URL should be `https://gl-repo.remotetohome.io/opkg/all` (no trailing slash --
     matches `postinst`'s own line exactly)
4. Click **Refresh** to update the package list from all feeds.
5. Navigate to **Applications → Plug-ins → Install**.
6. Search for and select the fixture package (name TBD).
7. Click **Install**.
8. Wait for the install to complete (the UI will show a progress indicator).
9. Verify the package is installed by running on the router:
   ```
   opkg list-installed | grep <fixture-package-name>
   ```
   Record the output line showing the fixture package name and version.

**Confirms the step if:**
- The UI shows the package in the available list
- The install completes without error
- `opkg list-installed` shows the fixture package

## 5. Update Path

This step publishes a higher version of the fixture package and tests whether the UI offers
an "Update" button.

**Precondition:** Update the fixture package version in the feed (exact steps TBD) and
republish.

**Action:**
1. Open the router's web UI.
2. Navigate to **Applications → Plug-ins → Manage Sources**.
3. Click **Refresh**.
4. Navigate to **Applications → Plug-ins → Manage Installed**.
5. Find the fixture package in the installed list.
6. Observe whether an **Update** button or indicator appears next to it.
7. Record what you see (e.g., "Update button present", "No update offered", "Update button
   showed after X seconds").

**Confirms the step if:**
- The UI displays an "Update" action (button, link, or icon) for the fixture package

## 6. Persistence

This step records whether the feed line and key file survive a firmware upgrade using
sysupgrade keep mode.

**Action:**
1. Before upgrading, check that sysupgrade will keep the files that only this package's keep.d
   file preserves. The feed file and the opkg key cannot show that: `/etc/opkg/customfeeds.conf`
   is an opkg conffile and `/etc/opkg/keys/` is listed in the firmware's own keep.d, so both
   appear in `sysupgrade -l` whether or not this package's keep.d works (checked on GL 4.6.11).
   The apk key and the keep.d file itself appear only because of it:
   ```
   sysupgrade -l | grep -E '^/etc/apk/keys/gl-open-repo-|^/lib/upgrade/keep\.d/gl-open-repo-keyring$'
   ```
   Record the output. Expect one `/etc/apk/keys/gl-open-repo-<keyid>.pem` line for each apk key
   the keyring installed, plus the `/lib/upgrade/keep.d/gl-open-repo-keyring` line.

2. Perform a keep-settings firmware upgrade to the next available firmware version, and record
   whether it went through the UI or the CLI:
   - Through the UI: **System → Upgrade**. If the upgrade page offers a **Keep Installed
     Packages** option, leave it OFF: keeping the installed-package list is what `-k` does
     (below). Some firmware has no separate option: GL 4.6.11's upgrade page requests it whenever
     settings are kept. On such firmware use the CLI instead, and record which options the page
     showed.
   - Or via CLI: `sysupgrade /path/to/firmware.bin`. Settings are kept by default; no flag is
     needed for that. `-k` does something unrelated (per GL's own `/sbin/sysupgrade`: it adds
     the current package list to the backup, at `/etc/backup/installed_packages.txt`) and using
     it here would write to the exact file Step 7 is separately investigating, muddying that
     result.
   - Follow the upgrade process and wait for the router to reboot.

3. After the upgrade completes and the router is online, SSH in and verify the exact active
   line is still present (not merely a commented-out remnant matching the source name):
   ```
   grep -xF 'src/gz gl_open_repo https://gl-repo.remotetohome.io/opkg/all' /etc/opkg/customfeeds.conf
   ```
   Record the line.

4. Verify the key file survived:
   ```
   ls /etc/opkg/keys/
   ```
   Record the directory listing.

5. Refresh the package list through the UI:
   - Navigate to **Applications → Plug-ins → Manage Sources**.
   - Click **Refresh**.
   - Wait for the refresh to complete.

6. Verify the fixture package is available by running:
   ```
   opkg list-installed | grep <fixture-package-name>
   ```
   Record whether the fixture is in the installed package list. The fixture should have been
   automatically reinstalled when the Plug-ins page refreshed after the upgrade.

**Confirms the step if:**
- Step 1's `sysupgrade -l` check lists the apk key file(s) and
  `/lib/upgrade/keep.d/gl-open-repo-keyring`
- You have recorded whether the upgrade went through the UI or the CLI
- After upgrade, the exact-line `grep -xF` from step 3 above shows the feed line (a plain
  `grep gl_open_repo` would also match a commented-out remnant and misreport survival)
- `ls /etc/opkg/keys/` shows the key file
- The UI Plug-ins Refresh completes without error
- `opkg list-installed` shows the fixture package (indicating it was automatically
  reinstalled)

## 7. `installed_packages.txt` Writer

This step records which installation method writes to `/etc/backup/installed_packages.txt`,
which GL replays when restoring from a backup or upgrading the firmware.

**Precondition:** Choose a test package distinct from the fixture package (to avoid
confusion with Step 4's fixture).

**Action:**
1. SSH into the router.
2. Record the current state of the installed packages file. `ls -l --full-time` gives the
   modification time to the second (plain `ls -l` stops at the minute, which can hide a rewrite):
   ```
   ls -l --full-time /etc/backup/installed_packages.txt
   cat /etc/backup/installed_packages.txt
   ```
   Note the timestamp and contents. If the file does not exist yet, `ls` says so; record that.

3. Perform a UI install of a distinct test package:
   - Navigate to **Applications → Plug-ins → Install**.
   - Select and install a package.
   - Wait for completion.

4. Check the file again:
   ```
   ls -l --full-time /etc/backup/installed_packages.txt
   cat /etc/backup/installed_packages.txt
   ```
   Record the timestamp and contents. Note whether the test package appears and whether
   the timestamp changed.

5. Perform a CLI install of a different test package:
   ```
   opkg install <another-test-package>
   ```

6. Check the file again:
   ```
   ls -l --full-time /etc/backup/installed_packages.txt
   cat /etc/backup/installed_packages.txt
   ```
   Record the timestamp and contents. Note whether the second test package appears.

7. Record which path (UI, CLI, both, or neither) wrote to the file.

**Confirms the step if:**
- You have recorded the state of `/etc/backup/installed_packages.txt` before and after
  UI and CLI installs, showing which path (if any) updates it

## 8. Last-Record Rendering

This step confirms whether the final record in the package index renders as a valid
package in the UI.

**Action:**
1. Open the router's UI and navigate to **Applications → Plug-ins → Install**.
2. Scroll to the end of the available packages list.
3. Observe the last package entry. Note its name, version, and description.
4. Record: does the last entry show a valid package name and metadata, or does it show a
   placeholder like "Package" (indicating a parsing error)?

5. If the last entry shows "Package" (a rendering failure), investigate by:
   - Retrieving the raw Packages file from the feed:
     ```
     wget https://gl-repo.remotetohome.io/opkg/all/Packages
     cat Packages | tail -50
     ```
   - Record the last ~50 lines of the file.
   - Note the final terminator (double newline, single newline, no newline, or other).

6. If the last entry rendered as "Package", test the fix by:
   - Republishing the index with a trailing blank line added (or removed, if a line was
     present).
   - Waiting for the repository to update (timing depends on the repository's publishing
     frequency).
   - Refreshing the package list on the router and navigating back to **Applications →
     Plug-ins → Install**.
   - Observing whether the last entry now renders with a valid package name and metadata.
   - Recording which terminator (added blank line, removed newline, or other) fixed the
     rendering.

**Confirms the step if:**
- You have recorded the final package entry in the UI, and whether it renders correctly

## 9. Signature Precondition (Read-Only, No Config Change)

This step reads GL's own package index signature to determine whether opkg on this firmware
enforces index signatures. The result of this step establishes the precondition for ever
setting `check_signature` to enable index verification; this runbook does NOT set
`check_signature` as part of this step. Do **not** enable signature checking during this
runbook. This is a read-only probe and does NOT change any configuration. Step 7 records, also
without changing any configuration, how opkg fetches and whether its download tool checks the NAME
on the feed's TLS certificate.

**Action:**
1. On the router, list the current package feeds. GL's stock feeds are not in `/etc/opkg.conf`
   (that file has no `src` lines at all) -- they are in `/etc/opkg/distfeeds.conf`, read by
   `plugins.so` alongside `customfeeds.conf`:
   ```
   grep '^src' /etc/opkg/distfeeds.conf
   ```
   Record the feeds and their URLs (e.g. a line naming `glinet_core` and a URL under
   `fw.gl-inet.com/...`).

2. Refresh the package lists (this downloads the indexes):
   ```
   opkg update
   ```

3. List the downloaded index files:
   ```
   ls /var/opkg-lists/
   ```
   Record the files present. One should correspond to a feed name from Step 1 (e.g. `glinet_core`).

4. Download GL's signature for that same index. Use the FEED URL RECORDED IN STEP 1 directly,
   with `/Packages.sig` appended -- not a guessed download-server path, which may not match the
   actual feed URL for this router model and firmware:
   ```
   wget <feed-url-from-step-1>/Packages.sig
   ```

5. Verify the signature the way opkg itself does when `check_signature` is set, with the
   firmware's own `opkg-key`:
   ```
   opkg-key verify Packages.sig /var/opkg-lists/<feed-name>; echo rc=$?
   ```
   Record the `rc=` value: `rc=0` means the signature is valid for that list under one of the
   keys in `/etc/opkg/keys/`, and any other value means it is not. `opkg-key` itself prints nothing
   for a valid or an invalid signature; only the exit status carries the result. Do not run
   `usign -V -m /var/opkg-lists/<feed-name>` directly: opkg stores a `src/gz` list exactly as
   downloaded, still gzip-compressed, while the signature covers the uncompressed index, so a
   direct `usign` check fails even for a correctly signed list. `opkg-key` decompresses the list
   before verifying it.

6. Report the result: does GL's own index signature validate with the shipped keys?

7. **TLS name check (no configuration change; untested -- no 4.x unit has run this step yet).** With
   `check_signature` unset, opkg on 4.x checks no index signature, so a router trusts this feed's
   index only as far as the tool opkg downloads it with checks the feed's HTTPS certificate
   (`keys.md` § 7). This step tests one part of that: whether the tool refuses a certificate issued
   for a different NAME than the one it asked for. It does not test an untrusted or expired
   certificate chain.

   a. Record how opkg itself fetches, without changing any configuration. First the files, by exact
      path, not with `command -v` (measured with BusyBox 1.36.1's `sh` on a desktop: `command -v
      wget` printed `wget`, not a path):
      ```
      for p in /usr/bin/wget /bin/wget /usr/bin/uclient-fetch /bin/uclient-fetch; do
          if [ -e "$p" ]; then echo "x $p -> $(readlink -f "$p")"; else echo "- $p"; fi
      done
      grep -n 'check_certificate\|check_signature' /etc/opkg.conf /etc/opkg/*.conf; echo rc=$?
      opkg --help 2>&1 | grep -i certificate
      ```
      Record the whole output. `rc=1` from the `grep` means no opkg configuration file on this unit
      names either option. Read from the files of an extracted GL-MT3600BE 4.9.0 image, not from a
      router: `/usr/bin/wget` there is a link to `/bin/uclient-fetch`, and the strings in its
      `/bin/opkg` include `wget`, `--no-check-certificate` and `no_check_certificate`, which suggests
      that opkg runs a program named `wget` and can be told to pass it `--no-check-certificate`
      [untested on a router; the argument list opkg builds was not read].

      Then see the call itself. This writes only under `/tmp` and changes no configuration: a
      `wget` placed first on `PATH` for this one command records its arguments and hands them to
      the real tool. Use the path that printed `x` for `/usr/bin/wget` (or `/bin/wget`) above:
      ```
      real=<path above that printed x for wget>
      mkdir -p /tmp/opkg-fetch-trace
      printf '#!/bin/sh\necho "$0 $*" >> /tmp/opkg-fetch-trace/calls\nexec %s "$@"\n' "$real" \
          > /tmp/opkg-fetch-trace/wget
      chmod 755 /tmp/opkg-fetch-trace/wget
      PATH=/tmp/opkg-fetch-trace:$PATH opkg update; echo rc=$?
      cat /tmp/opkg-fetch-trace/calls
      rm -r /tmp/opkg-fetch-trace
      ```
      Record the lines in `calls`: one per download, with the arguments opkg passed. If `calls` does
      not exist or is empty, opkg did not run `wget` through `PATH`; record that, and record that
      how opkg invokes its fetcher is still unknown on this unit. Whether opkg looks the program up
      through `PATH` at all is untested.

   b. Use `real` from step a for every fetch below. When the trace recorded calls, `real` is the
      program opkg's `wget` call reaches. If the trace recorded none, or step a found no `wget`, use
      `real` or the first path that printed `x`, and record that it may not be the tool opkg runs.
      As a control, fetch a file from the feed under its real name:
      ```
      w=$real
      "$w" -O /dev/null https://gl-repo.remotetohome.io/packages.json; echo rc=$?
      ```
      This must print `rc=0`. If it does not, stop and record the output: a tool that cannot validate
      any certificate (one with no CA certificates installed, for example) fails the next fetches as
      well, which would then prove nothing.

   c. Find an IPv4 address the feed's name resolves to. As the negative control, fetch the same file
      from that address with certificate checking switched off:
      ```
      nslookup gl-repo.remotetohome.io
      "$w" --no-check-certificate -O /dev/null https://<IPv4 address from nslookup>/packages.json; echo rc=$?
      ```
      This must give an HTTP response (an error status such as 404 counts). If it gives a TLS or
      connection error instead, the server at that address refuses a handshake that does not carry
      its name, with or without a check on the client's side, so the fetch in step d proves nothing:
      stop and record that. `--no-check-certificate` is in the help text of BusyBox 1.36.1's `wget`
      on a desktop and in the strings of `/bin/uclient-fetch` from the extracted GL-MT3600BE 4.9.0
      image [untested on a router].

   d. Fetch the same file from the same address with checking on, so that the name the tool asks
      for is not the name the certificate was issued for:
      ```
      "$w" -O /dev/null https://<IPv4 address from step c>/packages.json; echo rc=$?
      ```
      Classify this fetch by its output, not by `rc=` alone: a certificate or TLS error, or an HTTP
      response. Only after step c gave an HTTP response does a certificate error here mean that the
      tool checks the certificate's name; an HTTP response here means it completed the handshake
      without checking the name.

   Record every command above and its whole output.

**Confirms the step if:**
- You have recorded the `rc=` value from step 5, showing whether GL's signature validates
- Step 7 recorded how opkg fetches (the files, the configuration lines and help text, and the traced
  calls or their absence), the control fetch by name at `rc=0`, the negative control by address
  with `--no-check-certificate` giving an HTTP response, and the checked fetch by address with its
  output classified as a certificate error or an HTTP response

## 10. apk Leg (op25)

This step tests the feed on a router running op25 (apk package manager). This entire section is
marked **untested** because no op25 unit has been available. The apk leg installs key-first: the
key is fetched, checked against the published record, and placed before the source is ever added,
and the keyring package is only ever installed from the signed index afterward. Nothing in this
leg installs from a source this router does not already have a reason to trust.

**Precondition (untested):**
- A GL.iNet router running op25 (OpenWrt 25.12 base)
- SSH access
- `wget` or `curl` available
- Network access to `https://gl-repo.remotetohome.io`

**Action (untested):**

1. Read-only diagnostic. Check each exact path individually, never `command -v` with more than
   one name -- verified directly (Section 2) that both dash and BusyBox ash only ever look at the
   FIRST name given, even when it IS found:
   ```
   for p in /usr/bin/openssl /usr/bin/apk /bin/apk; do
       if [ -x "$p" ]; then echo "x $p"; else echo "- $p"; fi
   done
   apk --version
   ```
   Record the actual output; the router's apk-tools version is recorded, never assumed. Also
   record, read-only, whether this firmware ships a protected-paths configuration, before
   anything below writes to `/etc`:
   ```
   ls /etc/apk/protected_paths.d/
   for f in /etc/apk/protected_paths.d/*; do
       [ -f "$f" ] || continue
       echo "-- $f --"
       cat "$f"
   done
   ```
   Record the listing and the contents of every file found (or that none were found). The local
   measurement below covers both an empty and a populated protected-paths configuration; this step
   records which one this router actually has.

2. Fetch the current apk public key into `/tmp`:
   ```
   cd /tmp
   wget https://gl-repo.remotetohome.io/keys/gl-open-repo-<keyid>.pem
   ```
   Recompute its key id with the pipeline from `keys.md` § 4. Run it on the router if step 1 found
   `openssl` there; otherwise copy the file to the tester's own computer and run it there instead
   -- record which machine ran it:
   ```
   f=/tmp/gl-open-repo-<keyid>.pem
   der=$(mktemp)
   if openssl ec -pubin -in "$f" -outform DER -out "$der" 2>/dev/null; then
       tail -c 65 "$der" | openssl dgst -sha512 -r | cut -c1-32
   else
       echo "could not read an EC public key from $f" >&2
   fi
   rm -f "$der"
   ```
   Compare the printed id against the `apk` line in this repository's `keys/FINGERPRINTS`, as
   shown on GitHub, and separately against `https://gl-repo.remotetohome.io/keys/FINGERPRINTS`,
   the same way `keys.md` § 4 does:
   ```
   keyid=<value printed above>
   grep -qxF "apk $keyid" <local copy of this repository's keys/FINGERPRINTS> && echo "github: matches" || echo "github: does not match"
   wget -qO- https://gl-repo.remotetohome.io/keys/FINGERPRINTS | grep -qxF "apk $keyid" && echo "site: matches" || echo "site: does not match"
   ```
   Record both verdicts. **Stop here on any mismatch** -- do not continue to step 3.

3. Copy the checked key into place and record its checksum:
   ```
   cp /tmp/gl-open-repo-<keyid>.pem /etc/apk/keys/gl-open-repo-<keyid>.pem
   sha256sum /etc/apk/keys/gl-open-repo-<keyid>.pem
   ```
   Then, in the router's web UI, navigate to **Applications → Plug-ins → Manage Sources** and use
   **Add Custom Software Source** to add `https://gl-repo.remotetohome.io/apk/noarch/packages.adb`.
   Record the exact line it writes to `/etc/apk/repositories.d/customfeeds.list`.

4. Refresh the package list:
   ```
   apk update
   ```
   Record the output. Confirms the step if `apk` reports fetching and accepting an index from
   `gl-repo.remotetohome.io` with no error against that line specifically -- a signature or trust
   error naming this feed's index is a distinct, separately-recordable outcome from a plain
   network failure.

5. Install the keyring from the CLI, with no flag that weakens trust:
   ```
   apk add gl-open-repo-keyring; echo rc=$?
   ```
   Record the output and the `rc=` value. If it fails, install the same package from
   **Applications → Plug-ins → Install** instead, and record that outcome in its place.

   **Measured locally (apk-tools 3.0.8, scratch root, no router):** installing a package whose
   payload includes a file that already exists on disk, is unowned by any package, and comes from
   a repository whose index is genuinely signed and trusted: when the existing file is
   byte-identical to the package's own copy, `apk add` installs cleanly, takes ownership of the
   existing file, and its sha256 does not change. When the existing file's bytes differ from the
   package's copy, `apk add` still exits `0` and still reports the path as owned by the package,
   but it does **not** overwrite the existing bytes -- it writes the package's copy to a sibling
   `<path>.apk-new` file instead and leaves the original file exactly as it was. This held whether
   or not a protected-paths configuration listed `etc`; the local measurement found no case where
   that configuration changed the outcome. Because step 2 already checks the key against
   `keys/FINGERPRINTS` before it is ever copied into place, the key placed in step 3 should already
   match the keyring package's own copy, and this step should see only the clean, byte-identical
   case. If it does not, exit status and ownership alone will not show that -- see step 6.

6. Confirm:
   - Exactly one line containing `https://gl-repo.remotetohome.io/apk/noarch/packages.adb` appears
     in `/etc/apk/repositories.d/customfeeds.list` -- `postinst` treats the URL as already present
     if it appears anywhere in the file, so it must not duplicate the line the dialog wrote in
     step 3:
     ```
     grep -cF 'https://gl-repo.remotetohome.io/apk/noarch/packages.adb' /etc/apk/repositories.d/customfeeds.list
     ```
     Record the count; it should be `1`.
   - The key file's sha256 is unchanged from what step 3 recorded:
     ```
     sha256sum /etc/apk/keys/gl-open-repo-<keyid>.pem
     ```
   - The key file is owned by the keyring package (the command below was checked locally against
     apk-tools 3.0.8 before being written down here):
     ```
     apk info --who-owns /etc/apk/keys/gl-open-repo-<keyid>.pem
     ```
   - Also check for a stray `.apk-new` file next to the key. Its presence, even alongside an
     unchanged sha256 and a clean owner-query answer, means the on-disk key and the package's own
     copy disagreed at install time (see the callout in step 5):
     ```
     ls /etc/apk/keys/gl-open-repo-<keyid>.pem.apk-new
     ```

7. Install a test package from the feed (coordinate with the opkg leg for a shared fixture
   or use a test package built for op25):
   ```
   apk add <test-package>
   ```
   Record the output and verify the package is listed:
   ```
   apk info | grep <test-package>
   ```

**Confirms the step if (untested):**
- step 1 recorded which of the two binaries and the apk version are present, and whether a
  protected-paths configuration exists
- step 2's recomputed key id matched the `apk` line in both copies of `keys/FINGERPRINTS`, with no
  mismatch
- step 3 recorded the key file's sha256 and the exact source line added to `customfeeds.list`
- step 4's `apk update` fetched and accepted this feed's index with no signature or trust error
- step 5's `apk add gl-open-repo-keyring` printed `rc=0`, or, where it failed, the Plug-ins page
  install completed without an error, with the failed `apk add` output recorded too
- step 6's four checks all passed: exactly one feed line, an unchanged key sha256, the key owned
  by the keyring package, and no stray `.apk-new` file next to the key
- step 7's `apk info` shows the installed test package

## 11. Results Table

Record the results of all tests in the table below. Add one row per test per router
combination (model, firmware version, date). For each step, record: step number, router
model, firmware version, test date, result (pass/fail/blocked), and evidence (the
relevant command output line).

| Step | Model | Firmware | Date | Result | Evidence |
|------|-------|----------|------|--------|----------|
| 2 | | | | | |
| 3 | | | | | |
| 4 | | | | | |
| 5 | | | | | |
| 6 | | | | | |
| 7 | | | | | |
| 8 | | | | | |
| 9 | | | | | |
| 10 | | | | | |

**How to record results:**
- **Step:** The step number (2–10; Step 1 has no test)
- **Model:** Router model (e.g., "AXT1800", "MT3000", "MT5000")
- **Firmware:** Firmware version string (e.g., "4.8.4", "4.11.0-beta1", "op25")
- **Date:** Date the test was run (YYYY-MM-DD)
- **Result:** "Pass" if the step's confirmation criteria were met, "Fail" if not, "Blocked"
  if the step could not run
- **Evidence:** The exact command output that confirms the result (one key line; abbreviate
  long output)


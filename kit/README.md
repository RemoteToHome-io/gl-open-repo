# Setup kit for plug-in authors

This kit lets a plug-in for GL.iNet routers offer its user a button such as "Add gl-open-repo". The
plug-in carries the feed's keyring package inside its own package and installs it from there when the
router's owner asks. The router does not download the keyring for this.

Installing the keyring puts the feed's public keys on the router and adds the feed's address to its
package sources. What that means for the owner is described under
[What you are trusting](../README.md#what-you-are-trusting).

## Files

| File | Where it runs | What it is |
| --- | --- | --- |
| `KEYRING` | | The keyring release this kit is for: its version, and the name and SHA-256 of its two files |
| `gl-open-repo-setup.sh` | On the router | Reports whether the keyring is installed, and installs it |
| `fetch-keyring.sh` | On your build machine | Collects the files your plug-in ships |
| `tests/test-setup.sh` | On a development machine | Offline tests of both scripts |

## In your plug-in's build

Copy this directory into your project, and run from your build:

```
sh kit/fetch-keyring.sh DEST
```

It downloads the two keyring files from the feed with `curl`, or with `wget` if there is no `curl`, and
checks each against `KEYRING`. `DEST` then holds exactly what your plug-in ships:

```
KEYRING
gl-open-repo-keyring_1.1.0_all.ipk
gl-open-repo-keyring-1.1.0.apk
gl-open-repo-setup.sh
```

`DEST` must not exist yet, or must be empty. If anything fails, the exit code is not 0 and `DEST` holds
no partial files. To build offline, keep the two keyring files in a directory and name it:

```
sh kit/fetch-keyring.sh --from DIR DEST
```

Ship the four files together in one directory of your package, unchanged. Ship both keyring files even
if your plug-in supports only one package manager today.

## On the router

```
sh /path/to/gl-open-repo-setup.sh status
sh /path/to/gl-open-repo-setup.sh add
```

Both take the directory with the keyring files as an optional second argument. The default is the
directory the script is in. `add` must run as root.

**Call `add` only from an explicit action by the router's owner**, such as a click on a button that says
what it does. Never call it from your plug-in's own install script. It adds a package source to someone's
router, and that is their choice.

Standard output carries one status word, or nothing. Messages for a person, and the package manager's
own output, go to standard error.

| Command | Status word | Exit code | Meaning |
| --- | --- | --- | --- |
| `status` | `present` | 0 | The keyring is installed |
| `status` | `absent` | 0 | The keyring is not installed |
| `add` | `present` | 0 | The keyring was already installed. Nothing was changed |
| `add` | `added` | 0 | The keyring is installed and the feed's package list is available |
| `add` | `added-not-refreshed` | 5 | The keyring is installed, but the feed's package list could not be read. Refresh the package lists again later |
| both | none | 2 | Neither `opkg` nor `apk` was found, or the one found is not in `PATH` |
| `add` | none | 3 | `KEYRING` or the keyring file is missing, malformed or has the wrong checksum. Nothing was installed |
| `add` | none | 4 | The package manager could not install the keyring |
| any | none | 64 | Wrong usage. Nothing was done |
| `add` | none | 77 | Not root. Nothing was done |

`present` says that the keyring is installed, not that the feed works. After exit code 5, running `add`
again answers `present` and does not refresh anything. Refresh with `opkg update` or `apk update`.

`added` can rest on a package list the router had read earlier, if today's refresh could not download
a new one. This case has not been tested on a router.

`add` refreshes every package source on the router, so it can take a while: 28 seconds on `opkg` and 8
seconds on `apk` in the two runs recorded below. Do not run it in a call that is cut off after a few
seconds.

Do not set the environment variable `GL_OPEN_REPO_ROOT`. It is for the tests.

## What the router script never does

- It does not download a file itself. The package manager's own refresh and keyring upgrade use the
  network.
- It does not write or remove a key file, and it does not edit the package manager's settings, source
  lists or `/etc/apk/world` itself. The keyring package and the package manager do that.
- It does not remove a package.
- It does not replace a keyring that is already installed with the one you carry.
- It does not use a force option. `--allow-untrusted` is used for one command only: the first install of
  the keyring file on an `apk` router, which has no key for it yet, after its checksum was compared.
- It does not execute any file in the directory it is given. It installs the one keyring file whose
  checksum it compared, and the package manager then runs that package's own install script, as for
  any package.

## Newer kits

This kit carries keyring 1.1.0, the first that also installs the feed's reserve keys (see
[reserve keys and recovery](../docs/runbooks/keys.md#8-reserve-keys-and-recovery)). If your plug-in ships an
older kit, take this one for your next release. When a newer kit is published, take that one. On a
router where the feed already works, `add` also asks the package manager for a newer keyring right
after it installs the one you carry.

## Tested on a router

Two runs so far, both on a GL-MT3000, on 2027-01-01, with the script from this kit and keyring 1.0.2,
started by hand over SSH as root:

- firmware 4.11.5, which uses `opkg` and checks the signatures of package lists;
- firmware 4.11.2-op25, which uses `apk` (apk-tools 3.0.5).

| What was run | On `opkg` | On `apk` |
| --- | --- | --- |
| `status` before anything was installed | `absent`, exit code 0 | `absent`, exit code 0 |
| `add` with the router online | `added`, exit code 0, after 28 seconds. The feed's source line and key were installed, and the refresh reported that the feed's signature check passed | `added`, exit code 0, after 8 seconds. The feed's source line and key were installed, and the keyring was then registered by name, not by the file |
| `add` a second time | `present`, exit code 0. Nothing was changed | `present`, exit code 0. Nothing was changed |
| `status` afterwards | `present`, exit code 0 | `present`, exit code 0 |
| `add` from the start again, with the feed's address unreachable from the router | `added-not-refreshed`, exit code 5. The keyring was installed and the feed's list was not read | `added-not-refreshed`, exit code 5. The keyring was installed, registered by name, and the feed's index was not read |
| `add` again while it was still unreachable | `present`, exit code 0. No refresh was attempted | `present`, exit code 0. No refresh was attempted |

Things seen in the same runs that the script relies on:

- `opkg`: with the feed's key taken away, `opkg update` reported a failed signature check for the feed
  and removed the feed's list, although a good list had been read before. Its own exit code was still 0.
- `opkg`: `opkg upgrade gl-open-repo-keyring` with nothing newer returned 0.
- `apk`: `apk list --installed gl-open-repo-keyring` printed nothing before the install and one line
  after it.
- `apk`: the feed's address appeared in the output of `apk policy gl-open-repo-keyring` after a good
  refresh. It did not appear with the feed's key taken away, although the index read earlier was still
  cached, nor with the feed unreachable and no cached index. `apk update` returned 1 in both of those
  cases.
- `apk`: `apk add gl-open-repo-keyring` with the feed's index unreadable returned 0 and changed nothing
  but the keyring's own line in `/etc/apk/world`.
- `apk`: `apk upgrade gl-open-repo-keyring` with nothing newer returned 0 and changed nothing.

`fetch-keyring.sh` was run on one development machine against the feed, once with `curl` and once with
only `wget` available. Both gave the two files with the checksums in `KEYRING`.

### Started by a plug-in

FYGC Helper 1.2.1 was the first version of FYGC Helper published on this feed with the setup kit
(keyring 1.1.0). These results are from the FYGC Helper project's own tests on a GL-MT3000 on
2027-01-02 (UTC); this project has not rerun them. In both, the kit was started from the plug-in's
panel, after the owner confirmed.

| Starting state | What the plug-in reported | Afterwards |
| --- | --- | --- |
| Firmware 4.11.2-op25 (`apk`), no feed and no keyring | "Repository added" | Keyring 1.1.0 registered, its four key files matching the published ones. A plug-in was then installed by name from the feed |
| Firmware 4.11.5 (`opkg`), reached by a Keep Settings upgrade from the state above: the feed's keys and `apk` source were still there, `opkg` had no source for the feed and no keyring registered | "Repository added" | Keyring 1.1.0 registered and one `opkg` source for the feed. The feed's index signature was verified, and a plug-in was then installed by name from the feed |

## Not yet tested

- **Other routers and firmware.** Only the two builds above, on one model. That includes `opkg`
  firmware that does not check the signatures of package lists.
- **The script started by other plug-ins.** One plug-in on one router model has done it (see "Started
  by a plug-in" above). Another plug-in's service may run with a different user and `PATH`.
- **Exit codes 3 and 4 on a router.** They are tested with stand-ins for the package managers only.
- **`added` resting on an earlier list.** Whether a package manager keeps an earlier list when a later
  download fails was not tested.
- **After a firmware upgrade with Keep Settings that keeps the package manager.** On the `apk` build
  above, such an upgrade has been seen to keep the feed's keys and source while the router no longer
  listed the keyring as installed. `add` has not been run in that state. After an upgrade from `apk`
  firmware to `opkg` firmware it has, once, from a plug-in (see "Started by a plug-in" above).

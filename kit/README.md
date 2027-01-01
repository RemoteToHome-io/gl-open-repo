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
gl-open-repo-keyring_1.0.2_all.ipk
gl-open-repo-keyring-1.0.2.apk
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
| both | none | 2 | Neither `opkg` nor `apk` was found |
| `add` | none | 3 | `KEYRING` or the keyring file is missing, malformed or has the wrong checksum. Nothing was installed |
| `add` | none | 4 | The package manager could not install the keyring |
| any | none | 64 | Wrong usage. Nothing was done |
| `add` | none | 77 | Not root. Nothing was done |

`present` says that the keyring is installed, not that the feed works. After exit code 5, running `add`
again answers `present` and does not refresh anything. Refresh with `opkg update` or `apk update`.

`added` can rest on a package list the router had read earlier, if today's refresh failed.

`add` refreshes every package source on the router, so it can take a while. Do not run it in a call that
is cut off after a few seconds.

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
- It does not run anything from the directory it is given.

## Newer kits

A keyring that also carries reserve keys does not exist yet. When a newer kit is published, take it for
your next release. On a router where the feed already works, `add` also asks the package manager for a
newer keyring right after it installs the one you carry.

## Not yet tested on a router

The scripts are tested with stand-ins for `opkg` and `apk`. The two first-install commands have worked on
test routers when typed by hand. The script itself has not run on a router. These points are assumptions
until it has:

- what `opkg update` and `apk update` return when this feed, or another source, cannot be read. The
  script does not rely on it;
- how to tell that this feed's list was read. On `opkg` the script looks for a list file that is not
  empty, named after the feed's source entry, in the `lists_dir` of `/etc/opkg.conf`. On `apk` it looks for
  the feed's address in the output of `apk policy gl-open-repo-keyring`;
- that `opkg` leaves no such file when it rejects the feed's signature;
- what `opkg upgrade gl-open-repo-keyring` and `apk upgrade gl-open-repo-keyring` return when there is
  nothing newer. A failure there is reported and does not change the result;
- that `apk add gl-open-repo-keyring` is harmless when the feed's list could not be read;
- that the package manager can be started from the service behind your plug-in's button.

The download in `fetch-keyring.sh` is tested with a stand-in for `curl`. Its `wget` path is not tested.

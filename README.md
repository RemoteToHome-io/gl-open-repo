<h1 align="center">gl-open-repo: Signed Community Package Repository for GL.iNet Routers</h1>

<p align="center"><strong>Open-source community plug-ins for GL.iNet routers. Set it up once, then install and update them by name.</strong></p>

<p align="center">
  <a href="https://gl-repo.remotetohome.io/#setup"><img src="docs/images/badge-setup.svg" alt="Website: setup guide"></a>
  <a href="#what-is-in-the-feed"><img src="docs/images/badge-packages.svg" alt="Packages: IPK and APK"></a>
  <a href="LICENSE"><img src="docs/images/badge-license.svg" alt="License: GPL-3.0-or-later"></a>
</p>

gl-open-repo is a free, independent package repository (a "feed") run by
[RemoteToHome Consulting](https://remotetohome.io/). It adds selected community software beside
GL.iNet's own sources. It does not replace those sources, and it does not replace your firmware.

It is for GL.iNet router owners who want to install community plug-ins by name, with fewer manual
downloads and one place to get several of them. You choose what to install.

After a one-time setup, you can install and update packages from the command line with `opkg` or
`apk`. Support in the GL.iNet Admin Panel (**Applications → Plug-ins**) depends on the firmware.
Check [what has been tested](#tested-routers-and-firmware) before you rely on it.

This is not an official GL.iNet project. It is not affiliated with or endorsed by GL.iNet.

## Set it up

Follow the **[setup guide on the website](https://gl-repo.remotetohome.io/#setup)**. It has the
current install steps, file names and SHA-256 checksums. They change with releases, so they are not
copied here.

Setup is over SSH as root: you download the keyring package, check its checksum and install it.
That path was tested on the GL-MT3000 with firmware 4.11.5 (`opkg`) and 4.11.2-op25 (`apk`). The
keyring adds the feed and its public signing keys to your router.

## What is in the feed

Read from the live indexes on 2027-01-02. All packages are architecture-independent (`all` /
`noarch`), so one feed serves every model. That does not mean every package has been tested on every
model.

### Plug-ins

| Package | Version | What it does | Links |
| --- | --- | --- | --- |
| `gl-fygc-helper` | 1.2.1-1 (apk: 1.2.1-r1) | FYGC Helper: persistently remove or restore GoodCloud components on the router. Adds controls to the GL Admin Panel. | [Website](https://remotetohome.io/tools/fygc/), [source and docs](https://github.com/RemoteToHome-io/gl-fygc-helper), [issues](https://github.com/RemoteToHome-io/gl-fygc-helper/issues). GPL-3.0-or-later. |

Before you install FYGC Helper:

- Installing it leaves GoodCloud installed until you choose **Remove GoodCloud**.
- If you delete FYGC while GoodCloud is removed, GoodCloud stays removed on the firmware you have
  now, but nothing keeps it removed any more: a firmware upgrade or reinstall can bring it back,
  even with Keep Settings. Restore GoodCloud first if you want it back now. See
  [Deleting FYGC Helper](https://github.com/RemoteToHome-io/gl-fygc-helper#deleting-fygc-helper) and
  [After installation](https://github.com/RemoteToHome-io/gl-fygc-helper#after-installation).
- FYGC also has its own built-in updater. The feed and that updater install the same files. They
  differ in how FYGC's offline recovery files are refreshed; see
  [Updating FYGC](https://github.com/RemoteToHome-io/gl-fygc-helper#updating-fygc).
- From version 1.0.8, installing or upgrading FYGC may make one background download attempt to GitHub
  for its recovery files, in every update mode, Manual included. That attempt shows GitHub and its
  download providers the installed version and the router's public IP address, which may be your WAN
  address even when a VPN is active.
- **Updating from 1.0.x to 1.1.0: read this first.** From 1.1.0, **Restore GoodCloud** puts back the
  cloud software with your current firmware's default settings and remote access off. It no longer
  restores your previous cloud settings. If you need those, restore GoodCloud with the version you
  have now, before you update. After the update, FYGC discards its saved copies of older settings
  when it reapplies removal or restores GoodCloud, which can happen on the first reboot after updating,
  even if GoodCloud is already removed. Finish an interrupted removal or restore first, with the
  version that started it. Restore GoodCloud before you downgrade FYGC. See the
  [1.1.0 release notes](https://github.com/RemoteToHome-io/gl-fygc-helper/releases/tag/v1.1.0) and
  [its README](https://github.com/RemoteToHome-io/gl-fygc-helper#update-fygc-before-upgrading-your-firmware).
- Read FYGC's own [README](https://github.com/RemoteToHome-io/gl-fygc-helper#readme) before you
  install it.

### Setup infrastructure

| Package | Version | What it does |
| --- | --- | --- |
| `gl-open-repo-keyring` | 1.1.0 | Installs the feed's public signing keys and its entry in the router's software sources. It is not a plug-in. Its source is in this repository. |

### Planned

- **[gl-tailscale-fix](https://github.com/RemoteToHome-io/gl-tailscale-fix)** will be added soon:
  Tailscale enhancements for GL.iNet routers. It is not in the feed yet.
- Other packages are to be decided.

## Feed or single package file?

You do not need this feed to install a plug-in that is in it. You can download the package file
from the plug-in's own release page and install it in LuCI or over SSH. The feed does not change the
plug-in: its `ipk` is the author's own release file, and its `apk` is made from that file with the
same contents. What the feed changes is how you get a plug-in, how it is checked and how you keep it
up to date.

| | Single package file | From the feed |
|---|---|---|
| **Getting it** | Find the release page, choose the `ipk` or `apk`, upload it in LuCI or copy it to the router | Install by name with `opkg` or `apk` |
| **Checking it** | Compare the checksum by hand, every time | Check one file by hand, the keyring, at setup. Each release is then pinned to its author's file by SHA-256 before the index is signed; where the author signs releases, that signature is checked too |
| **Hearing about updates** | Revisit each project, or rely on the plug-in's own updater if it has one | One refresh shows the newest version of every plug-in in the feed |
| **Updating** | Download and install the new file, per plug-in | Update by name, the same way for every plug-in |
| **In the browser** | Upload the file in LuCI | On the `opkg` routers tested, feed plug-ins install from Applications → Plug-ins in the GL.iNet Admin Panel. Setup still needs SSH |
| **Older versions** | Depends on the project | Never replaced; older files stay downloadable |

The feed has costs too: one more party to trust (see [What you are trusting](#what-you-are-trusting)),
a one-time setup over SSH, and a short wait for new versions, because each release is signed by hand.

## Tested routers and firmware

Tested on builds from the GL.iNet 4.5, 4.8, 4.9 and 4.11 firmware series. The exact routers, versions and
what was seen on each are in the test record below.

Each row is one set of observations on the firmware named. Do not read a row as covering other
models or versions. "This project" means gl-open-repo's own tests. "FYGC Helper tests" means the
FYGC Helper project's own tests, which this project has not rerun.

<details>
<summary><strong>Show the test record</strong></summary>

| Router and firmware | Package manager | Observed from the command line | Observed in the GL Admin Panel | Observed by | Date |
| --- | --- | --- | --- | --- | --- |
| GL-MT3000, 4.11.5 | `opkg`, checks index signatures | Keyring installed from the downloaded file. Feed refresh passes the signature check. Feed rejected (lists nothing) when the key is absent. Keyring upgraded by name with `opkg upgrade`. FYGC reinstalled by name from the feed. | Nothing recorded in this test. | This project | 2026-12-21 to 12-23 |
| GL-MT3000, 4.11.5 | `opkg` | `opkg upgrade` from the feed. Also seen in the same tests: FYGC self-update between feed upgrades; FYGC's Notify mode and GoodCloud removal preserved across upgrades. | Installed a feed package and upgraded it to a newer version. | FYGC Helper tests, on a private test feed built with the same tools | 2026-12-23 |
| GL-MT3600BE, 4.9.2 | `opkg`, does not check index signatures | Nothing recorded in this test. | Source added (**Manage Sources → Add Custom Software Source**), **Refresh**, keyring installed from the Plug-ins page with no key present beforehand. | This project | 2026-12-22 |
| GL-MT3000, 4.11.5 (release 2, build 1228) | `opkg` | Nothing recorded in this test. | **Install** of FYGC from this feed, then **Uninstall** with "Remove dependencies" off. Uninstall removed FYGC and nothing else. The feed's source and public key were added by hand, without the keyring package. | FYGC Helper tests | 2026-12-24 |
| GL-MT3600BE, 4.9.2 (release 1, build 1049) | `opkg` | Nothing recorded in this test. | With the feed and keyring 1.0.2 already set up: **Install** of FYGC from this feed, then **Uninstall** with "Remove dependencies" off. Uninstall removed FYGC and nothing else. | FYGC Helper tests | 2026-12-24 |
| GL-AXT1800, 4.8.6 beta1 (build 976) | `opkg` | Nothing recorded in this test. | **Uninstall** of FYGC with "Remove dependencies" off, then **Install** from this feed. The feed's source and public key were added by hand, without the keyring package. GoodCloud had already been removed on this router and stayed removed. | FYGC Helper tests | 2026-12-24 |
| GL-MT3000, 4.5.16 (release 3) | `opkg` | Nothing recorded in this test. | **Install** of FYGC 1.0.3-1 from this feed, **Uninstall** with "Remove dependencies" off, then **Install** again. All three reported success, and the package list after Uninstall matched the stock one. The feed's source and public key were added by hand, without the keyring package. | FYGC Helper tests | 2026-12-24 |
| GL-MT3000, 4.11.5 | `opkg` | First install of FYGC 1.1.0-1 by name from this feed, over SSH. Before it, FYGC's package, files and cache were absent from the router, and its record of an earlier GoodCloud removal was kept. The install succeeded and GoodCloud stayed removed. FYGC's recovery files arrived 11 seconds after the install returned, in Manual update mode, with no manual refresh. | Nothing recorded in this test. | FYGC Helper tests | 2027-01-02 (UTC) |
| GL-MT3000, 4.11.2-op25 | `apk` (apk-tools 3.0.5) | Keyring file refused without `--allow-untrusted`, installs with it. `apk update` accepts the signed index and rejects it when the feed's key is removed. `apk add gl-fygc-helper` by name installs without `--allow-untrusted`. | Nothing recorded in this test. | This project | 2026-12-23 |
| GL-MT3000, 4.11.2-op25 | `apk` | A package installed from a file is pinned to that file in apk's world list. `apk upgrade <name>` then reports OK without upgrading. `apk add <name>` clears the pin without replacing the package. `apk add -u <name>` upgraded a pinned package. After a Keep Settings reinstall the keyring's package record was gone while keys and the source line survived; `apk add gl-open-repo-keyring` restored it with no leftover files. An older feed version did not downgrade. | Nothing recorded in this test. | FYGC Helper tests | 2026-12-23 |
| GL-MT3000, 4.11.2-op25 | `apk` | Nothing recorded in this test. | **Update** for a feed package reported "Installation succeeded" and left the old version installed. From reading the firmware's Plug-ins handler, not from a run: it runs only `apk add --force-overwrite '<name>'`, which does not upgrade an installed package. | FYGC Helper tests | 2026-12-23 |
| GL-MT3000, 4.11.2-op25 | `apk` (apk-tools 3.0.5) | The feed's signed index and the feed's FYGC 1.1.0 package were verified, then FYGC 1.1.0-r1 was installed by name from this feed, over SSH, with the feed's source and key set up for the test only. FYGC's recovery files arrived by themselves in Manual update mode and matched FYGC's release files. `apk del` then returned the installed packages and the world list to what they were before. | Nothing recorded in this test. | FYGC Helper tests | 2027-01-02 (UTC) |
| GL-MT3000, 4.11.2-op25 upgraded to 4.11.5 with Keep Settings | `apk` before, `opkg` after | An FYGC project migration result, not a feed test: FYGC 1.1.0-r1 had been installed from FYGC's own signed GitHub `apk` file, with GoodCloud removed. After the firmware upgrade FYGC registered itself with `opkg` as 1.1.0-1 within 166 seconds of uptime, GoodCloud was still removed and the Dynamic DNS settings matched their backup. Not tested in this run: a package installed from this feed, the feed's source entry, the keyring. | Nothing recorded in this test. | FYGC Helper tests | 2027-01-02 (UTC) |
| GL-MT3000, 4.11.5 downgraded to 4.11.2-op25 with Keep Settings | `opkg` before, `apk` after | An FYGC project migration result, not a feed test: the return leg of the row above, a forced firmware downgrade with Keep Settings turned back on in the Admin Panel first. After it FYGC 1.1.0 registered itself with `apk`, GoodCloud was still removed and the Dynamic DNS settings matched those from before the downgrade. This confirms FYGC's recovery on this router only; it does not show that a forced firmware downgrade is safe for other settings, services or router models. Not tested in this run: a package installed from this feed, the feed's source entry, the keyring. | Nothing recorded in this test. | FYGC Helper tests | 2027-01-02 (UTC) |
| GL-MT3600BE, 4.9.2 | `opkg`, does not check index signatures | Read after the update: keyring 1.1.0 installed, the two reserve key files present beside the working ones with the published checksums, and a feed refresh succeeded. | **Update** of the keyring from 1.0.2 to 1.1.0 on the Plug-ins page reported "Installation succeeded", and the row then showed 1.1.0. | This project | 2027-01-02 (UTC) |
| GL-MT3000, 4.11.5 | `opkg`, checks index signatures | Keyring 1.0.2 installed from the downloaded file, then `opkg upgrade gl-open-repo-keyring` to 1.1.0 from this feed. The two reserve key files were installed beside the working ones with the published checksums. The feed refresh passed the signature check before and after the upgrade. | Nothing recorded in this test. | This project | 2027-01-02 (UTC) |
| GL-MT3000, 4.11.2-op25 | `apk` (apk-tools 3.0.5) | FYGC 1.2.1-r1 was then removed alone and installed by name from this feed with `apk update && apk add gl-fygc-helper`, over SSH. Its recovery files arrived by themselves in Manual update mode, and GoodCloud stayed removed. | FYGC Helper 1.2.1, installed from its own signed GitHub file on a router with no feed and no keyring: **Community plug-ins → Add repository → Confirm addition** in FYGC's panel reported "Repository added". Keyring 1.1.0 was registered and its four key files matched the published ones. This is FYGC's panel, not the GL Plug-ins page. | FYGC Helper tests | 2027-01-02 (UTC) |
| GL-MT3000, 4.11.2-op25 upgraded to 4.11.5 with Keep Settings | `apk` before, `opkg` after | A migration, not a clean firmware install, starting from the row above. After the upgrade the feed's four key files and its `apk` source line were still there, and `opkg` had no source for the feed and no keyring registered: the feed did not migrate by itself. After **Add repository** (next column) the downloaded index's signature was verified, and FYGC was removed alone and installed by name with `opkg update && opkg install gl-fygc-helper`, which gave 1.2.1-1 from this feed. | **Add repository → Confirm addition** in FYGC 1.2.1's panel reported "Repository added", with the keys already on the router. Keyring 1.1.0 was registered and one `opkg` source for the feed was created. | FYGC Helper tests | 2027-01-02 (UTC) |

Two more observations from the FYGC Helper tests on the GL-MT3000 with 4.11.2-op25: **Install** from the
Admin Panel, by name from this feed, worked (2026-12-23); and `apk upgrade gl-fygc-helper` over SSH
upgraded FYGC from this feed to its next release (2026-12-24).

**Uninstall** from the Admin Panel on the GL-MT3000 with 4.11.2-op25 (FYGC Helper tests, 2026-12-24):
with "Remove dependencies" off it removed FYGC and nothing else, and ran the package's removal script.
The page listed FYGC under Installed only while the feed's source was present.

The four `opkg` runs of 2026-12-24 did not test **Update** from the Admin Panel. Setting up the feed
from the Admin Panel with the keyring package has not been tested on firmware that checks index
signatures.

</details>

### Updating packages

Refreshing the package list is not the same as upgrading a package.

| Task | `opkg` | `apk` (op25) |
| --- | --- | --- |
| Refresh the package list | `opkg update` | `apk update` |
| Install a package | `opkg install gl-fygc-helper` | `apk add gl-fygc-helper` |
| Update a package | `opkg upgrade gl-fygc-helper` | `apk add gl-fygc-helper`, then `apk upgrade gl-fygc-helper` |
| Remove a plug-in | `opkg remove gl-fygc-helper` | `apk del gl-fygc-helper` |

The commands use `gl-fygc-helper` as the example. Put the name of your package in its place.

On `apk`, run `apk add gl-fygc-helper` first and then `apk upgrade gl-fygc-helper`. The first
command changes nothing unless the package was last installed from a file; then it clears the tie to
that file, which otherwise makes `apk upgrade` report OK without updating.
`apk add -u gl-fygc-helper` also updates a package, but in a local test with apk-tools 3.0.8 it
updated the package's dependencies as well, so it is not the general advice here.

On the op25 build tested, the Admin Panel's Update button did not update. Use the command line, then
check the installed version.

Update feed packages by name. Do not run a blanket upgrade of everything on the router. GL.iNet's
[Plug-ins guide](https://docs.gl-inet.com/router/en/4/interface_guide/plugins/) says not to update
the plug-ins pre-installed by its firmware.

## How it works

1. Each plug-in's `ipk` is its author's own release file, pinned by SHA-256 when it is added.
   Plug-ins are not rebuilt from source. The keyring package is built from the
   [`keyring/`](keyring/) folder of this repository.
2. For `apk`, the feed's tooling derives the package from that `ipk`, with the same contents.
3. The maintainer signs each release by hand. There is a signed index for each package manager:
   `Packages.sig` for `opkg` (usign, Ed25519) and `packages.adb` for `apk` (ECDSA P-256).
4. GitHub Pages serves the files at <https://gl-repo.remotetohome.io/>.
5. The `gl-open-repo-keyring` package puts the public keys and the source entry on your router.

Before each publish, the previously published files are re-verified against the last recorded
release. After each publish, every served file is fetched back and compared with what was signed.
A published version is never replaced. The indexes list the newest version of each package, and
older files stay downloadable.

## What you are trusting

**Installing a package gives its install scripts root on your router.** Choose packages with that in
mind.

- **Signature checks depend on your firmware.** The `apk` build tested (GL-MT3000, 4.11.2-op25)
  checks the index signature on every refresh. `opkg` checks it only when `option check_signature`
  is set in `/etc/opkg.conf`. It is set in the GL-MT3000 release images 4.11.0 to 4.11.5 and the
  GL-MT6000 images 4.11.3 to 4.11.5. It was not set on GL-MT3600BE 4.9.0 and 4.9.2, GL-MT6000 4.9.0,
  GL-AXT1800 4.8.4 and 4.6.11. Where it is not checked, only the HTTPS connection to the feed host
  protects the index in transit.
- **`apk` files carry no signature of their own.** The signed index vouches for them.
- **Signing keys are not kept on GitHub or in CI.** The maintainer signs each release by hand.
- **Reserve keys.** From version 1.1.0 the keyring also installs one reserve key for `opkg` and one
  for `apk`. Your router trusts them, and no ordinary release is signed with them. Their private
  halves are kept apart from the working keys. If the working keys are ever lost or stolen, one
  release switches the feed to the reserve keys and ships a keyring without the lost ones. See
  [reserve keys and recovery](docs/runbooks/keys.md#8-reserve-keys-and-recovery).
- **The website is not signed.** It is generated at release time and checked before publication, but
  a checksum shown on a page cannot by itself prove the page is genuine. Compare the keys with
  [`keys/FINGERPRINTS`](keys/FINGERPRINTS) in this repository.
- **Hosting.** GitHub sees your router's requests because GitHub Pages serves the feed.
  RemoteToHome gets no logs of them. The landing page counts visits with a single image; packages
  and indexes are not counted.

RemoteToHome handles distribution, integrity, signing, selection and faults in the repository
itself. A package's function, bugs, support and feature requests belong to that package's
maintainers.

There is no warranty, no guarantee of safety, no claim of a complete independent audit and no claim
of universal compatibility.

## Verifying the keys

The public keys and their fingerprints are in [`keys/`](keys/) and
[`keys/FINGERPRINTS`](keys/FINGERPRINTS). The keyring installs the same keys on your router. The
lines that start with `usign-reserve` and `apk-reserve` are the reserve keys.

The [keys runbook](docs/runbooks/keys.md) explains how to:

- [check a key](docs/runbooks/keys.md#4-checking-a-key) against the published fingerprints;
- understand [a key rotation](docs/runbooks/keys.md#5-rotating-a-key);
- find and remove [retired keys](docs/runbooks/keys.md#6-retired-keys);
- check the [reserve keys' proof files](docs/runbooks/keys.md#8-reserve-keys-and-recovery) in
  [`reserve-proof/`](reserve-proof/), and read what happens after a key loss.

## Which packages are accepted

- The RemoteToHome maintainer selects what goes in.
- Only open-source packages, each with its source publicly accessible.
- There are no published acceptance criteria yet.
- There is no open submission process yet.

Each package stays its maintainers' own project. The feed distributes their release file as
described in [How it works](#how-it-works).

## Support

| Problem with | Where to go |
| --- | --- |
| The feed: setup steps, signature or checksum failures, a package missing or not installing from the feed, the website | [gl-open-repo issues](https://github.com/RemoteToHome-io/gl-open-repo/issues) |
| What a plug-in does: bugs, features, questions | That plug-in's own project. For FYGC Helper: [its issues](https://github.com/RemoteToHome-io/gl-fygc-helper/issues) |
| Your router's firmware or GL.iNet's own plug-ins | GL.iNet |
| A security problem in the feed | See [Reporting a security problem](#reporting-a-security-problem) |

## Reporting a security problem

Please report it privately, not in a public issue. Use **Report a vulnerability** on the repository's
[Security tab](https://github.com/RemoteToHome-io/gl-open-repo/security), or the
[contact page](https://remotetohome.io/contact/) if you have no GitHub account. The
[security policy](SECURITY.md) says what is in scope and what helps.

## Contributing

Contributions of packages are not open yet. If something in the feed itself is broken or unclear,
[open an issue](https://github.com/RemoteToHome-io/gl-open-repo/issues).

## Scope

gl-open-repo is a way to get selected community software onto your router. It is not:

- a firmware fork, or a substitute for GL.iNet's firmware upgrades;
- responsible for GL.iNet's security fixes;
- comprehensive security maintenance of third-party packages.

For GL.iNet firmware files and their checksums, see the separate firmware mirror at
<https://gl-fw.remotetohome.io/>.

## Licence

[GPL-3.0-or-later](LICENSE). Each package in the feed has its own licence; follow its source link.

## Independence

gl-open-repo is run by [RemoteToHome Consulting](https://remotetohome.io/). It is independent and
is not affiliated with or endorsed by GL.iNet.

# Security policy

gl-open-repo distributes software that routers install with administrative access. If you find a
security problem in the feed, please report it privately so it can be fixed before it is public.

## What to report here

Problems in the feed itself:

- the signing of the package lists, or a way to make a router accept a list or package that this
  project did not publish;
- the feed's keys, or the keyring package that installs them;
- the release process, as far as it can be seen from this repository;
- the website at <https://gl-repo.remotetohome.io/>, including its setup instructions and the
  checksums it shows.

## What belongs somewhere else

- **A problem in what a plug-in does** goes to that plug-in's own project. For FYGC Helper, see
  <https://github.com/RemoteToHome-io/gl-fygc-helper>. If you are unsure whether the fault is in the
  plug-in or in the feed, report it here and say so.
- **A problem in the router's firmware or in GL.iNet's own software** goes to GL.iNet.

## How to report

1. **Preferred:** use **Report a vulnerability** on this repository's
   [Security tab](https://github.com/RemoteToHome-io/gl-open-repo/security). It opens a private
   report that only the maintainers can read. You need a GitHub account.
2. **Without a GitHub account:** use the contact page at <https://remotetohome.io/contact/>. Say
   only that you have a security report for gl-open-repo and how to reach you. Do not put the
   details in the form; we will arrange a private channel.

Please do not open a public issue for a security problem.

## What helps

- What you found, and where: the file, URL, package or command involved.
- How to reproduce it, and on which router model, firmware version and package manager (`opkg` or
  `apk`) if a router is involved.
- What an attacker could do with it.

## Scope

This policy covers the current feed and website. There is no bug bounty.

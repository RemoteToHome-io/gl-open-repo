# Pages and Repository Setup

This document sets up where the feed is served from, and who is allowed to change what in this
repository. Follow it in order: the rulesets in section 4 refer to the GitHub App created in
section 5, so create the App first if you are doing this from scratch. Run the first publish only
once section 7's HTTPS check passes.

## 1. Create the Feed Branch

The published feed lives on an orphan branch named `feed`, with no shared history with `main`:

```
git switch --orphan feed
git commit --allow-empty -m "feed: empty branch"
```

`git switch --orphan` starts the new branch with no history and nothing staged, and takes the
files `main` tracks out of the working tree, so the commit is genuinely empty. Untracked and ignored
files, such as a `keys/` directory not yet committed, stay where they are and are not committed; do
not stage anything on `feed`. Switch back to `main` afterward (`git switch main`) — the steps above
never modify `main` itself.

Push `feed` once, from the owner, to give it a remote to attach Pages to. Create the ruleset of
section 4.3 only after this first push: once it exists, the owner's login can no longer create the
branch. After this initial push, that ruleset stops anyone but the App from changing, deleting or
re-creating `feed`.

## 2. Turn on Pages

In the repository: **Settings → Pages**. Under "Build and deployment", set **Source** to
**Deploy from a branch**. In the branch dropdown, choose **feed**; in the folder dropdown,
choose **/(root)**. Click **Save**.

## 3. Custom Domain and HTTPS

Still on the **Settings → Pages** page: under "Custom domain", enter `gl-repo.remotetohome.io` and
click **Save**. This writes a `CNAME` file into the `feed` branch.

At the DNS provider for the zone (Cloudflare, for this domain): create a **CNAME** record for
`gl-repo` pointing at `remotetohome-io.github.io` — the organization's default Pages domain, not
a per-repository address. Leave the record **DNS only** (not proxied) unless proxying this feed
through the DNS provider is a deliberate choice made separately.

Once the DNS record resolves, go back to **Settings → Pages** and check **Enforce HTTPS**. This
option can take up to 24 hours to become available after you set the domain.

### 3.1 Verify the domain

Verify `remotetohome.io` for the organization, to avoid domain takeover. GitHub's documentation says
that once an organization verifies a custom domain, only repositories owned by that organization may
publish a Pages site to the verified domain or its immediate subdomains. Verifying `remotetohome.io`
therefore covers `gl-repo.remotetohome.io`. Do this before the first publish.

This is done at the organization level, not in this repository's settings. As an organization owner:

1. Open the organization's **Settings**, then, in the sidebar under "Code, planning, and automation",
   **Pages**.
2. On the right, click **Add a domain**, enter `remotetohome.io` and select **Add domain**.
3. Follow the instructions under "Add a DNS TXT record" to create the TXT record at the DNS provider.
4. Wait for the DNS change (GitHub's documentation says this may be immediate or take up to 24
   hours). To check the record, run the `dig ... TXT` command shown on that page.
5. Click **Verify**.

Then:

- **Keep the TXT record** in the zone. GitHub's documentation says to keep it so that the domain
  remains verified.
- **Create no wildcard DNS record** (such as `*.remotetohome.io`) in the zone. GitHub's documentation
  warns that wildcard records put a domain at immediate risk of takeover even when it is verified.
  Check that the live zone has none.

## 4. Rulesets

Create three rulesets now (4.1, 4.3 and 4.4) and a fourth later (4.2): **Settings**, then **Rulesets**
in the left sidebar under "Code, planning, and automation", then **New ruleset**. Choose **New branch
ruleset** for 4.1, 4.2 and 4.3, and **New tag ruleset** for 4.4. Rulesets that target the same branch
combine: if two rulesets set the same rule differently, the most restrictive of the two applies. Set
each ruleset's enforcement status to **Active**.

### 4.1 `main`

Target branch: `main`.

- Enable **Require a pull request before merging**, with:
  - Required approvals: **2**.
  - **Dismiss stale pull request approvals when new commits are pushed**: on.
  - **Require approval of the most recent reviewable push**: on.
- Bypass list: add the owner. Next to the owner's entry, change the mode from the default
  **Always allow** to **For pull requests only** — the owner still opens a pull request and merges
  it, rather than pushing straight to `main`, but is not one of the two required approvers.

### 4.2 `checks` (not to be created yet)

Do not create this ruleset yet. The three checks below arrive with the submission review tooling, and
nothing in this repository reports them today. A ruleset that requires a check nothing reports would,
as a reason to wait and not a tested result, stop every merge to `main`. Create it when that tooling
exists.

Target branch: `main` (this is a second ruleset on the same branch as 4.1, not a replacement
for it).

- Enable **Require status checks to pass before merging**. Add three required checks by name:
  `schema`, `bundle`, `policy`.
- Bypass list: leave empty. Nobody, including the owner, merges past a failed check.

### 4.3 `feed`

Target branch: `feed`.

- Enable **Restrict creations**, **Restrict updates** and **Restrict deletions**, so that only actors
  on the bypass list can create, push to or delete `feed`. Restricting deletions matters: without it,
  a login that cannot update `feed` could delete the branch and create it again with other content.
- Leave **Block force pushes** on. GitHub's documentation says this rule and the deletion rule are
  selected by default; check that both are still selected rather than assuming it.
- Bypass list: add the GitHub App created in section 5, `gl-open-repo-publisher`, and nothing else.
  Leave its mode at the default **Always allow** — its pushes do not go through a pull request,
  since it is pushing a generated tree, not proposing a change for review. The owner's everyday
  login is deliberately not on this list: that login is the one a tool running on the owner's
  machine can use, so it must not be able to push `feed`. The owner can still edit this ruleset
  as an administrator, so the owner's account remains the root of trust; the ruleset does not
  change that.

### 4.4 Tags

Created with **New tag ruleset**. The feed's keyring is built from a tag of this repository, so
whoever can create or move a tag chooses what the next publish signs.

- Under **Target tags**, click **Add a target**, and target every tag this project will use. A
  target is a pattern in which `*` matches any string of characters but does not match `/`: `*`
  alone covers only tag names that hold no `/`, so add a pattern for each tag form with a `/` in it,
  or keep `/` out of tag names.
- Under **Tag protections**, enable **Restrict creations**, **Restrict updates** and **Restrict
  deletions**, so that only actors on the bypass list can create, update or delete a matching tag.
- Bypass list: add the owner. Do **not** add the GitHub App from section 5: it can write to this
  repository's contents, and it must not be able to create or move a tag. Section 7 checks that it
  cannot.

## 5. The GitHub App

Create a GitHub App named `gl-open-repo-publisher`, owned by the organization, and install it on
this public repository only. Give it one repository permission, **Contents**, set to **Read and
write**. Grant nothing beyond this: it exists to push the signed tree to `feed` when the owner runs
a release, and it is the only identity on the `feed` ruleset's bypass list (section 4.3). Check the
App's settings page and its installation page in the GitHub UI for where each of these is set.

The App's private key is kept in the owner's KeePassXC database (section 6). It is never stored in
any repository or any CI secret. On firmware that checks no index signature, whoever holds this key
can change what those routers install, so if it may have been exposed, generate a new one in the
App's settings and delete the old one.

## 6. Where the Keys Live

No deployment environment and no repository secret takes part in signing or publishing. Neither this
repository nor its private companion repository holds a signing key or the App's private key, and
CI never signs.

The usign private key, the apk private key (and, during an apk key rotation's overlap, the incoming
one) and the App's private key live together in the owner's encrypted KeePassXC database. There is
no separate account for releases: the owner runs a release as himself, from his own machine. A
release exports the keys into a private directory of the owner's account, uses each one for its own
step, and deletes it when that step ends (see `keys.md` section 3). The release procedure,
including the one-time setup of the database, is in the README of the private companion repository;
it is not repeated here.

At a rotation's last step, replace the apk keys in the database as `keys.md` section 5
describes: the release refuses to sign unless the apk keys it holds are exactly the `apk` lines of
`keys/FINGERPRINTS`.

## 7. Verify

- Before the first publish (a release run with its first-publish option), check that the custom
  domain from section 3 answers over HTTPS with a certificate `curl` accepts:

  ```
  curl -sS -o /dev/null -w '%{http_code}\n' https://gl-repo.remotetohome.io/
  ```

  It must print an HTTP status code, not a certificate or connection error. Any status code passes
  here: nothing is published yet. Run the first publish only after this passes, because a publish
  ends by fetching every file it published back from that domain over HTTPS.

- After a publish, fetch the feed's state file and check the status line, not just that the
  request succeeded — a redirect also exits successfully but is not what you want here:

  ```
  curl -sI https://gl-repo.remotetohome.io/packages.json
  ```

  The first line must read `200`, over HTTPS.

- From any account or token other than the App created in section 5, try pushing directly to
  `feed`. It must be rejected, citing the ruleset from section 4.3. Include a push with the owner's
  own login: it must be rejected too, because that login is not on the bypass list.

- With the owner's own login, try to delete `feed`:

  ```
  git push origin --delete feed
  ```

  It must be rejected, citing the ruleset from section 4.3.

- Read the rules in force on `feed` back from GitHub, with the owner's `gh` login, and keep the
  output. **Not yet run against this repository: its rulesets do not exist yet.**

  ```
  gh api repos/RemoteToHome-io/gl-open-repo/rules/branches/feed
  ```

  This is `GET /repos/{owner}/{repo}/rules/branches/{branch}`, which GitHub documents as returning all
  active rules that apply to the branch. Rules in rulesets whose enforcement status is "evaluate" or
  "disabled" are not returned, so a ruleset left at Disabled shows nothing here, which is itself a
  finding. The answer must hold a creation rule, an update rule, a deletion rule and a
  non-fast-forward rule (the force-push block). If any of the four is missing, section 4.3 is not in
  force as written.

- The creation restriction cannot be tested by a push while the branch exists. The read-back above is
  the evidence for it.

- In the organization's **Settings → Pages**, `remotetohome.io` shows as verified (section 3.1).

- From anything but the owner, a token of the App from section 5 included, try pushing a new tag,
  and try pushing an existing tag moved to another commit. Both must be rejected.

- After a publish, the process that signed the release fetches every file it just published back
  over HTTPS and compares each one, byte for byte, against what it signed. A redirect on any of
  those fetches counts as a failure there too, not a pass — so every source line, and every fetch
  this process makes, names the custom domain from section 3 only. Nothing in this feed is ever
  read from the repository's default `github.io` address.

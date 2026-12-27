# Buddy bug reports — where they go

When someone clicks **Report a bug** in Buddy, the app sends a screenshot + a bit
of diagnostic info to a tiny web function, which files it as a **GitHub issue in a
private repo** you own. You (and Claude, via `gh`) read those each session. No more
email-to-yourself.

**Why private:** a screenshot shows your task text, and the Buddy code repo is
public — so reports go to a separate **private** repo instead.

**Not switched on yet.** Until it is, Buddy opens a mail draft instead, so nothing is lost.

---

## What it still needs

The chat that works on Buddy does this, when Whale asks for it. Never hand Whale these as steps to click through.

1. A private repository, `whale/buddy-bugs`.
2. A way for the function to write there and nowhere else: only `buddy-bugs`, only issues and files. Look first for
   one that needs no new key. If there is none, ask Whale for that one key, once, with every step from the start.
   It is never pasted into a chat.
3. `api/bug-report.js` online, with `GITHUB_TOKEN` (that key) and `BUG_REPO` (`whale/buddy-bugs`).
4. Its address in `BUG_ENDPOINT` in `dist/index.html`, keeping `/api/bug-report` at the end. Then a new version, per
   `RELEASE-UPDATER.md`.

Test: **Report a bug** in Buddy makes an issue in `buddy-bugs`.

---

## How it works (for later)

- `api/bug-report.js` — the serverless function. Receives `{version, platform, logs,
  screenshot}`, commits the PNG into the private repo under `shots/`, and opens an
  issue labelled `bug-report` linking it.
- `dist/index.html` `reportBug()` — POSTs to `BUG_ENDPOINT`; on any failure (offline
  or not-yet-configured) it falls back to the native mail draft.
- The token never ships inside the app — it lives only in Vercel's env vars.

## Reading reports each session
```
gh issue list --repo whale/buddy-bugs --label bug-report
gh issue view <n> --repo whale/buddy-bugs
```

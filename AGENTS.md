# Agent instructions

For AI coding agents (Claude Code, Codex, Antigravity and others, including through T3 Code). People start with [README.md](README.md) and [CONTRIBUTING.md](CONTRIBUTING.md); everything there applies to agents too.

## Read first
1. `STATUS.md` and `HANDOFF.md` if they exist in your checkout (the maintainer keeps them locally).
2. [CONTRIBUTING.md](CONTRIBUTING.md) for setup, checks and conventions.

## Rules
- Work on a branch. Never push to `main` and never force-push. Merges, releases, tags and notarised builds need the maintainer's explicit yes.
- No AI attribution: no `Co-Authored-By`, `Claude-Session` or "Generated with" lines in commits, pull requests or comments.
- Label claims verified, assumed or not run. A green `swift test` alone does not prove the app works: name the check you ran.
- Privacy: no network calls, analytics or telemetry. No real personal data, secrets or real screenshots in tests, fixtures or pull requests.
- Text in the app is UK English, short and plain.
- If you add a test file, add it to the Xcode test target too, or declare the difference in `Tests/target-parity.json`.

## Checks
Run all three before calling work done (the **Check (before a PR)** action in `t3.json` runs them in order):

```bash
swift test
xcodebuild test -project DocShot.xcodeproj -scheme DocShot -destination 'platform=macOS'
./Scripts/audit-test-parity.sh
```

## T3 Code
This repo runs as a T3 Code project on the maintainer's Mac. The rules above apply unchanged.
- Threads start in their own git worktree and run **Setup** (`swift package resolve`) when it is created. Builds, tests and code changes are fine in a worktree.
- **One GUI lane.** Launching DocShot, granting Screen Recording or Accessibility, driving the real mouse or keyboard, and installing to /Applications happen one at a time, from the main checkout only, and only after taking the maintainer's GUI lane lock. Quit any installed DocShot first: both copies listen for the same shortcut.
- Mac only: signing, notarisation and DMG packaging (`Scripts/package-*.sh`). Never run them from a worktree or another machine without the maintainer's yes.
- Briefs and reports go in files (`docs/briefs/`, kept local), not only in a T3 chat. A tap in T3 on the phone approves only what the thread asked, never a merge or release.
- Windows (Tauri) work lives on `windows/*` branches and follows `docs/WINDOWS_TAURI_PLAN.md` once merged.

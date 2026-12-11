# Contributing to DocShot

Thanks for helping. DocShot is a small project with one maintainer, so this guide keeps the flow
simple.

## How to contribute

1. **Open an issue first** for anything larger than a small fix, so we can agree on the approach
   before you spend time on it. Work for the next release is already under way in the editor,
   capture and clipboard code, and an issue avoids two people building the same thing.
2. **Fork** the repository and create a branch from `main` in your fork
   (for example `fix/thumbnail-copy` or `feat/ruler-units`).
3. Make **one change per pull request**, with tests where the change is testable.
4. Open a **pull request** against `main`. The maintainer reviews and merges it.

## Set up

Follow [Run locally](README.md#run-locally) in the README: macOS 14 or later, Xcode 16 or later,
Swift 6. Open `DocShot.xcodeproj`, choose the **DocShot** scheme and run on **My Mac**.

If you also have the released DocShot installed, quit it while you run your own build. Both copies
listen for the same screenshot shortcut.

## Before you open a pull request

Run all three and make sure they pass:

```bash
swift test
xcodebuild test -project DocShot.xcodeproj -scheme DocShot -destination 'platform=macOS'
./Scripts/audit-test-parity.sh
```

Tests run through both SwiftPM and the Xcode test target. If you add a test file, add it to the
Xcode test target as well. Any intended difference between the two (a SwiftPM-only suite, or a
production file compiled into the test target) is declared in `Tests/target-parity.json`, and the
parity script fails on anything undeclared. [Test architecture](docs/TEST_ARCHITECTURE.md) explains the
layout.

## Conventions

- **Commits:** a short prefix and a plain summary, for example `fix: keep the thumbnail open after
  Copy` or `feat(editor): ruler tool`. Prefixes in use: `feat`, `fix`, `docs`, `test`, `refactor`.
- **Code:** Swift 6. Follow the style of the file you are changing, and keep logic that can be
  tested out of views.
- **Text in the app:** UK English, short and plain.
- **Privacy:** DocShot keeps everything on the Mac. Do not add network calls, analytics or
  telemetry. Do not put real personal data, secrets or real screenshots in tests, fixtures or pull
  requests.

## Reporting bugs

Open an issue with your macOS version, the DocShot version or build number, what you did, what you
expected and what happened. A screenshot or short recording helps, as long as it shows nothing
private.

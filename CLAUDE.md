# CLAUDE.md

MacDraw: pressure-sensitive tablet drawing app for macOS (Swift Package, macOS 13+).

## After every change

1. Add or update unit tests in `Tests/MacDrawTests` for the change.
2. Run the unit tests: `swift test`. All must pass before committing.
   Swift needs macOS; on Linux, push a branch and let the CI `Build` workflow run them.
3. Open a brief PR on GitHub (`gh pr create`) containing:
   - **TL;DR**: one or two lines on the problem, one or two lines on the solution.
   - **Testing**: short evidence of how it was tested, e.g. the tests added and the
     `swift test` summary line or a link to the passing CI run.

Keep PRs short. No long change lists.

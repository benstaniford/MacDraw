# CLAUDE.md

MacDraw: pressure-sensitive tablet drawing app for macOS (Swift Package, macOS 13+).

## After every change

1. Add or update unit tests in `Tests/MacDrawTests` for the change.
2. Run the unit tests: `swift test`. All must pass before committing.
   Swift needs macOS; on Linux, push a branch and let the CI `Build` workflow run them.
3. Open a brief PR on GitHub (`gh pr create`). If it addresses GitHub issues, put their
   numbers in square brackets at the start of the title, e.g. `[#8] Paste an image onto
   the canvas` or `[#9, #12] ...`, and add a `Closes #8` line per issue to the body so
   GitHub closes each issue when the PR is merged. The PR contains:
   - **TL;DR**: one or two lines on the problem, one or two lines on the solution.
   - **Testing**: short evidence of how it was tested, e.g. the tests added and the
     `swift test` summary line or a link to the passing CI run.

Keep PRs short. No long change lists.

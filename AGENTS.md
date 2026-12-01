# Working on ios18-joyeuse (iOS 18.7.12 on Redmi Note 9 Pro, joyeuse)

- Read `NOTES.md` before starting: goal, facts, artifacts and the next step.
- The user switches agents often. After each milestone, update the handoff in `NOTES.md`: commits, CI run IDs, boot results, unfinished work. Keep observations apart from guesses.
- Commit completed changes. Use `gh` for GitHub Actions builds and logs (`gh workflow run xnu.yml`).
- Do not add `Co-Authored-By` trailers to commits. Credit upstream in `README.md` only.
- Device bring-up uses temporary `fastboot boot` images. Warn the user before every fastboot command. Ask before any step that erases data (`userdata`, `boot`, erase).
- Do not touch the partition backups in `../backups/`. Keep bootloaders, modem, persist and the backups intact.
- Keep device dumps, serial numbers, calibration data, IPSW files, Apple and Qualcomm firmware and images out of git. `research/` and `backups/` are ignored.
- Code from projects without a license (olaffx/ios-miatoll, qdizax-w/hakios-sm7125) is reference-only. Do not copy it. Ask the user first.
- `docs/upstream/` holds Bergamota's README and engineering log (beryllium era). The active plan is `NOTES.md`.

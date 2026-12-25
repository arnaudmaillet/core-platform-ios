---
paths:
  - ".github/**"
  - "Scripts/**"
---
# Changing CI or scripts

- **Read `CLAUDE.md`'s CI shape first.** A pull request tests only the packages it changes (`.github/scripts/select_packages.py`), plus the guards. The full suite runs once a day on `develop`, and by hand.
- **Test the pipeline's scripts**: `python3 -m unittest discover .github/scripts/tests`. CI runs them too.
- **Extend the existing script or job** rather than adding a second one that does part of the same thing.
- **The owner's Mac runs a session's work or CI, never both.** Sending lanes to it follows the three steps in `CLAUDE.md`'s CI shape.
- **A rerun keeps the original run's variables.** To test a changed variable, push a new commit.
- **A change to `ci.yml` updates `CLAUDE.md`'s CI shape** in the same pull request.

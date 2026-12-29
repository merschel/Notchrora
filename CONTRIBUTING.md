# Contributing

Great that you want to help. Please write bug reports and pull requests in English.

## Build and test

You need macOS 26 and Apple's Command Line Tools.

```bash
./build.sh --no-install            # builds into build/Notchbeacon.app
.build/release/Notchbeacon --selftest    # rules, flows, hooks, spacing
shellcheck ./*.sh scripts/*.sh     # scripts (brew install shellcheck)
scripts/check-translations.py      # missing or wrong translations
```

`./build.sh` without the option replaces the installed app and restarts it. `scripts/e2e.sh` checks flows in the running app; what it covers is listed in [docs/e2e-matrix.md](docs/e2e-matrix.md) (in German).

## Before you change something

Read the section “Weiterbauen” in [CLAUDE.md](CLAUDE.md). It is in German; Claude or a translator will get you through it. Every pitfall listed there has really happened.

- A bug fix comes with a case in the self-test that fails without the fix.
- New code comments are in English.
- Texts in the interface are written in English, as `L("Later")`, and need a German translation; other languages are welcome. [docs/translating.md](docs/translating.md) explains how.
- No names of events, projects, files or accounts go into the log.
- New connections to the outside belong in the “Privacy” table of README.md and in “Datenschutz” in README.de.md. Both versions say the same.
- Images and test data never show real events, names or notifications.

## Pull requests

`main` is protected, so every change goes through a pull request. One topic per pull request, with a sentence on why. If something visible changes, attach a preview image (`Notchbeacon --snapshot <png> <mode> --notch`). For larger changes, please open an issue first.

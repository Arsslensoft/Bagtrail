# Bagtrail

An app for iOS and Android for trips, the bags in them and what is packed in each bag. It is free and fully local: it hosts nothing, has no server and makes no network calls, which `mobile/test/core/offline_test.dart` checks. The Flutter app in `mobile/` replaced the earlier React, Vite and Capacitor app, which is gone from the tree (`docs/plans/done/flutter-rewrite.md`). The public repository started from one commit on 2026-12-26; the maintainer keeps the history before it as a git bundle.

## Layout

- `mobile/`: the Flutter app, with its tests and the `android` and `ios` projects. Run Flutter commands from `mobile/`; where Flutter isn't installed, `mobile/tool/docker/flutter.sh` runs them in Docker.
- `ml/`: gathers the data for the item model and trains it. The app ships only the result, `mobile/assets/models/items.bin`.
- `docs/`: notes, such as the sources of the bundled data. Plans that are done are in `docs/plans/done`.
- `tool/`: `ci/` holds the scripts the workflows run, and `github/apply_settings.sh` the repository's settings.
- `fastlane/metadata/`: the store listing.

`main` takes only pull requests that pass CI (`.github/workflows/ci.yml` and the checks in `CONTRIBUTING.md`). A new file of someone else's needs its licence in `REUSE.toml`. A `v*` tag sends the app to the stores' testing tracks (`.github/workflows/store.yml`).

## Commits

Every commit follows [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/).

- One commit per logical change: `feat`, `fix`, `test`, `chore`, `docs`, `refactor` or `revert`. A feature and its tests may be separate commits.
- Subject: `type(scope): what it does now`, in lower case and plain words, with no full stop. The scope is the area touched, from the list in `tool/ci/lint_commits.mjs`, which CI checks; for example `trips`, `luggage`, `customs`, `tag-guard`, `ui`, `deps`, `mobile`, `android`, `ios`, `ml`, `ci`, `repo` or `release`.
- Body, wrapped at about 72 columns: what was wrong or missing, what the code does now, and what checked it.
- Footer: an AI agent names its model and tool, and adds nothing else:

  ```text
  Assisted-by: Claude Opus 5.5 via Claude Code
  ```

  No `Co-Authored-By` line: the person committing stays the sole author.
- A change that exists only for a feature, such as a permission text or a config entry, goes in that feature's commit.
- Stage files by name. Never use `git add -A` or `git add .`.
- Ask before rewriting a commit that is already pushed, since that needs a force push.
- Several Claude sessions may work in this tree at once. Never stage files another session is changing; ask it first.

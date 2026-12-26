## What and why

<!-- What was wrong or missing, and how this fixes it. Link the issue: "Closes #123". The title of this
pull request is a Conventional Commit, `type(scope): what the change does`: see CONTRIBUTING.md. -->

## Checklist

- [ ] **Signed off.** Every commit has `Signed-off-by` with its author's name and email (`git commit -s`;
      `git rebase --signoff main` adds it to the ones you made), certifying the
      [DCO](https://developercertificate.org).
- [ ] **Conventional commits, one change each.** `type(scope): description`, lowercase, no period, and
      the title of this pull request follows the same rule. AI-assisted commits end with
      `Assisted-by: <model> via <tool>`, and no `Co-Authored-By`.
- [ ] **Tests.** A fix has its regression test in the same commit; other tests are in their own
      `test(scope)` commit. `flutter analyze`, `flutter test` and
      `dart format --output=none --set-exit-if-changed lib test integration_test` pass.
- [ ] **Still offline.** Nothing here opens a connection, asks for a network permission or sends data
      anywhere the person didn't choose.
- [ ] **What people have still opens.** I did not edit or regenerate anything in `mobile/test/fixtures`,
      and records, backups, trip files, QR codes and tag guard records of earlier versions still open.
- [ ] **Licences.** New third-party code or data is under a licence AGPL-3.0-only can carry, with an
      annotation in `REUSE.toml` and its source in `docs/bundled-data.md`. (Not applicable: nothing new.)
- [ ] **Nothing secret** is in the code, the tests, the logs or this description.

## Notes for the reviewer

<!-- Anything that needs a closer look: storage, encryption, native code, a customs rule. Screenshots of
the change are welcome, with no real booking or address on them. -->

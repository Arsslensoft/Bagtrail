# Security policy

Bagtrail keeps where people travel, what they carry and what it is worth, on their phone. If you find a way
to read it without the app lock's PIN, to open a backup without its passphrase, to change a tag guard record
without it being noticed, or to make the app send anything anywhere, please tell us privately first.

## Report a vulnerability

Open a private report with **GitHub security advisories** at <https://github.com/Arsslensoft/Bagtrail/security/advisories/new>. It isn't public
until a fix is out, and it keeps the report, the discussion and the fix in one private place.

Please don't open a public issue, a pull request or a discussion for a vulnerability, and don't post it
anywhere before it is fixed.

Include what we need to reproduce it: the app's version, the phone and its system version, and the steps. A
trip file, backup or QR code made only for the report helps; a real person's data does not.

If you can't use GitHub, write to contact@arsslensoft.com and ask for a way to send the details encrypted.

## Supported versions

Security fixes are made for the latest release only. Older versions get none: update first.

| Version | Supported |
| --- | --- |
| The latest release | Yes |
| Anything older | No |

## What is in scope

- **The app lock**: the PIN and its recovery code, the limit on wrong tries, how the key is kept in the
  Keychain or Keystore, and the encryption of the records and photos.
- **Backups**: the encryption of a backup file, and what a made-up one can do when it is opened.
- **Tag guard**: any way to change, forge or remove part of a sealed record that its checks don't show.
- **What the app reads**: trip files, QR codes, barcodes, boarding passes and photos that make it crash,
  run something or take in what it should not.
- **The offline promise**: anything that makes the app open a connection, or leak data to another app, the
  clipboard, a log or a screenshot of a locked app.
- **The builds**: the release workflows, and anything in the repository's CI that could change what is
  released.

## What is not in scope

- A phone that is rooted, jailbroken or already controlled by the attacker, and a weak backup passphrase.
- The clock of the phone: tag guard takes its time from it, as the app says.
- What a person chose to share: an "if found" tag, a trip file or a report shows what it was made to show.
- Flaws in Flutter, Android, iOS or Google ML Kit with no Bagtrail part in them: report those to their
  projects.
- A customs rule that is wrong or out of date: open an issue for it.
- Reports from automated scanners with no demonstrated effect.

## What to expect

| When | What we do |
| --- | --- |
| Within 3 business days | We answer: we have the report, whether we can reproduce it, and who is looking. |
| Within 14 days | We tell you whether it is a vulnerability, how serious, and when to expect a fix. |
| Within 90 days | We release a fix and publish an advisory that names you, unless you ask us not to. |

If a fix needs longer than 90 days, we tell you why before the 90 days are up and agree a date with you. If
you don't hear from us in 3 business days, write again: a report that went astray is our fault, not yours.

## Safe harbour

We will not take legal action against, or ask anyone to take it against, research that is done in good
faith to find and report a vulnerability in Bagtrail, that is done against your own phones and data and
never against other people's, and that stops once you have shown the flaw.

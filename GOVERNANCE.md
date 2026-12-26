# Governance

Bagtrail is a small project with one maintainer, who is accountable for what ships. This page says how
decisions are made, so that they are predictable and so that the project can grow past one person.

## Roles

- **Owner and maintainer**: [@iarsslen](https://github.com/iarsslen), for
  [Arsslensoft](https://github.com/Arsslensoft). Reviews and merges pull requests, decides what goes in,
  owns the release signing keys, and enforces the [Code of Conduct](CODE_OF_CONDUCT.md) and the
  [security policy](.github/SECURITY.md).
- **Contributors**: anyone who opens an issue, a pull request, or helps another user. They follow
  [CONTRIBUTING.md](CONTRIBUTING.md).
- **Maintainers (more than one)**: the owner may invite regular, trusted contributors with write access.
  They review and merge, and answer for what they merge; they never hold the signing keys.

## How decisions are made

- **Pull requests** are merged by a maintainer when CI passes, the commit rules are followed, and review is
  done. [CODEOWNERS](.github/CODEOWNERS) says who reviews what.
- **Larger changes** (a feature, a new format, a new dependency, a change to how the app is built) are
  agreed in an issue first, and plans are kept in [`docs/plans`](docs/plans).
- **Disagreement** is settled by discussion on the issue or pull request, looking for what is best for the
  people who travel with the app. If it isn't settled, the owner decides, and says why.
- **What never changes without the owner's explicit decision**: the licence; that the app is free, needs no
  account and never goes online; and the absence of telemetry.

## Releases

The owner makes releases. [release-please](https://github.com/googleapis/release-please) proposes the next
version and the changelog from the Conventional Commits, and the owner merges its pull request. The tag
sends the app to the stores' testing tracks and drafts the GitHub release; the owner promotes the first and
signs and publishes the second.

## Becoming a maintainer

Contributors who have had several changes merged, reviewed others' work well, and kept to the rules here
may be invited by the owner. A maintainer who is inactive for a year, or who doesn't keep to the Code of
Conduct, loses write access, with thanks.

## Changing this page

By a pull request the owner approves.

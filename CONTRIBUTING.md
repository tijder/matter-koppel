# Contributing

## Commits

[Conventional Commits](https://www.conventionalcommits.org/): `<type>[(scope)][!]: <description>`.
The release workflow derives the version bump and the release notes from them:

| Commit | Result |
|---|---|
| `fix: …`, `chore: …`, `docs: …`, … | patch |
| `feat: …` | minor |
| `feat!: …` or `BREAKING CHANGE` in the body | major |

A PR with a subject that does not follow this fails on the *Commit messages* job.

## Before you push

```sh
flutter gen-l10n
flutter analyze && flutter test
```

The generated files (`lib/l10n/app_localizations*.dart`) are committed; CI checks that
they match their source.

## No Google Play services

The app has to run on a phone without them. CI searches the release APK for classes of
Play services, ML Kit and Firebase and fails when it finds any, so check what a new
plugin pulls in on Android before adding it.

## This repo is public

- No tokens, pairing codes of real devices, Thread datasets or private hostnames in code,
  tests or examples.
- `key.properties` and keystores are in `.gitignore` and belong there.

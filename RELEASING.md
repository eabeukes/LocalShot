# Releasing Localshot

Localshot releases are built, tested, and published by GitHub Actions. Every update ZIP is cryptographically signed with Sparkle, and each GitHub Release carries the `appcast.xml` used by installed apps to discover updates.

## One-time setup

In the repository's **Settings → Secrets and variables → Actions**, add:

- Secret `SPARKLE_PRIVATE_KEY`: the private EdDSA key exported by Sparkle's `generate_keys` tool.
- Variable `SPARKLE_PUBLIC_KEY`: the public EdDSA key printed by Sparkle's `generate_keys` tool.

Generate and export the Sparkle key once from a trusted Mac:

```sh
swift package --disable-sandbox resolve
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account localshot
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account localshot -x /secure/path/localshot-sparkle-private-key
```

Back up the private key securely and do not commit it. GitHub-only releases cannot rotate this key for people who already have Localshot installed, so losing it prevents future automatic updates for those users.

No Apple certificate, notarisation credentials, App Store record, GitHub environment, or GitHub Pages site is required. The appcast is served directly from the latest GitHub Release.

## Publish a release

1. Update `CFBundleShortVersionString` and increment the integer `CFBundleVersion` in `Resources/Info.plist`.
2. Commit the release version.
3. Create and push a matching semantic version tag, for example `v1.0.5`.
4. Confirm the GitHub Release contains the versioned ZIP, stable `Localshot-arm64.zip`, `appcast.xml`, and `SHA256SUMS`.

The workflow rejects tags that do not match the app bundle version. Pull requests and ordinary pushes never access the Sparkle private key.

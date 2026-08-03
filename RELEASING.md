# Releasing Localshot

Localshot releases are built, tested, signed, notarized, and published by GitHub Actions. The release ZIP is also signed for Sparkle, and each GitHub Release carries the `appcast.xml` used by installed apps to discover updates.

## One-time setup

Create a GitHub environment named `release` and require manual approval for it. Add these environment secrets:

- `MACOS_CERTIFICATE_P12_BASE64`: base64-encoded Developer ID Application certificate exported as PKCS#12.
- `MACOS_CERTIFICATE_PASSWORD`: password used when exporting the certificate.
- `MACOS_SIGNING_IDENTITY`: full identity, such as `Developer ID Application: Name (TEAMID)`.
- `APP_STORE_CONNECT_PRIVATE_KEY_BASE64`: base64-encoded App Store Connect API `.p8` key.
- `APP_STORE_CONNECT_KEY_ID`: App Store Connect API key ID.
- `APP_STORE_CONNECT_ISSUER_ID`: App Store Connect API issuer ID.
- `SPARKLE_PRIVATE_KEY`: private EdDSA key exported by Sparkle's `generate_keys` tool.

Add one environment variable:

- `SPARKLE_PUBLIC_KEY`: public EdDSA key printed by Sparkle's `generate_keys` tool.

Generate and export the Sparkle key once from a trusted Mac:

```sh
swift package --disable-sandbox resolve
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account localshot
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account localshot -x /secure/path/localshot-sparkle-private-key
```

Back up the private key securely. Losing it prevents installed versions from accepting future updates. Do not commit it.

In GitHub, enable Actions under **Settings → Pages → Build and deployment** only if a website is added later. The current appcast is served directly from the latest GitHub Release and does not require GitHub Pages.

## Publish a release

1. Update `CFBundleShortVersionString` and increment the integer `CFBundleVersion` in `Resources/Info.plist`.
2. Commit the release version.
3. Create and push a matching semantic version tag, for example `v1.0.5`.
4. Approve the `release` environment deployment.
5. Confirm the GitHub Release contains the versioned ZIP, stable `Localshot-arm64.zip`, `appcast.xml`, and `SHA256SUMS`.

The workflow rejects tags that do not match the app bundle version. Pull requests and ordinary pushes never receive release credentials.

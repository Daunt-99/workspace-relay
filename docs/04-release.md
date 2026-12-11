# 4. Developer ID, notarization and updates

This repo does not include a signing identity, credentials, update feed or
distribution server. None should be created or uploaded automatically from a
developer's personal account.

1. **Signing in Xcode.** Sign into Xcode with the appropriate Apple Developer
   account. Use a **Developer ID Application** certificate and the correct team.
   Choose the production bundle identifier before shipping; changing it later
   can invalidate existing privacy permissions and updater continuity. Keep
   Hardened Runtime enabled and the Apple Events entitlement. Archive the
   WorkspaceRelay scheme and export for Developer ID distribution from Organizer.
2. **Notarize the export.** Create a notarytool Keychain profile locally, using an
   Apple-supported credential method. In a clean staging directory, run:
   ```sh
   APP="WorkspaceRelay.app"
   codesign --verify --deep --strict --verbose=2 "$APP"
   /usr/bin/ditto -c -k --keepParent "$APP" WorkspaceRelay-notary.zip
   xcrun notarytool submit WorkspaceRelay-notary.zip --keychain-profile WorkspaceRelayNotary --wait
   xcrun stapler staple "$APP"
   xcrun stapler validate "$APP"
   spctl --assess --type execute --verbose=4 "$APP"
   /usr/bin/ditto -c -k --keepParent "$APP" WorkspaceRelay.zip
   ```
   Stop if the notary submission is rejected; use its submission ID and
   `xcrun notarytool log` to diagnose. Publish only the final stapled archive.
3. **Sparkle.** Use the compatible official Sparkle distribution's `generate_keys`
   tool on the release signing Mac. Keep the private EdDSA key in secure storage.
   Add just the generated public key (`SUPublicEDKey`) and an HTTPS
   `SUFeedURL` to the release Info.plist before the next archive. The updater
   stays off when either field is missing. Increment both the marketing and
   build version as appropriate. Use Sparkle's `generate_appcast` on the final
   notarized ZIP and host the archive and appcast at the configured HTTPS
   endpoint. Do not rely on anonymous access to artifacts in a private repo.
4. **Verify before release.** On a clean Mac/user, install a signed prior build,
   check for updates, accept and validate the install, and verify launch and
   permission persistence. Keep the live appcast unchanged on a failed trial run.

References: [Apple notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution),
[Sparkle setup](https://sparkle-project.org/documentation/) and
[Sparkle publishing](https://sparkle-project.org/documentation/publishing/).

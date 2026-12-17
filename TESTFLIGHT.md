# FrameShift cloud builds

Pushes that change the app or build scripts on main or fix/reference-scan run the FrameShift unit tests in an iPhone simulator and compile an unsigned Release build. Uploads require a manual run and passing checks. This does not submit an App Store release.

## One-time signing setup

Create the [testflight environment](https://github.com/anikam13/frameshift/settings/environments) in GitHub. Restrict deployment to the selected branches main and fix/reference-scan. Protect those branches and review workflow and Fastfile changes before authorizing a release. Add these five **environment secrets** directly in GitHub. Keep credentials out of commits, chat, and workflow inputs.

| Secret | Value |
|---|---|
| ASC_KEY_ID | Key ID of an [App Store Connect team API key](https://appstoreconnect.apple.com/access/integrations/api) |
| ASC_ISSUER_ID | Issuer ID for that team |
| ASC_PRIVATE_KEY | Entire downloaded .p8 text with headers and line breaks |
| DISTRIBUTION_P12 | Single-line Base64 of a valid Apple Distribution certificate and its private key for team 23D2L2P29Q |
| P12_PASSWORD | Password used to export the .p12 |

Use a team key with App Manager access for external distribution and access to Certificates, Identifiers & Profiles. Confirm both identifiers are registered under the same team. Fastlane creates or reuses dedicated App Store profiles for com.anirudhkamath.frameshift and com.anirudhkamath.frameshift.controls. If a certificate changes, replace the matching CI profiles in the Apple developer portal.

To prepare the certificate on a Mac, use Keychain Access → My Certificates, expand Apple Distribution to confirm the private key is present, then export as a password-protected .p12. This command copies its Base64 to the clipboard without printing it.

```sh
base64 < distribution.p12 | tr -d '\n' | pbcopy
```

## Release

1. In App Store Connect, configure TestFlight beta app information, contact and review details, any required internal group, and an external group with testers. Complete any outstanding agreements or compliance questions.
2. Open [FrameShift iOS](https://github.com/anikam13/frameshift/actions/workflows/ios.yml) and choose Run workflow. Select **fix/reference-scan** for the camera changes until they are merged. Confirm the version (default 1.5) and review ci/what-to-test.txt on that branch.
3. Leave release unchecked for validation only. Check it to sign and upload. Leave group blank to upload only, or supply the exact external group name to submit for Beta App Review and notify testers once approved.
4. Verify the build in App Store Connect. If processing or review outlasts the job, check whether the build already arrived before rerunning. A new upload increments the latest TestFlight build number for that version. Apple controls review and availability.

The simulator checks do not replace physical testing of camera, audio, relocking, and Photos access.

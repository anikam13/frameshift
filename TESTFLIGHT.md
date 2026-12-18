# FrameShift 1.5 TestFlight

Use **fix/reference-scan** for 1.5. The workflow on main has different release settings and older app code. Pushes run simulator unit tests and an unsigned iOS Release build. Only a manual dispatch with **release** checked can upload. The workflow never submits a public App Store release.

## Set up signing once

1. In [Apple Developer](https://developer.apple.com/account/resources/identifiers/list), select team `23D2L2P29Q`. Verify both explicit IDs, `com.anirudhkamath.frameshift` and `com.anirudhkamath.frameshift.controls`. Use the existing FrameShift app record for the first ID. The extension is embedded in that app.
2. Reuse a current **Apple Distribution** identity if the team has one with an exportable private key. If needed, an Account Holder or Admin can create one in Xcode → Settings → Accounts → Manage Certificates → +. In Keychain Access → My Certificates expand the identity to verify the private key and export the identity as a password-protected .p12. Keep it outside the repository. Leave other certificates in place.
3. For least privilege, have the Account Holder or Admin [create two App Store Connect profiles](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile/) with the same distribution certificate. Name them **FrameShift CI FrameShift** and **FrameShift CI FrameShiftControls** for the app and extension respectively. Fastlane looks for these profiles and attempts creation if absent. If Apple rejects that operation, have the administrator create the profiles instead of elevating the CI key. Renew both when the signing identity changes.
4. In [Users and Access → Integrations](https://appstoreconnect.apple.com/access/integrations/api), use a dedicated **team** API key with App Manager access for external distribution and access to the provisioning resources. The Account Holder can request API access if necessary. Save the issuer ID and the original AuthKey_KEYID.p8 file securely. Apple allows one download and [team keys cover all apps on the team](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api/).
5. In [GitHub Environments](https://github.com/anikam13/frameshift/settings/environments), select or create **testflight**. Choose selected branches and tags, allow only the branch **fix/reference-scan**, and require a trusted reviewer. If the only reviewer triggers a deployment, preventing self-review requires another reviewer. Inspect the exact commit and all scripts it runs before approving access, especially in this public repository.

## Store the five secrets

From this checkout on a Mac, use a private Terminal with GitHub CLI signed in as a repository admin. Run the helper after the environment is protected.

```sh
/usr/bin/ruby scripts/setup-testflight.rb
```

Enter the file paths without quotes, the issuer ID and the hidden export password. The helper checks the key format, certificate, matching private key, dates, team and GitHub restrictions. It names any replacements and waits for you to type SET. It sends each value to GitHub CLI over standard input. If interrupted, check the stored names before retrying. Apple validates the API key and permissions during deployment.

| Environment secret | Format |
|---|---|
| ASC_KEY_ID | Key ID from the original file name |
| ASC_ISSUER_ID | Team API issuer UUID |
| ASC_PRIVATE_KEY | Entire .p8 text with original line breaks |
| DISTRIBUTION_P12 | Single-line Base64 of the exported identity |
| P12_PASSWORD | Export password |

Keep credentials out of chat, workflow inputs, source control and logs. Verify names only with `gh secret list -R anikam13/frameshift -e testflight`.

## Upload and verify on iPhone

1. Open [FrameShift iOS](https://github.com/anikam13/frameshift/actions/workflows/ios.yml) → Run workflow. Select **fix/reference-scan**, version **1.5**, check **release** and leave **group** blank for the first upload. Review the deployment prompt. Fastlane increments the latest TestFlight number for 1.5, checks both App Store profiles and verifies team, identifiers, signatures and versions in the exported IPA.
2. Open [App Store Connect](https://appstoreconnect.apple.com/apps) → FrameShift → TestFlight. Check processing, any export compliance prompt and outstanding agreements. Check the build list before retrying a timed-out upload. Internal groups with automatic distribution may receive a processed build.
3. Create or reuse an internal testing group and install the processed build on a physical iPhone. Test the following before adding that same build to an external group.

| Test | Pass condition |
|---|---|
| Fresh install and Recreate | The selected reference is ready first. Return from the gallery without a repeated scan. Scroll starting on a tile. |
| Photos and burst | The thumbnail appears promptly. The count reflects confirmed saves. Deny Photos, retry after granting access, and check that every shot is accounted for. |
| iOS 18+ camera control | Launch from the Lock Screen, authenticate if prompted, capture and relock immediately. Verify in Photos after unlocking. Fully locked capture is outside 1.5. |
| Video | Exercise both cameras, both aspect ratios, overlay, zoom, stop, rapid restart, interruption, microphone denial and Photos denial. Check framing, front mirroring, audio sync and playback in Photos. The session gallery is photo-only. |
| Gallery | Swipe down from the top to dismiss. Verify that scrolling through a long session works and selection prevents dismissal. |
| QR | Use the three-dot menu with text and a website. Verify copy, cancel, rescan, and that opening a website requires a tap. |

## External testing and Beta App Review

Under TestFlight → Additional → [Test Information](https://developer.apple.com/help/app-store-connect/test-a-beta-version/provide-test-information/), enter a monitored feedback email, beta description and current review contact details. Use the following drafts after verifying them on the device.

**Beta description**

FrameShift helps you recreate a reference photo using live overlays and framing guides. Version 1.5 adds short portrait videos with sound, QR scanning and faster access to recent photos.

**Review notes**

No sign-in is required. Pick a sample in Explore, tap Recreate and grant camera access. Tap the white shutter for a photo or the small red video control to start and stop recording. Allow microphone access for video and Photos access to save. Videos appear in Apple Photos. The three-dot menu opens Scan QR Code. The optional Lock Screen control opens the app and may require authentication.

Create or reuse an [external group](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/) after creating the internal group. Add the tested build, paste [What to Test](ci/what-to-test.txt), choose notification preferences and submit for TestFlight App Review when authorized. Wait for approval before expecting external availability. A new upload is unnecessary for promoting the tested build.

For a future build already cleared for external review, supplying the exact existing external group name to the manual workflow requests review and tester notifications on approval. Leaving the field blank keeps Fastlane from requesting external distribution.

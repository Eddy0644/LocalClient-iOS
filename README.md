# Telegram iOS Source Code Compilation Guide

## This unofficial build

Source and build artifacts: [LocalClient-iOS](https://github.com/Eddy0644/LocalClient-iOS).

This is an unofficial client. Contacts has its own bottom tab rather than an entry in the Profile menu. Local Privacy / 本机隐私 is the first entry in Settings → Privacy and Security. Its English/Chinese controls independently suppress online announcements, proactively go offline, hide message/content read receipts, suppress typing activity, hide story views, and delay sends by 10–20 seconds. The existing Premium, “when?” prompt and selected-user approximate-presence controls remain separate.

Settings are stored on this device, separately for each account, and shared with this app's extensions through its App Group. Existing main-app settings migrate without overwriting shared values. They do not cancel Premium, alter Telegram's server privacy settings, or synchronize to other devices. Suppress Online retains the old Ghost Mode preference. Force Offline sends an offline update immediately on enabling and coalesces activity-triggered updates after about three seconds; it does not send idle offline heartbeats. Hidden receipts still update local unread/content state and expire view-once media, but are not queued for later disclosure when protection is disabled. Enabling protection cancels pending receipt requests; requests already received by Telegram cannot be recalled.

Delayed sends use Telegram's server-side scheduled messages, with one random 10–20 second delay per batch, recalculated after media upload. Explicitly selected schedules stay unchanged. Secret chats, bots, live locations and other unsupported sends fail instead of silently sending immediately; quick-reply sends are expanded into scheduled messages, and Send Now remains delayed while this protection is on. Disabling the option does not recall messages already scheduled on Telegram. These controls follow the distinctions in [AyuGram's Ghost Mode documentation](https://github.com/AyuGram/AyuGramDocs/blob/main/shared/ghost.md), with this client's requested 10–20 second interval. Replies/reactions, voice transcription, another logged-in client and network latency can still reveal activity. No mode promises absolute invisibility.

The separate presentation controls group exact presences into recently (up to 3 days), within a week, within a month, and a long time ago. Actual message, read, and other activity retains Telegram's short online window (about 30 seconds); it does not reveal an exact last-seen time afterwards. Member lists and member search follow live account-local presence and presentation changes, including the same activity window used by profile headers. Hiding this account's Premium also applies last-seen reciprocity: when your privacy rules do not share your status with someone, their exact last seen is not displayed. Other users' Premium status and actual server-side permissions are unchanged. Privacy switches take effect without restarting.

The `Build` GitHub Actions workflow uses the standard public `xcode-27` macOS runner, selects the Xcode version pinned in `versions.json`, runs focused local-policy and settings-language tests on the iPhone 17 / iOS 27.0 simulator, records native settings interactions in an isolated loginless test host, and builds a release arm64 **device** IPA. The settings proof artifact contains real-time simulator video and test evidence; it is not an authenticated-account or iOS 15 device launch test. Configure repository secrets `TELEGRAM_API_ID` and `TELEGRAM_API_HASH` with your own application credentials, then run the workflow. Credentials are injected into ignored `build-input/` files, not committed. As with any Telegram client, the resulting binary contains its application API credentials.

Download `tg5LocalClient.ipa`, its SHA-256 file, and build metadata from the workflow artifact. The bundle identifier remains `org.eddy0644.localclient`, independent of the official app. This IPA is **ad-hoc signed for TrollStore**, not signed with an Apple developer/distribution certificate. Install it through TrollStore as an update; do not uninstall the existing app or delete its data. Other installation methods still require their own appropriate signing. Push notifications and Apple-only services require suitable signing and service configuration; this build does not provide Apple's or Telegram's production signing credentials.

Device builds use transient, self-signed adaptations of the official fake provisioning profiles solely to satisfy Bazel's device-bundle inputs. Apple-identity signing stays disabled during compilation. Packaging removes every placeholder profile, signs frameworks and extensions inside-out, and embeds the app's and every extension's App Group, Keychain and identity entitlements (XML and iOS 15 DER forms). It deliberately does not grant unsandboxing, platform or private debugger privileges. A completely unsigned IPA loses these entitlements: TrollStore supplies defaults, but not Telegram's required App Group, so startup can stop at the empty window before account initialization. The packager runs macOS `codesign --verify --deep --strict` and checks device architecture, iOS 15.0 deployment targets, entitlements and profile removal. `ci.py verify` is read-only and does not overwrite downloaded build provenance. These checks do not substitute for an iOS 15/TrollStore device launch test.

The local Premium presentation override must not change actual messaging rights. The focused regression tests also exercise the chat-list item used by writable chat/forward selectors: a real Premium account can still select Premium-only recipients while its Premium UI is hidden. Packaging policy tests run with `python3 -m unittest discover -s build-system/tests -p test_ci.py`.

We welcome all developers to use our API and source code to create applications on our platform.
There are several things we require from **all developers** for the moment.

# Creating your Telegram Application

1. [**Obtain your own api_id**](https://core.telegram.org/api/obtaining_api_id) for your application.
2. Please **do not** use the name Telegram for your app — or make sure your users understand that it is unofficial.
3. Kindly **do not** use our standard logo (white paper plane in a blue circle) as your app's logo.
3. Please study our [**security guidelines**](https://core.telegram.org/mtproto/security_guidelines) and take good care of your users' data and privacy.
4. Please remember to publish **your** code too in order to comply with the licences.

# Quick Compilation Guide

## Get the Code

```
git clone --recursive -j8 https://github.com/TelegramMessenger/Telegram-iOS.git
```

## Setup Xcode

Install Xcode (directly from https://developer.apple.com/download/applications or using the App Store).

## Adjust Configuration

1. Generate a random identifier:
```
openssl rand -hex 8
```
2. Create a new Xcode project. Use `Telegram` as the Product Name. Use `org.{identifier from step 1}` as the Organization Identifier.
3. Open `Keychain Access` and navigate to `Certificates`. Locate `Apple Development: your@email.address (XXXXXXXXXX)` and double tap the certificate. Under `Details`, locate `Organizational Unit`. This is the Team ID.
4. Edit `build-system/template_minimal_development_configuration.json`. Use data from the previous steps.

## Generate an Xcode project

```
python3 build-system/Make/Make.py \
    --cacheDir="$HOME/telegram-bazel-cache" \
    generateProject \
    --configurationPath=build-system/template_minimal_development_configuration.json \
    --xcodeManagedCodesigning
```

# Advanced Compilation Guide

## Xcode

1. Copy and edit `build-system/appstore-configuration.json`.
2. Copy `build-system/fake-codesigning`. Create and download provisioning profiles, using the `profiles` folder as a reference for the entitlements.
3. Generate an Xcode project:
```
python3 build-system/Make/Make.py \
    --cacheDir="$HOME/telegram-bazel-cache" \
    generateProject \
    --configurationPath=configuration_from_step_1.json \
    --codesigningInformationPath=directory_from_step_2
```

## IPA

1. Repeat the steps from the previous section. Use distribution provisioning profiles.
2. Run:
```
python3 build-system/Make/Make.py \
    --cacheDir="$HOME/telegram-bazel-cache" \
    build \
    --configurationPath=...see previous section... \
    --codesigningInformationPath=...see previous section... \
    --buildNumber=100001 \
    --configuration=release_arm64
```

# FAQ

## Xcode is stuck at "build-request.json not updated yet"

Occasionally, you might observe the following message in your build log:
```
"/Users/xxx/Library/Developer/Xcode/DerivedData/Telegram-xxx/Build/Intermediates.noindex/XCBuildData/xxx.xcbuilddata/build-request.json" not updated yet, waiting...
```

Should this occur, simply cancel the ongoing build and initiate a new one.

## Telegram_xcodeproj: no such package 

Following a system restart, the auto-generated Xcode project might encounter a build failure accompanied by this error:
```
ERROR: Skipping '@rules_xcodeproj_generated//generator/Telegram/Telegram_xcodeproj:Telegram_xcodeproj': no such package '@rules_xcodeproj_generated//generator/Telegram/Telegram_xcodeproj': BUILD file not found in directory 'generator/Telegram/Telegram_xcodeproj' of external repository @rules_xcodeproj_generated. Add a BUILD file to a directory to mark it as a package.
```

If you encounter this issue, re-run the project generation steps in the README.


# Tips

## Codesigning is not required for simulator-only builds

Add `--disableProvisioningProfiles`:
```
python3 build-system/Make/Make.py \
    --cacheDir="$HOME/telegram-bazel-cache" \
    generateProject \
    --configurationPath=path-to-configuration.json \
    --codesigningInformationPath=path-to-provisioning-data \
    --disableProvisioningProfiles
```

## Versions

Each release is built using a specific Xcode version (see `versions.json`). The helper script checks the versions of the installed software and reports an error if they don't match the ones specified in `versions.json`. It is possible to bypass these checks:

```
python3 build-system/Make/Make.py --overrideXcodeVersion build ... # Don't check the version of Xcode
```

# Telegram iOS Source Code Compilation Guide

## This unofficial build

This is an unofficial client. Open Local Privacy / 本机隐私 by tapping Chats five times in succession or through Settings → Privacy and Security. The shortcut counts taps on the same tab, with at most 0.4 seconds between taps; the Settings debug shortcut still takes ten. Contacts has its own tab. Opposing arrows at the right of a contact mean Telegram reports that both people have saved each other. Opening Contacts or bringing it back to the foreground refreshes these relationships together, at most once every two minutes per account. This does not require uploading the device address book or opening individual chats. Offline, the last known status remains visible.

Settings are stored on this device, separately for each account, and shared with this app's extensions through its App Group. Existing main-app settings migrate without overwriting shared values. They do not cancel Premium, alter Telegram's server privacy settings, or synchronize to other devices. Suppress Online retains the old Ghost Mode preference. Force Offline sends an offline update immediately on enabling and coalesces activity-triggered updates after about three seconds; it does not send idle offline heartbeats. Hidden receipts still update local unread/content state and expire view-once media, but are not queued for later disclosure when protection is disabled. Enabling protection cancels pending receipt requests; requests already received by Telegram cannot be recalled.

Delayed sends use Telegram's server-side scheduled messages, with one random 10–20 second delay per batch, recalculated after media upload. In an ordinary chat, hold the Send button and choose **Send Now / 立即发送** to skip the automatic delay for that send only. The action appears only when delay is on. The next send is delayed again, even if the previous one is still uploading. Send Without Sound does not skip the delay. Explicitly selected schedules stay unchanged. Unsupported automatic schedules (including bots and secret chats) still fail rather than silently sending immediately. Turning delay off does not recall messages already scheduled. Other activity can still reveal that you are online.

Local Premium and Hide My Premium are mutually exclusive. Turning both off follows the real subscription. Local Premium changes presentation here, not Telegram's server privileges, quotas or what other clients see. Hide Stories removes discovery surfaces such as the Chats and archive trays and profile story indicators; it neither marks stories seen nor removes story messages or explicit links. Hide Others’ Profile Levels removes the badge next to last seen, not your own rating. Hide Others’ Money Balances hides the balance on other people's profiles without changing your own balance or wallet. Turn Approximate Last Seen off to pause the selected-user filter without deleting its list; turning it back on restores the selection.

The separate presentation controls group exact presences into recently (up to 3 days), within a week, within a month, and a long time ago. Actual message, read, and other activity retains Telegram's short online window (about 30 seconds); it does not reveal an exact last-seen time afterwards. Member lists and member search follow live account-local presence and presentation changes, including the same activity window used by profile headers. Hiding this account's Premium also applies last-seen reciprocity: when your privacy rules do not share your status with someone, their exact last seen is not displayed. Other users' Premium status and actual server-side permissions are unchanged. Privacy switches take effect without restarting.

The `Build` GitHub Actions workflow compiles with the Xcode pinned in `versions.json` on standard public macOS runners, runs focused native tests on iOS 26.5 and 27.0 simulators, records settings and chat interactions in isolated loginless hosts, and builds a release arm64 **device** IPA. The proof artifacts are not authenticated-account or iOS 15 device launch tests. Configure repository secrets `TELEGRAM_API_ID` and `TELEGRAM_API_HASH` with your own application credentials, then run the workflow. Credentials are injected into ignored `build-input/` files, not committed. As with any Telegram client, the resulting binary contains its application API credentials.

Choose the package for your installation method. Each workflow artifact includes its SHA-256 file and build metadata. Neither contains an Apple distribution identity.

- **Distribution re-signing:** `tg9LocalClient-Direct.ipa` (`org.eddy0644.localclient.direct`) is a single app with private storage, preferences and Keychain. Sign it and its embedded frameworks locally with your distribution identity and an appropriate provisioning profile. Use the App ID allowed by the profile, keep `LocalClientStandalone` in Info.plist, and do not copy entitlements from the TrollStore build. For Ad Hoc distribution the registered devices must include the target phone. Keep the same signing team and bundle ID for updates. This installation starts separately; it cannot import a LiveContainer login or share data with the other package. It has no Share, Widget, Siri, notification or screen broadcast extensions. Push and other Apple services require separate provisioning and service configuration.
- **TrollStore:** `tg9LocalClient.ipa` retains `org.eddy0644.localclient`, its App Group, shared Keychain and extensions. Install as an update; do not uninstall or replace it with Direct. A missing group is reported instead of opening a fresh account directory.

Device builds use temporary provisioning profiles solely as Bazel inputs. Packaging removes every placeholder profile, signs inside-out and runs `codesign --verify --deep --strict`. `python3 build-system/ci.py verify` (add `--standalone` for Direct) checks the downloaded package before re-signing without modifying its build records. The full Direct simulator app must reach Start Messaging on cold launch and relaunch. This is not a physical-device test of either signing method.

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

# Telegram iOS Source Code Compilation Guide

## This unofficial build

This fork is an unofficial client. Settings → Privacy and Security → Local Privacy / 本机隐私 contains local presentation controls for hiding this account's Premium status, hiding the “when?” presence prompt, and showing only approximate presence for selected users. These settings are stored on this device, separately for each account; they do not cancel Premium, alter Telegram's server privacy settings, or synchronize to other devices. Exact presences are grouped into recently (up to 3 days), within a week, within a month, and a long time ago; an online selected user is shown as recently. Other users' Premium status is unchanged. Fully quit and reopen the app after changing these presentation options so already-cached screens are refreshed. Both custom settings pages include built-in Chinese and English text, following Telegram's current interface language (English for other languages).

Ghost Mode / 隐身模式 is a separate page in the main settings list beneath Profile, next to Privacy and Security, and in My Profile; it is not nested at the bottom of the Privacy page. Its five independent switches show an enabled count out of five, not cumulative presets: Don't Read Messages, Don't Read Stories, Don't Send Online, Don't Send Typing, and Go Offline Automatically. They default off, apply live per account, and are stored in this installation's App Group so extensions use the same policy. The design follows [AyuGram's five controls](https://github.com/AyuGram/AyuGramDesktop/blob/dev/Telegram/SourceFiles/ayu/ayu_settings.h) and [three-second offline worker](https://github.com/AyuGram/AyuGramDesktop/blob/dev/Telegram/SourceFiles/ayu/ayu_worker.cpp); no AyuGram source is copied.

Ghost controls suppress actual outgoing state/receipt requests, not just UI. Messages and history keep syncing. Message ghost reads leave authoritative unread markers intact, so unread badges may remain; switching the option off alone does not flush suppressed reads, while a later normal read can mark those messages read. Automatic offline requests offline status within about three seconds of online-inducing activity or an observed own-online status, not after an inactivity timeout. It is independent of blocking online heartbeats, so enable both if desired. None of these can hide the connection itself, deliberately sent messages, activity on another client, or undo a request already transmitted. The account-free UI harness renders the production pages and tests native controls in both languages/light and dark; it does not replace a logged-in device/server observation.

The `Build` GitHub Actions workflow uses the standard public `xcode-27` macOS runner, selects the Xcode version pinned in `versions.json`, runs focused privacy, ghost-network, localization and native settings-UI tests on the iPhone 17 / iOS 27.0 simulator, and builds a release arm64 **device** IPA. The checks cover time-bin boundaries, account isolation, shared persistence, request suppression, raw read-state preservation and live presence policy. Configure repository secrets `TELEGRAM_API_ID` and `TELEGRAM_API_HASH` with your own application credentials, then run the workflow. Credentials are injected into ignored `build-input/` files, not committed. As with any Telegram client, the resulting binary contains its application API credentials.

Download `tg3LocalClient.ipa`, its SHA-256 file, and build metadata from the workflow artifact (`3` denotes the third delivery, independently of the CI build number). The bundle identifier remains `org.eddy0644.localclient`, independent of the official app. This IPA is **ad-hoc signed for TrollStore**, not signed with an Apple developer/distribution certificate. Install it through TrollStore as an update; do not uninstall the existing app or delete its data. Other installation methods still require their own appropriate signing. Push notifications and Apple-only services require suitable signing and service configuration; this build does not provide Apple's or Telegram's production signing credentials.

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

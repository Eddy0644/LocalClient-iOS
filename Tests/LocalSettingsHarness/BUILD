load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")
load("@build_bazel_rules_apple//apple:ios.bzl", "ios_application", "ios_ui_test")
load("@build_bazel_rules_apple//apple/testing/default_runner:ios_test_runner.bzl", "ios_test_runner")
load("//build-system/bazel-utils:plist_fragment.bzl", "plist_fragment")

plist_fragment(
    name = "Info",
    extension = "plist",
    template = """
    <key>CFBundleName</key><string>LocalSettingsHarness</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>UILaunchScreen</key><dict/>
    <key>UISupportedInterfaceOrientations</key><array><string>UIInterfaceOrientationPortrait</string></array>
    <key>UIApplicationSceneManifest</key><dict>
      <key>UIApplicationSupportsMultipleScenes</key><false/>
      <key>UISceneConfigurations</key><dict><key>UIWindowSceneSessionRoleApplication</key><array><dict>
        <key>UISceneConfigurationName</key><string>Default</string>
        <key>UISceneDelegateClassName</key><string>SceneDelegate</string>
      </dict></array></dict>
    </dict>
    """,
)

swift_library(
    name = "LocalSettingsHarnessLib",
    testonly = True,
    srcs = ["Sources/AppDelegate.swift", "Sources/MemberPresenceProof.swift", "Sources/LocalControlsProof.swift"],
    deps = [
        "//submodules/Display", "//submodules/ItemListUI", "//submodules/SettingsUI",
        "//submodules/TelegramCore", "//submodules/TelegramPresentationData", "//submodules/SSignalKit/SwiftSignalKit",
        "//submodules/TelegramUI/Components/NavigationBarNode",
        "//submodules/ContextUI", "//submodules/TelegramUI/Components/ContextControllerImpl",
        "//Tests/ComposerHarness:HarnessAppContext",
        "//submodules/Postbox", "//submodules/ItemListAvatarAndNameInfoItem", "//submodules/PeerInfoUI",
        "//submodules/TelegramUI/Components/PeerInfo/PeerInfoScreen",
        "//submodules/TelegramUI/Components/PeerInfo/PeerInfoPaneNode",
        "//submodules/TelegramUI/Components/ChatListHeaderComponent",
        "//submodules/TelegramUI/Components/ChatControllerInteraction",
        "//submodules/AccountContext", "//submodules/ChatListUI", "//submodules/ChatSendMessageActionUI",
        "//submodules/ComponentFlow", "//submodules/ContactsPeerItem", "//submodules/TabBarUI",
        "//submodules/AsyncDisplayKit",
    ],
)

ios_application(
    name = "LocalSettingsHarness",
    testonly = True,
    bundle_id = "org.eddy0644.LocalSettingsHarness",
    families = ["iphone"],
    minimum_os_version = "15.0",
    linkopts = ["-framework", "MediaPlayer"],
    infoplists = [":Info"],
    resources = [
        "//Telegram:AppStringResources",
        "//Telegram:GeneratedPresentationStrings/Resources/PresentationStrings.data",
        "//submodules/TelegramUI:TelegramUIAssets", "//submodules/TelegramUI:TelegramUIResources",
        "//submodules/LegacyComponents:LegacyComponentsResources", "//submodules/LegacyComponents:LegacyComponentsAssets",
    ],
    deps = ["//Tests/Common:Main", ":LocalSettingsHarnessLib"],
    visibility = ["//submodules/TelegramCore:__pkg__"],
)

ios_test_runner(
    name = "Runner",
    device_type = "iPhone 17",
    os_version = "27.0",
)

swift_library(
    name = "LocalSettingsUITestsLib",
    testonly = True,
    srcs = ["UITests/LocalSettingsUITests.swift", "UITests/MemberPresenceUITests.swift", "UITests/LocalControlsUITests.swift"],
)

ios_ui_test(
    name = "LocalSettingsUITests",
    size = "large",
    minimum_os_version = "15.0",
    runner = ":Runner",
    test_host = ":LocalSettingsHarness",
    deps = [":LocalSettingsUITestsLib"],
)

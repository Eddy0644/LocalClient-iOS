load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")
load("@build_bazel_rules_apple//apple:ios.bzl", "ios_application", "ios_ui_test", "ios_unit_test")
load("@build_bazel_rules_apple//apple/testing/default_runner:ios_test_runner.bzl", "ios_test_runner")
load("//build-system/bazel-utils:plist_fragment.bzl", "plist_fragment")
load("@rules_cc//cc:objc_library.bzl", "objc_library")

objc_library(name = "Main", testonly = True, srcs = ["Sources/main.m"])

plist_fragment(
    name = "Info",
    extension = "plist",
    template = """
    <key>CFBundleName</key><string>ChatLifecycleHarness</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>UILaunchScreen</key><dict/>
    <key>UISupportedInterfaceOrientations</key><array><string>UIInterfaceOrientationPortrait</string></array>
    <key>UIApplicationSceneManifest</key><dict>
      <key>UIApplicationSupportsMultipleScenes</key><false/>
      <key>UISceneConfigurations</key><dict><key>UIWindowSceneSessionRoleApplication</key><array><dict>
        <key>UISceneConfigurationName</key><string>Default</string>
        <key>UISceneDelegateClassName</key><string>LifecycleSceneDelegate</string>
      </dict></array></dict>
    </dict>
    """,
)

swift_library(
    name = "ChatLifecycleHarnessLib",
    testonly = True,
    srcs = [
        "Sources/AppDelegate.swift",
        "//Tests/ComposerHarness:Sources/HarnessPanelHost.swift",
        "//Tests/ComposerHarness:Sources/HarnessScenario.swift",
    ],
    deps = [
        "//Tests/ComposerHarness:HarnessAppContext",
        "//submodules/Display", "//submodules/AsyncDisplayKit",
        "//submodules/TelegramUI", "//submodules/TelegramCore", "//submodules/Postbox",
        "//submodules/TelegramPresentationData", "//submodules/SSignalKit/SwiftSignalKit",
        "//submodules/AccountContext", "//submodules/ChatInterfaceState",
        "//submodules/ChatPresentationInterfaceState", "//submodules/TelegramUIPreferences",
        "//submodules/TextFormat", "//submodules/BrowserUI",
        "//submodules/TelegramUI/Components/NavigationBarNode",
        "//submodules/TelegramUI/Components/Chat/ChatTextInputPanelNode",
        "//submodules/TelegramUI/Components/Chat/ChatInputTextNode",
    ],
)

ios_application(
    name = "ChatLifecycleHarness",
    testonly = True,
    bundle_id = "org.eddy0644.ChatLifecycleHarness",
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
    deps = [":Main", ":ChatLifecycleHarnessLib"],
)

swift_library(
    name = "ChatSendCompletionTestHostLib",
    testonly = True,
    srcs = ["Sources/CompletionTestHost.swift"],
)

ios_application(
    name = "ChatSendCompletionTestHost",
    testonly = True,
    bundle_id = "org.eddy0644.ChatSendCompletionTestHost",
    families = ["iphone"],
    minimum_os_version = "15.0",
    infoplists = [":Info"],
    deps = [":Main", ":ChatSendCompletionTestHostLib"],
)

ios_test_runner(name = "Runner", device_type = "iPhone 17", os_version = "27.0")

swift_library(
    name = "ChatSendCompletionTestsLib",
    testonly = True,
    srcs = ["//submodules/TelegramUI:Tests/ChatSendCompletionTests.swift"],
    deps = [
        "//submodules/TelegramUI", "//submodules/TelegramCore", "//submodules/Postbox",
        "//submodules/AccountContext",
        "//submodules/ChatInterfaceState", "//submodules/ChatPresentationInterfaceState",
    ],
)

ios_unit_test(
    name = "ChatSendCompletionTests",
    minimum_os_version = "15.0",
    runner = ":Runner",
    test_host = ":ChatSendCompletionTestHost",
    linkopts = ["-framework", "MediaPlayer"],
    deps = [":ChatSendCompletionTestsLib"],
)

swift_library(
    name = "ChatLifecycleUITestsLib",
    testonly = True,
    srcs = ["UITests/ChatLifecycleUITests.swift"],
)

ios_ui_test(
    name = "ChatLifecycleUITests",
    size = "large",
    minimum_os_version = "15.0",
    runner = ":Runner",
    test_host = ":ChatLifecycleHarness",
    deps = [":ChatLifecycleUITestsLib"],
)

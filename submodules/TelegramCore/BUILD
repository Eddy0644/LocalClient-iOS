load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")
load("@build_bazel_rules_apple//apple:ios.bzl", "ios_unit_test")
load("@build_bazel_rules_apple//apple/testing/default_runner:ios_test_runner.bzl", "ios_test_runner")

swift_library(
    name = "TelegramCore",
    module_name = "TelegramCore",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
    ],
    deps = [
        "//submodules/TelegramApi:TelegramApi",
        "//submodules/MtProtoKit:MtProtoKit",
        "//submodules/MediaPreuploadRegistry:MediaPreuploadRegistry",
        "//submodules/WebProxyTransport:WebProxyTransport",
        "//submodules/SSignalKit/SwiftSignalKit:SwiftSignalKit",
        "//submodules/Postbox:Postbox",
        "//submodules/CloudData:CloudData",
        "//submodules/EncryptionProvider:EncryptionProvider",
        "//submodules/CryptoUtils:CryptoUtils",
        "//submodules/NetworkLogging:NetworkLogging",
        "//submodules/Reachability:Reachability",
        "//submodules/ManagedFile:ManagedFile",
        "//submodules/Utils/RangeSet:RangeSet",
        "//submodules/Utils/DarwinDirStat",
        "//submodules/Emoji",
        "//submodules/TelegramCore/FlatBuffers",
        "//submodules/TelegramCore/FlatSerialization",
        "//submodules/MurMurHash32",
    ],
    visibility = [
        "//visibility:public",
    ],
)

swift_library(
    name = "TelegramCoreTestsLib",
    testonly = True,
    srcs = glob([
        "Tests/**/*.swift",
    ]),
    deps = [
        ":TelegramCore",
        "//submodules/SSignalKit/SwiftSignalKit:SwiftSignalKit",
        "//submodules/TelegramApi:TelegramApi",
        "//submodules/Utils/RangeSet:RangeSet",
        "//submodules/MtProtoKit:MtProtoKit",
        "//submodules/Postbox:Postbox",
        "//submodules/WebProxyTransport:WebProxyTransport",
        # InstantPageButtonLinkStyleTests round-trips through the flatc-generated TelegramCore_* types.
        "//submodules/TelegramCore/FlatBuffers",
        "//submodules/TelegramCore/FlatSerialization",
    ],
)

ios_test_runner(
    name = "TelegramCoreTestRunner",
    device_type = "iPhone 17",
    os_version = "26.5",
)

ios_unit_test(
    name = "TelegramCoreTests",
    minimum_os_version = "15.0",
    runner = ":TelegramCoreTestRunner",
    # This aggregate includes GhostModeSettingsTests, which needs live Darwin IPC.
    test_host = "//Tests/LocalSettingsHarness:LocalSettingsHarness",
    linkopts = ["-framework", "MediaPlayer"],
    deps = [
        ":TelegramCoreTestsLib",
    ],
    visibility = [
        "//visibility:public",
    ],
)

swift_library(
    name = "LocalPrivacySettingsTestsLib",
    testonly = True,
    srcs = ["Tests/LocalPrivacySettingsTests.swift"],
    deps = [
        ":TelegramCore",
        "//submodules/Postbox:Postbox",
        "//submodules/SSignalKit/SwiftSignalKit:SwiftSignalKit",
    ],
)

ios_test_runner(
    name = "LocalPrivacySettingsTestRunner",
    device_type = "iPhone 17",
    os_version = "27.0",
)

ios_unit_test(
    name = "LocalPrivacySettingsTests",
    minimum_os_version = "15.0",
    runner = ":LocalPrivacySettingsTestRunner",
    deps = [":LocalPrivacySettingsTestsLib"],
    visibility = ["//visibility:public"],
)

swift_library(
    name = "GhostModeSettingsTestsLib",
    testonly = True,
    srcs = glob(["Tests/GhostMode*.swift"]) + [
        "Tests/StateSync/StateSyncFixture.swift",
        "Tests/StateSync/ScriptedServer.swift",
        "Tests/StateSync/UnusedEncryptionProvider.swift",
    ],
    deps = [
        ":TelegramCore",
        "//submodules/Postbox:Postbox",
        "//submodules/SSignalKit/SwiftSignalKit:SwiftSignalKit",
        "//submodules/TelegramApi:TelegramApi",
        "//submodules/MtProtoKit:MtProtoKit",
        "//submodules/EncryptionProvider:EncryptionProvider",
    ],
)

ios_unit_test(
    name = "GhostModeSettingsTests",
    minimum_os_version = "15.0",
    runner = ":LocalPrivacySettingsTestRunner",
    # The hostless logic runner disables libnotify (NOTIFY_STATUS_OPT_DISABLE).
    test_host = "//Tests/LocalSettingsHarness:LocalSettingsHarness",
    linkopts = ["-framework", "MediaPlayer"],
    deps = [":GhostModeSettingsTestsLib"],
    visibility = ["//visibility:public"],
)

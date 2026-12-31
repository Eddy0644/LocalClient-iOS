import Security
import XCTest
@testable import PasscodeCore

final class PasscodeStorageTests: XCTestCase {
    private let sharedGroup = "group.org.example.client"
    private let privateGroup = "A123456789.org.example.client"

    func testStandaloneCredentialsUseOnlyTheResignedApplicationIdentity() throws {
        let environment = PasscodeEnvironment()
        let config = PasscodeConfiguration(appGroupIdentifier: self.sharedGroup, processRole: .standaloneApp, biometricKeychainService: "test.biometric")
        try environment.configure(config, privateAccessGroup: { self.privateGroup })
        XCTAssertTrue(environment.isMainApp)
        let keychain = PasscodeKeychain(environment: environment)
        for account in ["credential", "device", "attempts", "biometric.123"] {
            let query = try keychain.query(account)
            XCTAssertEqual(query[kSecAttrAccessGroup as String] as? String, self.privateGroup)
        }
        XCTAssertThrowsError(try environment.configure(PasscodeConfiguration(appGroupIdentifier: self.sharedGroup, processRole: .mainApp), privateAccessGroup: { self.privateGroup }))
    }

    func testStandaloneCannotFallBackToAnUnscopedOrSharedQuery() throws {
        let environment = PasscodeEnvironment()
        let config = PasscodeConfiguration(appGroupIdentifier: self.sharedGroup, processRole: .standaloneApp)
        XCTAssertThrowsError(try environment.configure(config))
        var resolved: String?
        try environment.configure(config, privateAccessGroup: { resolved })
        let keychain = PasscodeKeychain(environment: environment)
        XCTAssertThrowsError(try keychain.query("credential"))
        resolved = self.sharedGroup
        XCTAssertThrowsError(try keychain.query("device"))
        resolved = "A123456789.org.example.other"
        XCTAssertThrowsError(try keychain.query("attempts"))
        resolved = self.privateGroup
        XCTAssertEqual(try environment.sharedAccessGroup(), self.privateGroup)
    }

    func testGroupedAppAndExtensionsKeepDistinctBiometricAccess() throws {
        for role in [PasscodeConfiguration.ProcessRole.mainApp, .appExtension] {
            let environment = PasscodeEnvironment()
            try environment.configure(PasscodeConfiguration(appGroupIdentifier: self.sharedGroup, processRole: role, biometricKeychainService: "test.biometric"), privateAccessGroup: { self.privateGroup })
            let keychain = PasscodeKeychain(environment: environment)
            XCTAssertEqual(try keychain.query("credential")[kSecAttrAccessGroup as String] as? String, self.sharedGroup)
            if role == .appExtension {
                XCTAssertFalse(environment.isMainApp)
                XCTAssertThrowsError(try keychain.query("biometric.123"))
                XCTAssertThrowsError(try environment.privateAccessGroup())
            } else {
                XCTAssertEqual(try keychain.query("biometric.123")[kSecAttrAccessGroup as String] as? String, self.privateGroup)
            }
        }
    }
}

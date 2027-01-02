import Foundation
import Testing

/// App Store に出すときに要る、プライバシーの申告。アプリに入っていないと、出すときに止められる
struct PrivacyInfoTests {
    @Test func 申告がアプリに入っていて_UserDefaultsを使う理由がある() throws {
        let url = try #require(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let info = try #require(NSDictionary(contentsOf: url) as? [String: Any])
        let apis = try #require(info["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let defaults = try #require(apis.first { $0["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryUserDefaults" })
        #expect(defaults["NSPrivacyAccessedAPITypeReasons"] as? [String] == ["CA92.1"])
    }
}

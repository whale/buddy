import XCTest
@testable import Buddy

// iPhone "Update ready" (bug 2026-12-19, mirror of the Mac banner): a strictly newer TestFlight
// build shows the banner, an equal or older one never does, and the Update button opens Buddy in TestFlight.
final class AppUpdateTests: XCTestCase {
    private func manifest(_ build: Int, _ version: String = "0.4.46") -> AppUpdate.Manifest {
        AppUpdate.Manifest(build: build, version: version)
    }

    func testNewerBuildShowsEqualOrOlderDoesNot() {
        XCTAssertTrue(AppUpdate.isNewer(manifest(52), thanInstalled: 51))
        XCTAssertFalse(AppUpdate.isNewer(manifest(51), thanInstalled: 51))   // already on it
        XCTAssertFalse(AppUpdate.isNewer(manifest(50), thanInstalled: 51))   // stale copy of the file
        XCTAssertFalse(AppUpdate.isNewer(manifest(52), thanInstalled: nil))  // unknown build: never nag
    }

    func testTestFlightLinkOpensBuddy() {
        XCTAssertEqual(AppUpdate.testFlightURL.absoluteString, "itms-beta://beta.itunes.apple.com/v1/app/6787234894")
        XCTAssertEqual(AppUpdate.manifestURL.absoluteString,
                       "https://github.com/whale/buddy/releases/download/ios-build/ios-latest.json")
    }

    func testManifestDecodesWhatTheReleaseStepWrites() {
        let data = Data(#"{"build":52,"version":"0.4.46"}"#.utf8)
        XCTAssertEqual(AppUpdate.decode(data), manifest(52))
        XCTAssertNil(AppUpdate.decode(Data("<html>Not Found</html>".utf8)))
    }

    func testTitleMirrorsMacCopy() {
        XCTAssertEqual(AppUpdate.title(for: manifest(52, "0.4.46"), installedVersion: "0.4.44"), "Buddy 0.4.46 is ready")
        XCTAssertEqual(AppUpdate.title(for: manifest(52, "0.4.44"), installedVersion: "0.4.44"), "Update ready")
    }

    @MainActor
    func testCheckerShowsOnlyForNewerAndThrottles() async {
        let newer = AppUpdateChecker(minGap: 60)
        await newer.check(now: Date(timeIntervalSince1970: 1000), installedBuild: 51) { _ in Data(#"{"build":52,"version":"0.4.46"}"#.utf8) }
        XCTAssertEqual(newer.available, manifest(52))

        let same = AppUpdateChecker(minGap: 60)
        var fetches = 0
        let file: (URL) async throws -> Data = { _ in fetches += 1; return Data(#"{"build":51,"version":"0.4.44"}"#.utf8) }
        await same.check(now: Date(timeIntervalSince1970: 1000), installedBuild: 51, fetch: file)
        XCTAssertNil(same.available)
        await same.check(now: Date(timeIntervalSince1970: 1030), installedBuild: 51, fetch: file)   // inside the gap
        XCTAssertEqual(fetches, 1)
        await same.check(now: Date(timeIntervalSince1970: 1061), installedBuild: 51, fetch: file)
        XCTAssertEqual(fetches, 2)

        let offline = AppUpdateChecker(minGap: 60)
        await offline.check(now: Date(), installedBuild: 51) { _ in throw URLError(.notConnectedToInternet) }
        XCTAssertNil(offline.available)
    }
}

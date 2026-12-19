import Foundation
import Observation

// MARK: - AppUpdate — "Update ready" on iPhone (mirror of the Mac's update banner)
//
// An iOS app can't update itself; TestFlight does it. So the phone's version of the Mac
// banner is: when TestFlight has a NEWER build than the one running, show the same card,
// and its button opens Buddy in TestFlight. Bug 2026-12-19: "iOS should do something similar."
//
// How the phone learns the newest build WITHOUT any secret in the app: `pnpm ios:beta`
// (scripts/ios-testflight.sh), after App Store Connect confirms the new build, uploads a tiny
// public file `ios-latest.json` — `{"build": 52, "version": "0.4.46"}` — to the `ios-build`
// pre-release on the public GitHub repo. A pre-release is never GitHub's "latest" release, so
// the Mac updater's releases/latest/download/latest.json is untouched.
enum AppUpdate {
    /// Public, no key: the pointer file the iOS release step publishes.
    static let manifestURL = URL(string: "https://github.com/whale/buddy/releases/download/ios-build/ios-latest.json")!
    /// Buddy in the TestFlight app (Apple ID 6787234894, from App Store Connect).
    static let testFlightURL = URL(string: "itms-beta://beta.itunes.apple.com/v1/app/6787234894")!

    /// What `ios-latest.json` holds.
    struct Manifest: Decodable, Equatable {
        let build: Int
        let version: String
    }

    /// The banner shows only for a STRICTLY newer build. Equal or older → nothing (a phone
    /// that already has the build, or a stale CDN copy of the file). Unknown installed build
    /// (no CFBundleVersion number) → nothing, rather than nagging forever.
    static func isNewer(_ manifest: Manifest, thanInstalled installed: Int?) -> Bool {
        guard let installed else { return false }
        return manifest.build > installed
    }

    /// Mirrors the Mac banner's copy: "Buddy <version> is ready". Several TestFlight builds can
    /// share one version (0.4.40 had builds 46–49), and "Buddy 0.4.40 is ready" on 0.4.40 reads
    /// wrong — so when the version doesn't change, fall back to the banner's own default
    /// title, "Update ready".
    static func title(for manifest: Manifest, installedVersion: String?) -> String {
        manifest.version == installedVersion ? "Update ready" : "Buddy \(manifest.version) is ready"
    }

    static func decode(_ data: Data) -> Manifest? {
        try? JSONDecoder().decode(Manifest.self, from: data)
    }

    static var installedBuild: Int? {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String).flatMap(Int.init)
    }
    static var installedVersion: String? {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
    }
}

/// Checks the pointer file on launch and every time Buddy comes to the foreground
/// (throttled), like the Mac's launch / reveal / wake checks. Never blocks anything:
/// a failed check just means no banner this time (and a diag line).
@Observable
@MainActor
final class AppUpdateChecker {
    private(set) var available: AppUpdate.Manifest?
    @ObservationIgnored private var lastCheck: Date = .distantPast
    @ObservationIgnored private var checking = false
    @ObservationIgnored private let minGap: TimeInterval

    init(minGap: TimeInterval = 5 * 60) { self.minGap = minGap }

    func check(now: Date = Date(),
               installedBuild: Int? = AppUpdate.installedBuild,
               fetch: (URL) async throws -> Data = AppUpdateChecker.fetch) async {
        guard available == nil, !checking, now.timeIntervalSince(lastCheck) >= minGap else { return }
        checking = true; lastCheck = now
        defer { checking = false }
        do {
            let data = try await fetch(AppUpdate.manifestURL)
            guard let m = AppUpdate.decode(data) else { BuddyDiag.log("update-check-failed", ["err": "bad manifest"]); return }
            if AppUpdate.isNewer(m, thanInstalled: installedBuild) {
                available = m
                BuddyDiag.log("update-banner-shown", ["build": m.build, "ver": m.version])
            }
        } catch {
            BuddyDiag.log("update-check-failed", ["err": String(String(describing: error).prefix(160))])
        }
    }

    nonisolated static func fetch(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
    }
}

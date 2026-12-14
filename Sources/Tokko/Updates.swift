import Foundation
import Sparkle

/// Auto-update through Sparkle. Only active in the released .app: the bundle must carry the update-signing public key
/// (SUPublicEDKey, added by scripts/build-app.sh from resources/sparkle-public-key.txt). `swift run` and unkeyed builds get nil.
/// The only network use is Sparkle fetching the appcast (SUFeedURL, a GitHub Releases file) and, if you accept, the update.
@MainActor
final class Updates {
    private let controller: SPUStandardUpdaterController

    init?() {
        guard Bundle.main.bundleURL.pathExtension == "app",
              let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String, !key.isEmpty else { return nil }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }

    func checkForUpdates() { controller.checkForUpdates(nil) }
}

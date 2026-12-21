import AppKit
import Foundation
import PomoppiCore
import PomoppiStrings

// The macOS side of the update checker: the real
// URLSession transport UpdateChecker.swift was built against, plus the
// object AppDelegate owns to actually run it — a check ~10s after launch,
// then every 24h for as long as the app keeps running, only while
// `checkForUpdates` is on. No persisted "last checked"/"skipped version"
// state, same reasoning as UpdateChecker.swift itself: `/releases/latest`
// already excludes drafts/prereleases, so there's nothing worth
// remembering across launches.
enum URLSessionUpdateFetch {
    // Matches UpdateChecker.Fetch's shape exactly, so it can be handed
    // straight to `checkForUpdate(currentVersion:fetch:completion:)`.
    static let fetch: UpdateChecker.Fetch = { url, completion in
        var request = URLRequest(url: url)
        request.timeoutInterval = UpdateChecker.requestTimeout
        for (field, value) in UpdateChecker.requestHeaders(appVersion: pomoppiVersion) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        URLSession.shared.dataTask(with: request) { data, _, error in
            if let error {
                completion(.failure(error))
                return
            }
            // A 404 (no releases yet) still arrives here as `data`, not
            // `error` — same "not a real error" contract UpdateChecker.swift
            // documents; parseLatestRelease is what turns that into
            // .noUpdate, not this transport.
            guard let data else {
                completion(.failure(URLError(.badServerResponse)))
                return
            }
            completion(.success(data))
        }.resume()
    }
}

// Owned by AppDelegate, one instance for the process's life. Keeps the
// latest result in memory (published so the tray menu and the settings
// footer can both read it) and owns the 10s/24h scheduling — see `start()`.
final class AppUpdateChecker: ObservableObject {
    @Published private(set) var latestResult: UpdateChecker.CheckResult?
    // The in-app update's progress (SPEC.md §15). Lives here, not on
    // the settings window, so it survives closing and reopening it.
    @Published private(set) var installState: UpdateInstallState = .idle
    // Set by AppDelegate: whether a focus or break is under way, so the
    // Updates row can confirm before an install quits the app mid-session.
    var isSessionActive: () -> Bool = { false }
    // Set by AppDelegate: the launch-time "update available" alert (SPEC.md
    // §15), handed the release tag. Fired at most once per launch, and only
    // by the first background check.
    var onLaunchUpdateAvailable: ((String) -> Void)?
    // Set by AppDelegate: see UpdateInstaller.onInstallerRunningChange.
    var onInstallerRunningChange: ((Bool) -> Void)? {
        get { installer.onInstallerRunningChange }
        set { installer.onInstallerRunningChange = newValue }
    }

    // The Settings banner's Later: hidden for the rest of this launch.
    @Published var bannerDismissed = false

    private let installer = UpdateInstaller()

    private let currentVersion: String
    private let fetch: UpdateChecker.Fetch
    private var initialTimer: Timer?
    private var recurringTimer: Timer?
    private var launchAlertOffered = false

    init(currentVersion: String = pomoppiVersion, fetch: @escaping UpdateChecker.Fetch = URLSessionUpdateFetch.fetch) {
        self.currentVersion = currentVersion
        self.fetch = fetch
        installer.onStateChange = { [weak self] in self?.installState = $0 }
        UpdateInstaller.pruneCache(currentVersion: currentVersion)
    }

    // The installer of the update currently on offer; nil when there's none.
    var availableAsset: ReleaseAsset? {
        guard case .updateAvailable(_, _, let asset) = latestResult else { return nil }
        return asset
    }

    func startUpdate() {
        guard !installState.isBusy || installState == .installerOpened, let asset = availableAsset else { return }
        installer.start(asset)
    }

    // startUpdate for a click in Settings. Installing quits Pomoppi (the
    // pkg's postinstall relaunches it), and a phase cut short is never
    // logged, so a running session asks first.
    func requestUpdate() {
        if isSessionActive() {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = L.t("updates.sessionActive.title")
            alert.informativeText = L.t("updates.sessionActive.message")
            alert.addButton(withTitle: L.t("updates.sessionActive.updateNow"))
            alert.addButton(withTitle: L.t("common.cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        startUpdate()
    }

    func cancelUpdate() {
        installer.cancel()
    }

    func reopenInstaller() {
        installer.reopenInstaller()
    }

    // ~10s after launch, then every 24h thereafter for as long as the app
    // keeps running. Idempotent: a second call tears down and reschedules
    // rather than stacking timers, so AppDelegate can call this again every
    // time `checkForUpdates` flips back on without double-checking.
    func start() {
        stop()
        initialTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
            self?.runBackgroundCheck(offersLaunchAlert: true)
            self?.scheduleRecurring()
        }
    }

    func stop() {
        initialTimer?.invalidate()
        initialTimer = nil
        recurringTimer?.invalidate()
        recurringTimer = nil
    }

    private func scheduleRecurring() {
        recurringTimer = Timer.scheduledTimer(withTimeInterval: 24 * 60 * 60, repeats: true) { [weak self] _ in
            self?.runBackgroundCheck()
        }
    }

    // The silent path: a failed fetch changes nothing, so an update already on
    // offer doesn't vanish because a later check ran offline. Only the first
    // check after launch may raise the alert, never a 24h recheck.
    private func runBackgroundCheck(offersLaunchAlert: Bool = false) {
        fetch(UpdateChecker.latestReleaseAPIURL) { [weak self] fetchResult in
            guard let self, case .success = fetchResult else { return }
            self.finishBackgroundCheck(fetchResult, offersLaunchAlert: offersLaunchAlert)
        }
    }

    private func finishBackgroundCheck(_ fetchResult: Result<Data, Error>, offersLaunchAlert: Bool) {
        UpdateChecker.checkForUpdate(currentVersion: currentVersion, fetch: { _, replay in replay(fetchResult) }) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.latestResult = result
                guard offersLaunchAlert, !self.launchAlertOffered, !self.installState.isBusy,
                      case .updateAvailable(let tag, _, _) = result else { return }
                self.launchAlertOffered = true
                self.onLaunchUpdateAvailable?(tag)
            }
        }
    }

    // The settings footer's manual "Check for updates" button. Unlike the
    // background path, a genuine fetch failure here is worth surfacing
    // ("Couldn't check — try again"), so this fetches once itself and only
    // then replays that same result through checkForUpdate (reusing its
    // parse/compare logic verbatim rather than re-deriving it) — a real
    // transport failure short-circuits to .failure before that replay ever
    // happens. An unparseable-but-successfully-fetched response (the same
    // "not a real error" case UpdateChecker.swift documents for a 404) still
    // resolves to .noUpdate, same as the background path.
    func checkExplicitly(completion: @escaping (Result<UpdateChecker.CheckResult, Error>) -> Void) {
        fetch(UpdateChecker.latestReleaseAPIURL) { [weak self] fetchResult in
            guard let self else { return }
            if case .failure(let error) = fetchResult {
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }
            UpdateChecker.checkForUpdate(currentVersion: self.currentVersion, fetch: { _, replay in replay(fetchResult) }) { [weak self] result in
                DispatchQueue.main.async {
                    self?.latestResult = result
                    completion(.success(result))
                }
            }
        }
    }
}

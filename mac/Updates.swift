import AppKit

@MainActor
final class Updates {
    private unowned let app: Application
    private let defaults: UserDefaults
    private let current: String
    private let enabledKey = "AutomaticUpdateChecks"
    private let nextKey = "NextUpdateCheck"
    private var timer: Timer?
    private var checking = false
    private var pending: WinvelaRelease?
    private var staged: StagedUpdate?
    private var download: Task<Void, Never>?
    private var presenting = false

    init(app: Application) {
        self.app = app
        #if PREVIEW
        current = "0.22.0"
        defaults = UserDefaults(suiteName: WindowMemory.suite)!
        #else
        current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        defaults = .standard
        #endif
    }

    var automatic: Bool {
        get { defaults.object(forKey: enabledKey) as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: enabledKey)
            if !newValue { pending = nil }
        }
    }
    var menuTitle: String {
        if checking { return L("updateChecking") }
        if download != nil { return L("updateDownloading") }
        if let staged { return L("updateReady", staged.release.version) }
        return L("updateCheck")
    }
    var canCheck: Bool { !checking && !presenting && download == nil }

    func start() {
        // Revisit a deferred offer when the user returns to Connections.
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        timer?.tolerance = 10
        tick()
    }
    func tick() {
        guard automatic, canCheck, staged == nil, !app.terminating else { return }
        if let release = pending {
            guard NSApp.isActive, app.win.isKeyWindow, app.win.attachedSheet == nil,
                  app.m.sessions.isEmpty, app.m.active == nil, app.m.review == nil,
                  !app.m.dirty, !app.m.importing else { return }
            pending = nil
            offer(release, in: app.win)
        } else if (defaults.object(forKey: nextKey) as? Date ?? .distantPast) <= Date() {
            check(manual: false)
        }
    }
    func check(manual: Bool) {
        guard canCheck, !app.terminating else { return }
        if let staged { showReady(staged); return }
        checking = true
        Task {
            do {
                let result = try await WinvelaRelease.latest(current: current)
                checking = false
                guard !app.terminating else { return }
                defaults.set(Date().addingTimeInterval(86400), forKey: nextKey)
                pending = nil
                if manual {
                    if let result { offer(result, in: parent) }
                    else { message(L("updateCurrent", current)) }
                } else if automatic, let result {
                    pending = result
                    tick()
                }
            } catch {
                checking = false
                defaults.set(Date().addingTimeInterval(3600), forKey: nextKey)
                if manual && !app.terminating { message(L("updateCheckFailed"), error: true) }
            }
        }
    }
    private var parent: NSWindow { app.inputWindow ?? app.win }
    private func message(_ text: String, error: Bool = false) {
        let alert = NSAlert()
        alert.alertStyle = error ? .warning : .informational
        alert.messageText = text
        alert.addButton(withTitle: "OK")
        presenting = true
        alert.beginSheetModal(for: parent) { [weak self] _ in self?.presenting = false }
    }

    func offerAlert(_ release: WinvelaRelease) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = L("updateAvailable", release.version)
        alert.informativeText = L("updateOffer", current)
        // A Return key already in flight must not accept a background offer.
        alert.addButton(withTitle: L("updateInstall")).keyEquivalent = ""
        alert.addButton(withTitle: L("updateLater")).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: L("updateNotes"))
        return alert
    }
    private func offer(_ release: WinvelaRelease, in window: NSWindow) {
        let alert = offerAlert(release)
        presenting = true
        alert.beginSheetModal(for: window) { [weak self] action in
            guard let self else { return }
            self.presenting = false
            switch action {
            case .alertFirstButtonReturn: self.prepare(release, in: window)
            case .alertThirdButtonReturn:
                NSWorkspace.shared.open(release.page)
                self.offer(release, in: window)
            default: break
            }
        }
    }

    private func prepare(_ release: WinvelaRelease, in window: NSWindow) {
        let alert = NSAlert()
        alert.messageText = L("updateDownloading")
        alert.informativeText = "Winvela " + release.version
        let progress = NSProgressIndicator(frame: NSRect(x: 0, y: 0, width: 265, height: 14))
        progress.isIndeterminate = true
        progress.startAnimation(nil)
        alert.accessoryView = progress
        alert.addButton(withTitle: L("cancel")).keyEquivalent = "\u{1b}"
        alert.beginSheetModal(for: window) { [weak self] action in
            if action == .alertFirstButtonReturn { self?.download?.cancel() }
        }
        download = Task {
            let update = try? await StagedUpdate.prepare(release, for: Bundle.main.bundleURL, current: current)
            if alert.window.sheetParent === window { window.endSheet(alert.window, returnCode: .stop) }
            download = nil
            guard !Task.isCancelled, !app.terminating else { return }
            guard let update else { message(L("updateFailed"), error: true); return }
            staged = update
            showReady(update)
        }
    }
    private func showReady(_ update: StagedUpdate) {
        let alert = NSAlert()
        alert.messageText = L("updateReady", update.release.version)
        alert.informativeText = L("updateOnQuit")
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: L("updateCancel"))
        presenting = true
        alert.beginSheetModal(for: parent) { [weak self] action in
            self?.presenting = false
            if action == .alertSecondButtonReturn { self?.staged = nil }
        }
    }
    func onQuit() {
        timer?.invalidate()
        download?.cancel()
        guard let staged else { return }
        do { try staged.install() }
        catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L("updateFailed")
            alert.runModal()
        }
        self.staged = nil
    }
}

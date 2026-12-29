import SwiftUI
import UIKit
import BinisoftKit

/// Device-only defaults of the test notes.
enum FeedbackKeys {
    /// The floating button is shown (set in Einstellungen → Hilfe; default: on in TestFlight builds).
    static let button = "serena.feedback.button"
    /// The button's height on the screen edge, 0 (top) … 1 (bottom), where it was last dragged.
    static let position = "serena.feedback.position"
}

/// The ways into the test notes: a small button floating over every screen – sheets included – and the row in
/// Einstellungen → Hilfe. Both exist only in TestFlight (and development) builds and never in demo launches (the
/// CI screenshots). A tap first takes a picture of the screen beneath, then opens the notes.
///
/// The button and the notes live in their own window above the app (`FeedbackButtonWindow`), so the app's own
/// sheets – the morning check-in, a notification's night – are never blocked by the notes or dismiss them: they
/// open beneath and are there when the notes close. The window passes every touch outside its button and the open
/// notes through to the app, takes the status bar from the app (`FeedbackButtonController`) and follows Serena's
/// Hell/Dunkel setting.
@MainActor
@Observable
final class FeedbackCenter {
    static let shared = FeedbackCenter()

    let store = FeedbackStore()
    /// „An Claude senden“.
    let sender = FeedbackSender()
    private(set) var showsButton: Bool
    /// The notes are on screen.
    private(set) var isOpen = false
    /// Where the person is ("Nächte · night"), set by the app's root view.
    @ObservationIgnored var screen: () -> String = { "" }
    @ObservationIgnored private var window: FeedbackButtonWindow?
    @ObservationIgnored private var controller: FeedbackButtonController?
    @ObservationIgnored private var observing = false

    private init() {
        showsButton = UserDefaults.standard.object(forKey: FeedbackKeys.button) as? Bool ?? Self.isTestBuild
    }

    /// TestFlight and development builds carry a sandbox receipt; App Store builds don't.
    static var isTestBuild: Bool {
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
    }

    /// The notes may be offered at all: a test build that isn't a demo launch.
    static var isAvailable: Bool { isTestBuild && !LaunchOptions.current.isDemo }

    func setShowsButton(_ on: Bool) {
        showsButton = on
        UserDefaults.standard.set(on, forKey: FeedbackKeys.button)
        updateButton()
    }

    /// Puts the button up once the app's window exists (the root view's task); safe to call again. It follows the
    /// active scene (iPad windows) and the appearance setting from then on.
    func install() {
        if !observing {
            observing = true
            let center = NotificationCenter.default
            center.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { FeedbackCenter.shared.updateButton() }
            }
            center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { FeedbackCenter.shared.applyAppearance() }
            }
        }
        updateButton()
    }

    /// Opens the notes over everything. With `screenshot` the screen's picture is the new note's first attachment
    /// and the screen's name is noted.
    func open(screenshot: Bool) {
        guard !isOpen, !LaunchOptions.current.isDemo, let scene = Self.scene,
              let main = Self.mainWindow(in: scene) else { return }
        let picture = screenshot ? Self.picture(of: main) : nil
        let (window, controller) = buttonWindow(in: scene)
        let host = FeedbackHostController(rootView: FeedbackView(store: store, screen: screenshot ? screen() : "",
                                                                  firstPicture: picture) {
            FeedbackCenter.shared.close()
        })
        host.modalPresentationStyle = .pageSheet
        host.onGone = { FeedbackCenter.shared.closed() }
        isOpen = true
        applyAppearance()
        controller.button.isHidden = true
        window.allowsKey = true
        window.isHidden = false
        window.makeKey()
        controller.present(host, animated: true)
        AppLog.info("Test notes opened", category: "feedback")
    }

    func close() {
        guard let presented = controller?.presentedViewController else { return closed() }
        presented.dismiss(animated: true)
    }

    /// The notes are gone, however they were closed (Fertig, swiped down): the app's window takes the keyboard
    /// back and the button returns.
    private func closed() {
        guard isOpen else { return }
        isOpen = false
        window?.allowsKey = false
        if let scene = Self.scene, let main = Self.mainWindow(in: scene) { main.makeKey() }
        updateButton()
    }

    // MARK: The window

    private func updateButton() {
        guard !isOpen else { return }
        guard showsButton, Self.isAvailable, let scene = Self.scene else {
            window?.isHidden = true
            return
        }
        let (window, controller) = buttonWindow(in: scene)
        applyAppearance()
        controller.button.isHidden = false
        window.isHidden = false
        controller.setNeedsStatusBarAppearanceUpdate()
    }

    /// The window, made once and moved to `scene` when the app is in another window now (iPad).
    private func buttonWindow(in scene: UIWindowScene) -> (FeedbackButtonWindow, FeedbackButtonController) {
        if let window, let controller {
            if window.windowScene !== scene { window.windowScene = scene }
            return (window, controller)
        }
        let window = FeedbackButtonWindow(windowScene: scene)
        let controller = FeedbackButtonController()
        controller.onTap = { FeedbackCenter.shared.open(screenshot: true) }
        window.rootViewController = controller
        window.windowLevel = .normal + 1
        window.backgroundColor = .clear
        self.window = window
        self.controller = controller
        return (window, controller)
    }

    /// Serena's Hell/Dunkel/System setting, as the app's windows have it.
    private func applyAppearance() {
        guard let window else { return }
        let raw = UserDefaults.standard.string(forKey: Appearance.storageKey) ?? Appearance.system.rawValue
        let style: UIUserInterfaceStyle = switch Appearance(rawValue: raw) ?? .system {
        case .light: .light
        case .dark: .dark
        case .system: .unspecified
        }
        if window.overrideUserInterfaceStyle != style { window.overrideUserInterfaceStyle = style }
    }

    // MARK: Windows

    private static var scene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }

    /// The app's own window (not the button's).
    static func mainWindow(in scene: UIWindowScene) -> UIWindow? {
        let windows = scene.windows.filter { !($0 is FeedbackButtonWindow) && !$0.isHidden }
        return windows.first { $0.isKeyWindow } ?? windows.first
    }

    /// The app's controller that decides the status bar: its root, or the last full-screen cover above it (the
    /// guide player hides the status bar).
    static func statusBarController() -> UIViewController? {
        guard let scene, let main = mainWindow(in: scene) else { return nil }
        var source = main.rootViewController
        var next = source?.presentedViewController
        while let current = next, !current.isBeingDismissed {
            if current.modalPresentationCapturesStatusBarAppearance
                || current.modalPresentationStyle == .fullScreen || current.modalPresentationStyle == .overFullScreen {
                source = current
            }
            next = current.presentedViewController
        }
        return source
    }

    /// What the window shows right now, sheets included, without the button (it lives in its own window). At
    /// most twice the points in pixels, in the standard colour range: sharp enough, small enough for a PDF.
    private static func picture(of window: UIWindow) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(2, max(1, window.traitCollection.displayScale))
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
    }
}

/// The notes' sheet; tells the center when it is gone, however it was closed.
final class FeedbackHostController: UIHostingController<FeedbackView> {
    var onGone: (() -> Void)?

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil else { return }
        let gone = onGone
        onGone = nil
        gone?()
    }
}

/// A window above the app that only takes touches on its button and on the open notes; everything else goes to
/// the app beneath. It takes the keyboard only while the notes are open.
final class FeedbackButtonWindow: UIWindow {
    var allowsKey = false

    override var canBecomeKey: Bool { allowsKey }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self || hit === rootViewController?.view ? nil : hit
    }
}

/// The floating button on the trailing edge; drag it up or down, it stays where it was left. As the root of the
/// top window it would set the status bar, so it hands that question to the app's own controller.
final class FeedbackButtonController: UIViewController {
    var onTap: (() -> Void)?
    let button = UIButton(type: .system)
    private var position: CGFloat = 0.6
    private let side: CGFloat = 44

    override func loadView() {
        view = UIView()
        view.backgroundColor = .clear
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if let stored = UserDefaults.standard.object(forKey: FeedbackKeys.position) as? Double {
            position = CGFloat(min(1, max(0, stored)))
        }
        var configuration = UIButton.Configuration.filled()
        configuration.image = UIImage(systemName: "text.bubble.fill")
        configuration.cornerStyle = .capsule
        configuration.baseBackgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.92)
        configuration.baseForegroundColor = UIColor.tintColor
        button.configuration = configuration
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.18
        button.layer.shadowRadius = 6
        button.layer.shadowOffset = CGSize(width: 0, height: 2)
        button.accessibilityLabel = "Test-Notiz"
        button.accessibilityHint = "Macht ein Bildschirmfoto und öffnet deine Test-Notizen."
        button.addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .primaryActionTriggered)
        button.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag(_:))))
        view.addSubview(button)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        place()
    }

    // MARK: Status bar: the app's

    override var prefersStatusBarHidden: Bool {
        Self.follow(FeedbackCenter.statusBarController(), \.childForStatusBarHidden)?.prefersStatusBarHidden ?? false
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        Self.follow(FeedbackCenter.statusBarController(), \.childForStatusBarStyle)?.preferredStatusBarStyle ?? .default
    }

    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }

    /// The controller that answers in the end: `controller`, or the child it hands the question to, and so on.
    private static func follow(_ controller: UIViewController?,
                               _ child: (UIViewController) -> UIViewController?) -> UIViewController? {
        var current = controller
        for _ in 0..<16 {
            guard let now = current, let next = child(now), next !== now else { break }
            current = next
        }
        return current
    }

    // MARK: Position

    /// The range the button may move in: below the status bar, above the tab bar and its accessory.
    private var track: (top: CGFloat, bottom: CGFloat) {
        let insets = view.safeAreaInsets
        return (insets.top + 8, max(insets.top + 8, view.bounds.height - insets.bottom - side - 120))
    }

    private func place() {
        let track = track
        let y = track.top + (track.bottom - track.top) * position
        button.frame = CGRect(x: view.bounds.width - view.safeAreaInsets.right - side - 6, y: y,
                              width: side, height: side)
    }

    @objc private func drag(_ pan: UIPanGestureRecognizer) {
        let track = track
        guard track.bottom > track.top else { return }
        let y = pan.location(in: view).y - side / 2
        position = min(1, max(0, (y - track.top) / (track.bottom - track.top)))
        place()
        if pan.state == .ended {
            UserDefaults.standard.set(Double(position), forKey: FeedbackKeys.position)
        }
    }
}

extension AppModel {
    /// The tab and the sheet open on it, for a test note ("Nächte · night"). Only names, never content.
    var feedbackScreen: String {
        let tabName = switch tab {
        case .tonight: "Heute"
        case .sleep: "Nächte"
        case .library: "Routine"
        case .alarms: "Wecker"
        }
        guard let sheet else { return tabName }
        let name = Mirror(reflecting: sheet).children.first?.label ?? String(describing: sheet)
        return "\(tabName) · \(name)"
    }
}

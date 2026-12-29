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
/// Einstellungen → Hilfe. The button is on by default only in TestFlight builds and never shows in demo launches
/// (the CI screenshots). A tap first takes a picture of the screen beneath it, then opens the notes on top of
/// whatever is open, so a note can say exactly where something felt off.
@MainActor
@Observable
final class FeedbackCenter {
    static let shared = FeedbackCenter()

    let store = FeedbackStore()
    private(set) var showsButton: Bool
    /// Where the person is ("Nächte · night"), set by the app's root view.
    @ObservationIgnored var screen: () -> String = { "" }
    @ObservationIgnored private var window: FeedbackButtonWindow?
    @ObservationIgnored private weak var presented: UIViewController?
    @ObservationIgnored private let dismissWatcher = FeedbackDismissWatcher()

    private init() {
        showsButton = UserDefaults.standard.object(forKey: FeedbackKeys.button) as? Bool ?? Self.isTestBuild
    }

    /// TestFlight (and development) builds carry a sandbox receipt; App Store builds don't.
    static var isTestBuild: Bool {
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
    }

    func setShowsButton(_ on: Bool) {
        showsButton = on
        UserDefaults.standard.set(on, forKey: FeedbackKeys.button)
        updateButton()
    }

    /// Puts the button up once the app's window exists (the root view's task); safe to call again.
    func install() {
        updateButton()
    }

    /// Opens the notes over the screen in front. With `screenshot` the screen's picture is the new note's
    /// first attachment and its name is noted.
    func open(screenshot: Bool) {
        guard presented == nil, let scene = Self.scene, let main = Self.mainWindow(in: scene),
              let top = Self.topController(main.rootViewController) else { return }
        let picture = screenshot ? Self.picture(of: main) : nil
        let view = FeedbackView(store: store, screen: screenshot ? screen() : "", firstPicture: picture) {
            FeedbackCenter.shared.close()
        }
        let host = UIHostingController(rootView: view)
        host.modalPresentationStyle = .pageSheet
        host.presentationController?.delegate = dismissWatcher
        dismissWatcher.onDismiss = { [weak self] in self?.closed() }
        presented = host
        updateButton()
        top.present(host, animated: true)
    }

    func close() {
        guard let presented else { return closed() }
        presented.dismiss(animated: true) { [weak self] in self?.closed() }
    }

    private func closed() {
        presented = nil
        updateButton()
    }

    // MARK: The button

    private func updateButton() {
        let wanted = showsButton && !LaunchOptions.current.isDemo && presented == nil
        if wanted, window == nil, let scene = Self.scene {
            let window = FeedbackButtonWindow(windowScene: scene)
            let controller = FeedbackButtonController()
            controller.onTap = { FeedbackCenter.shared.open(screenshot: true) }
            window.rootViewController = controller
            window.windowLevel = .normal + 1
            window.backgroundColor = .clear
            self.window = window
        }
        window?.isHidden = !wanted
    }

    // MARK: Windows

    private static var scene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }

    /// The app's own window (not the button's).
    private static func mainWindow(in scene: UIWindowScene) -> UIWindow? {
        let windows = scene.windows.filter { !($0 is FeedbackButtonWindow) && !$0.isHidden }
        return windows.first { $0.isKeyWindow } ?? windows.first
    }

    /// The controller in front: the root's presented sheets followed to the last one.
    private static func topController(_ root: UIViewController?) -> UIViewController? {
        var top = root
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    /// What the window shows right now, sheets included, without the button (it lives in its own window).
    private static func picture(of window: UIWindow) -> UIImage {
        UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
    }
}

/// Clears the open sheet when it is swiped away.
@MainActor
final class FeedbackDismissWatcher: NSObject, UIAdaptivePresentationControllerDelegate {
    var onDismiss: (() -> Void)?

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        onDismiss?()
    }
}

/// A window above the app that only takes touches on its button; everything else goes to the app beneath.
final class FeedbackButtonWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === rootViewController?.view ? nil : hit
    }
}

/// The floating button on the trailing edge; drag it up or down, it stays where it was left.
final class FeedbackButtonController: UIViewController {
    var onTap: (() -> Void)?
    private let button = UIButton(type: .system)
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

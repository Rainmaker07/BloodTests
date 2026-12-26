import SwiftUI
import UIKit

/// Shows something above everything else in the app, also while a sheet is open.
/// It stays below the lock, which has a window of its own.
@MainActor
enum TopWindow {
    private static var windows: [UIWindow] = []

    static func alert(_ title: String, _ message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        guard let window = open() else { return }
        alert.addAction(UIAlertAction(title: "OK", style: .cancel) { _ in close(window) })
        window.rootViewController?.present(alert, animated: true)
    }

    static func sheet(_ content: some View) {
        guard let window = open() else { return }
        let controller = SheetController(rootView: AnyView(content.tint(.brand)))
        controller.onClose = { close(window) }
        window.rootViewController?.present(controller, animated: true)
    }

    private static func open() -> UIWindow? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return nil }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        window.rootViewController = UIViewController()
        window.rootViewController?.view.backgroundColor = .clear
        window.isHidden = false
        windows.append(window)
        return window
    }

    private static func close(_ window: UIWindow) {
        window.isHidden = true
        windows.removeAll { $0 === window }
    }

    private final class SheetController: UIHostingController<AnyView> {
        var onClose: (() -> Void)?

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            if isBeingDismissed { onClose?() }
        }
    }
}

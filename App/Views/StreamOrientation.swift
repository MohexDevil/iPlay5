import SwiftUI
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
	func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
		UIDevice.current.beginGeneratingDeviceOrientationNotifications()
		return true
	}

	func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
		StreamOrientation.Controller.supportedOrientations(for: window)
	}
}

/// Owns the orientation request for the window presenting the stream.
struct StreamOrientation: UIViewControllerRepresentable {
	let playable: Bool
	let active: Bool
	let connected: Bool

	func makeUIViewController(context: Context) -> Controller { Controller() }

	func updateUIViewController(_ controller: Controller, context: Context) {
		controller.update(playable: playable, active: active, connected: connected)
	}

	static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
		controller.finish()
	}

	final class Controller: UIViewController {
		private static weak var owner: Controller?
		private weak var streamWindow: UIWindow?
		private var originalOrientation: UIInterfaceOrientation = .unknown
		private var appeared = false
		private var playable = false
		private var active = false
		private var connected = false

		static var currentScene: UIWindowScene? { owner?.streamWindow?.windowScene }

		static func supportedOrientations(for window: UIWindow?) -> UIInterfaceOrientationMask {
			if let window, owner?.streamWindow === window, canRotateWindow(window) { return .landscape }
			return UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
		}

		private static func canRotateWindow(_ window: UIWindow) -> Bool {
			guard let scene = window.windowScene else { return false }
			guard window.traitCollection.userInterfaceIdiom == .pad else { return true }
			// Split View and Stage Manager share the display with other windows.
			let windowSize = window.bounds.size
			let screenSize = scene.screen.bounds.size
			return abs(min(windowSize.width, windowSize.height) - min(screenSize.width, screenSize.height)) <= 1
				&& abs(max(windowSize.width, windowSize.height) - max(screenSize.width, screenSize.height)) <= 1
		}

		func update(playable: Bool, active: Bool, connected: Bool) {
			let retry = (active && !self.active) || (connected && !self.connected)
			self.playable = playable
			self.active = active
			self.connected = connected
			apply(retry: retry)
		}

		override func viewDidAppear(_ animated: Bool) {
			super.viewDidAppear(animated)
			appeared = true
			apply(retry: true)
		}

		override func viewDidLayoutSubviews() {
			super.viewDidLayoutSubviews()
			apply(retry: false)
		}

		private func apply(retry: Bool) {
			guard appeared, let window = viewIfLoaded?.window, let scene = window.windowScene else { return }
			guard playable, Self.canRotateWindow(window) else {
				releaseWindow(restore: false)
				return
			}
			guard active, scene.activationState == .foregroundActive else { return }
			if streamWindow !== window || Self.owner !== self {
				streamWindow = window
				originalOrientation = scene.interfaceOrientation
				Self.owner = self
				invalidateOrientations(in: window)
			} else if !retry { return }

			guard !scene.interfaceOrientation.isLandscape else { return }
			scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape)) { error in
				log.notice("Stream landscape request declined (UIKit code \((error as NSError).code, privacy: .public))")
			}
		}

		func finish() {
			appeared = false
			releaseWindow(restore: true)
		}

		private func releaseWindow(restore: Bool) {
			guard Self.owner === self, let window = streamWindow else { return }
			let original = originalOrientation
			Self.owner = nil
			streamWindow = nil
			originalOrientation = .unknown
			invalidateOrientations(in: window)
			guard restore, original != .unknown, Self.canRotateWindow(window),
				let scene = window.windowScene, scene.activationState == .foregroundActive else { return }
			let mask = UIInterfaceOrientationMask(rawValue: 1 << original.rawValue)
			scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { error in
				log.notice("Menu orientation restore declined (UIKit code \((error as NSError).code, privacy: .public))")
			}
		}

		private func invalidateOrientations(in window: UIWindow) {
			var controller = window.rootViewController
			while let current = controller {
				current.setNeedsUpdateOfSupportedInterfaceOrientations()
				controller = current.presentedViewController
			}
		}
	}
}

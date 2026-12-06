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

/// The video surface and touch controls share the same coordinates, including when
/// iPadOS keeps a full-screen window upright after declining a geometry request.
struct LandscapeStream<Content: View>: View {
	let size: CGSize
	let playable: Bool
	let active: Bool
	let connected: Bool
	let orientationChanged: () -> Void
	let content: Content
	@State private var turn: StreamOrientation.Turn?

	init(size: CGSize, playable: Bool, active: Bool, connected: Bool,
		orientationChanged: @escaping () -> Void = {}, @ViewBuilder content: () -> Content) {
		self.size = size
		self.playable = playable
		self.active = active
		self.connected = connected
		self.orientationChanged = orientationChanged
		self.content = content()
	}

	var body: some View {
		let rotation = size.height > size.width ? turn : nil
		content
			.frame(width: rotation == nil ? nil : size.height, height: rotation == nil ? nil : size.width)
			.rotationEffect(.degrees(rotation?.degrees ?? 0))
			.frame(width: rotation == nil ? nil : size.width, height: rotation == nil ? nil : size.height)
			.background {
				StreamOrientation(playable: playable, active: active, connected: connected) { newTurn in
					turn = newTurn
					orientationChanged()
				}
				.allowsHitTesting(false)
				.accessibilityHidden(true)
			}
	}
}

/// Owns the orientation request for the window presenting the stream.
struct StreamOrientation: UIViewControllerRepresentable {
	struct Turn: Equatable {
		let orientation: UIInterfaceOrientation
		let degrees: Double
	}

	let playable: Bool
	let active: Bool
	let connected: Bool
	let onTurn: (Turn?) -> Void

	func makeUIViewController(context: Context) -> Controller { Controller() }

	func updateUIViewController(_ controller: Controller, context: Context) {
		controller.onTurn = onTurn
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
		private var landscapeDeclined = false
		private var turn: Turn?
		var onTurn: ((Turn?) -> Void)?

		static var playerOrientation: UIInterfaceOrientation? {
			owner?.turn?.orientation ?? owner?.streamWindow?.windowScene?.interfaceOrientation
		}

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

		override func viewDidLoad() {
			super.viewDidLoad()
			NotificationCenter.default.addObserver(self, selector: #selector(deviceTurned),
				name: UIDevice.orientationDidChangeNotification, object: nil)
		}

		@objc private func deviceTurned() {
			guard landscapeDeclined, let window = streamWindow else { return }
			updatePlayerTurn(in: window)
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
			let acquiring = streamWindow !== window || Self.owner !== self
			if acquiring {
				streamWindow = window
				originalOrientation = scene.interfaceOrientation
				Self.owner = self
				invalidateOrientations(in: window)
			}

			updatePlayerTurn(in: window)
			guard acquiring || retry else { return }
			guard !scene.interfaceOrientation.isLandscape else { return }
			scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape)) { [weak self, weak window] error in
				log.notice("Stream landscape request declined (UIKit code \((error as NSError).code, privacy: .public))")
				guard let self, let window, Self.owner === self, self.streamWindow === window,
					self.appeared, self.playable, self.active, Self.canRotateWindow(window),
					window.traitCollection.userInterfaceIdiom == .pad else { return }
				self.landscapeDeclined = true
				self.updatePlayerTurn(in: window)
			}
		}

		private func updatePlayerTurn(in window: UIWindow) {
			guard landscapeDeclined, Self.canRotateWindow(window),
				window.bounds.height > window.bounds.width,
				let scene = window.windowScene, scene.interfaceOrientation.isPortrait else {
				setTurn(nil)
				return
			}
			let orientation: UIInterfaceOrientation
			switch UIDevice.current.orientation {
			case .landscapeLeft: orientation = .landscapeRight
			case .landscapeRight: orientation = .landscapeLeft
			default: orientation = turn?.orientation ?? .landscapeRight
			}
			let clockwise = (orientation == .landscapeRight) == (scene.interfaceOrientation == .portrait)
			setTurn(Turn(orientation: orientation, degrees: clockwise ? 90 : -90))
		}

		private func setTurn(_ newTurn: Turn?) {
			guard turn != newTurn else { return }
			turn = newTurn
			// UIKit also calls us during SwiftUI layout. Publish once that pass has ended.
			DispatchQueue.main.async { [weak self] in
				guard let self, self.appeared, self.turn == newTurn else { return }
				self.onTurn?(newTurn)
			}
		}

		func finish() {
			appeared = false
			onTurn = nil
			releaseWindow(restore: true)
		}

		private func releaseWindow(restore: Bool) {
			landscapeDeclined = false
			setTurn(nil)
			guard Self.owner === self, let window = streamWindow else { return }
			let original = originalOrientation
			Self.owner = nil
			streamWindow = nil
			originalOrientation = .unknown
			invalidateOrientations(in: window)
			guard restore, original != .unknown, Self.canRotateWindow(window),
				let scene = window.windowScene, scene.activationState == .foregroundActive,
				scene.interfaceOrientation != original else { return }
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

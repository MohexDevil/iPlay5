import SwiftUI

let log = AppLog(subsystem: "iPlay5.orientation-tests", category: "rotation")

@main
struct OrientationTestHost: App {
	@UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
	@State private var open = false
	@State private var connected = false

	var body: some Scene {
		WindowGroup {
			GeometryReader { geometry in
				VStack {
					Text(geometry.size.width < geometry.size.height ? "Menu portrait" : "Menu landscape")
					Button("Open stream") {
						connected = false
						open = true
					}
				}
				.fullScreenCover(isPresented: $open) {
					GeometryReader { window in
						LandscapeStream(size: window.size, playable: true, active: true, connected: connected) {
							GeometryReader { stream in
								VStack {
									Text(stream.size.width > stream.size.height ? "Stream landscape" : "Stream portrait")
									Button(connected ? "Simulate disconnect" : "Simulate connection") { connected.toggle() }
									Button("Close stream") { open = false }
								}
								.frame(maxWidth: .infinity, maxHeight: .infinity)
							}
						}
					}
				}
			}
		}
	}
}

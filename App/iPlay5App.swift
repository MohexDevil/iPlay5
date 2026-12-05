import ChiakiKit
import SwiftUI
import os

let logSubsystem = Bundle.main.bundleIdentifier ?? "iplay5"
let log = AppLog(subsystem: logSubsystem, category: "app")
let chiakiLog = AppLog(subsystem: logSubsystem, category: "chiaki")

@main
struct iPlay5App: App {
	@UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
	@State private var consoles = ConsoleStore()
	@State private var settings = SettingsStore()
	@State private var bitrateMemory = BitrateMemory()

	init() {
		ChiakiLib.initialise()
	}

	var body: some Scene {
		WindowGroup {
			ConsoleListView()
				.environment(consoles)
				.environment(settings)
				.environment(bitrateMemory)
				.preferredColorScheme(.dark)
				.background {
					// Recognize the inner display when the device unfolds.
					GeometryReader { geo in
						Color.clear
							.onAppear { DeviceLayout.noteWindowSize(geo.size) }
							.onChange(of: geo.size) { _, size in DeviceLayout.noteWindowSize(size) }
					}
					.ignoresSafeArea()
				}
		}
	}
}

enum ChiakiLib {
	private static let once: Void = {
		ck_set_log_callback({ _, level, message in
			guard let message else { return }
			let text = String(cString: message)
			if level & 1 != 0 {
				chiakiLog.error("\(text, privacy: .public)")
			} else {
				chiakiLog.info("\(text, privacy: .public)")
			}
		}, nil)
		let err = ck_lib_init()
		if err != 0 {
			log.error("chiaki lib init failed: \(err)")
		}
	}()

	static func initialise() {
		_ = once
	}
}

import Foundation

let log = AppLog(subsystem: "iPlay5.settings-tests", category: "settings")
let decoder = JSONDecoder()

let saved = Data(#"{"upscaling":"metalFX4K","hdr":true,"frameGeneration":true,"bitrateMbps":200}"#.utf8)
let previous = try decoder.decode(StreamSettings.self, from: saved)
precondition(previous.aiDetail == .off)
precondition(previous.upscaling == .metalFX4K && previous.frameGeneration && previous.hdr)
precondition(previous.bitrateMbps == 200)

let newer = Data(#"{"aiDetail":"unknown","bitrateMbps":72}"#.utf8)
let fallback = try decoder.decode(StreamSettings.self, from: newer)
precondition(fallback.aiDetail == .off && fallback.bitrateMbps == 72)

precondition(AIDetailMode.allCases.map(\.strength) == [0, 0.65, 1])
for mode in AIDetailMode.allCases {
	var settings = previous
	settings.aiDetail = mode
	precondition(settings.connection == previous.connection)
	let encoded = try JSONEncoder().encode(settings)
	let restored = try decoder.decode(StreamSettings.self, from: encoded)
	precondition(restored == settings)

	settings.applyInternetProfile(InternetStreamProfile.recommend(downloadMbps: 5)!)
	precondition(settings.aiDetail == mode && settings.upscaling == .metalFX4K)
	precondition(settings.applying(previous.connection).aiDetail == mode)
}
print("Verified AI detail settings migration, persistence and independence from video and network settings.")

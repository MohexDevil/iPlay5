/// A one-time video recommendation from measured download throughput.
struct InternetStreamProfile: Equatable {
	let height: Int
	let fps: Int
	let bitrateMbps: Int

	static func recommend(downloadMbps: Double) -> Self? {
		guard downloadMbps.isFinite, downloadMbps > 0 else { return nil }
		// The download is to the test server. Leave headroom for competing
		// traffic, route variation and Remote Play packet overhead.
		let bitrate = Int(min(200, downloadMbps * 0.75))
		switch bitrate {
		case 18...: return Self(height: 1080, fps: 60, bitrateMbps: bitrate)
		case 12...: return Self(height: 1080, fps: 30, bitrateMbps: bitrate)
		case 8...: return Self(height: 720, fps: 60, bitrateMbps: bitrate)
		case 5...: return Self(height: 720, fps: 30, bitrateMbps: bitrate)
		case 3...: return Self(height: 540, fps: 30, bitrateMbps: bitrate)
		case 2...: return Self(height: 360, fps: 30, bitrateMbps: bitrate)
		default: return nil
		}
	}
}

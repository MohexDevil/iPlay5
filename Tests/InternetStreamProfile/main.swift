func verify(_ speed: Double, height: Int, fps: Int, bitrate: Int) {
	precondition(InternetStreamProfile.recommend(downloadMbps: speed)
		== InternetStreamProfile(height: height, fps: fps, bitrateMbps: bitrate))
}

verify(900, height: 1080, fps: 60, bitrate: 200)
verify(30, height: 1080, fps: 60, bitrate: 22)
verify(20, height: 1080, fps: 30, bitrate: 15)
verify(12, height: 720, fps: 60, bitrate: 9)
verify(7, height: 720, fps: 30, bitrate: 5)
verify(5, height: 540, fps: 30, bitrate: 3)
verify(3, height: 360, fps: 30, bitrate: 2)
for invalid in [Double.nan, .infinity, -.infinity, -10, 0, 2.5] {
	precondition(InternetStreamProfile.recommend(downloadMbps: invalid) == nil)
}
for speed in stride(from: 3.0, through: 1_000, by: 0.25) {
	let profile = InternetStreamProfile.recommend(downloadMbps: speed)!
	precondition((2...200).contains(profile.bitrateMbps))
	precondition(Double(profile.bitrateMbps) <= speed * 0.75)
}
print("Verified speed-to-video profiles at home and travel speeds, throughput headroom and invalid results.")

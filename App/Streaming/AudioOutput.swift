import AVFoundation
import ChiakiKit
import UIKit

/// Plays chiaki's decoded 48 kHz stereo audio with a short output buffer, and
/// optionally sends the phone's mic to the console for game and party chat.
///
/// The source node pulls straight from the C ring buffer in ck_bridge.c, which
/// trims itself back to ~100 ms if playback ever falls behind.
///
/// iOS stops the engine for phone calls, Siri, and output changes such as
/// AirPods connecting, so we restart it when those end.
///
/// With the mic on, echo cancellation (voice processing) only runs while the game
/// plays from the phone's speaker. Headphones don't echo, and voice processing
/// would give the game audio the phone call treatment.
final class AudioOutput {
	private var engine = AVAudioEngine()
	private var source: AVAudioSourceNode?
	private let scratchFrames = 4096
	private let scratch: UnsafeMutablePointer<Int16>
	private var observers: [NSObjectProtocol] = []
	private var isMuted = false
	private var preferStereo = false
	private var mixWithMusic = true
	private var selectedDeviceMic = false
	/// Stopped for the background (see pauseOutput). Nothing restarts the engine until resumeOutput.
	private var outputPaused = false

	/// Read from the render thread. Set before start(), cleared after stop().
	private var session: OpaquePointer?
	private var primed = false
	/// ~20 ms of audio before playback starts or resumes after an underrun
	private var primeFrames = 960
	private var basePrimeFrames = 960
	private static let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)

	/// The mic is captured (setting on and permission granted). Main thread.
	private(set) var micEnabled = false
	/// Guards what the mic tap reads: it runs on its own thread
	private let micLock = NSLock()
	private var micSession: OpaquePointer?
	private var micSending = false
	/// What ck_session_mic_push wants: 48 kHz mono int16
	private static let micFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 48_000, channels: 1, interleaved: true)

	init() {
		scratch = .allocate(capacity: scratchFrames * 2)
		let center = NotificationCenter.default
		observers = [
			center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
				// Call, Siri, alarm... The engine is already stopped when it begins.
				let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
				if raw == AVAudioSession.InterruptionType.ended.rawValue {
					self?.restart(reason: "interruption ended")
				}
			},
			center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] note in
				// Output route or format changed (AirPods, speaker, etc.): the engine stopped itself
				guard let self, note.object as? AVAudioEngine === self.engine else { return }
				self.restart(reason: "output changed")
			},
			center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
				self?.rebuild()
			},
			center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
				// Safety net for anything above that didn't tell us
				guard let self, self.source != nil, !self.engine.isRunning else { return }
				self.restart(reason: "app became active")
			},
		]
	}

	deinit {
		observers.forEach(NotificationCenter.default.removeObserver)
		stop()
		scratch.deallocate()
	}

	/// mic: capture the phone's mic too (needs record permission, otherwise it stays off)
	func start(session: OpaquePointer, mic: Bool, preferStereo: Bool, mixWithMusic: Bool? = nil) {
		if let mixWithMusic { self.mixWithMusic = mixWithMusic }
		self.session = session
		self.preferStereo = preferStereo
		micEnabled = mic && AVAudioApplication.shared.recordPermission == .granted
		activateAudioSession()

		guard let format = Self.format else { return }
		let node = AVAudioSourceNode(format: format) { [unowned self] isSilence, _, frameCount, bufferList -> OSStatus in
			let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
			guard buffers.count >= 2,
				let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
				let right = buffers[1].mData?.assumingMemoryBound(to: Float.self)
			else { return noErr }

			let total = Int(frameCount)
			guard let session = self.session else {
				memset(left, 0, total * 4)
				memset(right, 0, total * 4)
				isSilence.pointee = true
				return noErr
			}
			if !self.primed {
				if ck_session_audio_buffered(session) < self.primeFrames {
					memset(left, 0, total * 4)
					memset(right, 0, total * 4)
					isSilence.pointee = true
					return noErr
				}
				self.primed = true
			}

			let gain = Float(ck_session_game_volume(session)) / 100
			var done = 0
			while done < total {
				let chunk = min(total - done, self.scratchFrames)
				let got = ck_session_audio_read(session, self.scratch, chunk)
				for i in 0..<chunk {
					let l = Float(self.scratch[i * 2]) / 32768
					let r = Float(self.scratch[i * 2 + 1]) / 32768
					// Linked stereo soft ceiling, only when boosting; no lookahead buffer.
					if gain > 1 {
						let peak = max(abs(l), abs(r)) * gain
						let limited = peak > 0.8 ? (0.8 + 0.2 * (peak - 0.8) / (peak - 0.6)) / peak : 1
						left[done + i] = l * gain * limited
						right[done + i] = r * gain * limited
					} else {
						left[done + i] = l * gain
						right[done + i] = r * gain
					}
				}
				if got < chunk {
					self.primed = false
					// Only raise the reserve after a real underrun. Bound the added delay.
					self.primeFrames = self.basePrimeFrames > 960 ? min(1920, self.primeFrames + 480) : self.basePrimeFrames
				}
				done += chunk
			}
			return noErr
		}
		source = node
		engine.attach(node)
		engine.connect(node, to: engine.mainMixerNode, format: format)
		engine.mainMixerNode.outputVolume = isMuted ? 0 : 1
		if micEnabled {
			micLock.withLock { micSession = session }
			configureMic()
		}
		do {
			try engine.start()
		} catch {
			log.error("Audio engine: \(error.localizedDescription, privacy: .public)")
		}
	}

	func stop() {
		micLock.withLock {
			micSession = nil
			micSending = false
		}
		engine.stop()
		releaseDeviceMic()
		if micEnabled {
			engine.inputNode.removeTap(onBus: 0)
		}
		if let source {
			engine.detach(source)
		}
		source = nil
		session = nil
		primed = false
		outputPaused = false
	}

	/// With the audio background mode, a running engine keeps the app alive in the background
	/// even when it's silent. Pausing it lets iOS suspend the app as usual.
	func pauseOutput() {
		guard source != nil, !outputPaused else { return }
		outputPaused = true
		engine.pause()
		log.notice("Audio paused for the background")
	}

	func resumeOutput() {
		guard outputPaused else { return }
		outputPaused = false
		restart(reason: "back from the background")
	}

	var muted: Bool {
		get { isMuted }
		set {
			isMuted = newValue
			engine.mainMixerNode.outputVolume = newValue ? 0 : 1
		}
	}

	/// Mic audio goes to the console only while this is on (unmuted, not paused)
	var micLive: Bool {
		get { micLock.withLock { micSending } }
		set { micLock.withLock { micSending = newValue } }
	}

	/// Turns the mic on or off mid-stream. The audio session category changes, so the
	/// engine starts over (a brief gap in the game audio).
	func setMic(_ mic: Bool, preferStereo: Bool? = nil, mixWithMusic: Bool? = nil) {
		guard let session else { return }
		let wanted = mic && AVAudioApplication.shared.recordPermission == .granted
		let quality = preferStereo ?? self.preferStereo
		let mixing = mixWithMusic ?? self.mixWithMusic
		guard wanted != micEnabled || quality != self.preferStereo || mixing != self.mixWithMusic else { return }
		let live = micLive
		let paused = outputPaused
		log.notice("Restarting audio: mic \(wanted ? "on" : "off", privacy: .public)")
		stop()
		engine = AVAudioEngine()
		start(session: session, mic: mic, preferStereo: quality, mixWithMusic: mixing)
		micLive = wanted && live
		if paused { pauseOutput() }
	}

	/// Report the negotiated route and format without including the accessory's name.
	var outputDescription: String? {
		let audio = AVAudioSession.sharedInstance()
		guard engine.isRunning, let output = audio.currentRoute.outputs.first else { return nil }
		let route: String
		switch output.portType {
		case .bluetoothA2DP: route = "BT stereo"
		case .bluetoothHFP: route = "BT hands-free"
		case .bluetoothLE: route = "BT LE"
		case .builtInSpeaker, .builtInReceiver: route = "speaker"
		case .headphones: route = "headphones"
		default: route = "output"
		}
		return String(format: "%@ · %g kHz · %dch · %.0f ms output", route, audio.sampleRate / 1000, audio.outputNumberOfChannels, audio.outputLatency * 1000)
	}

	private func releaseDeviceMic() {
		let audio = AVAudioSession.sharedInstance()
		guard selectedDeviceMic else { return }
		selectedDeviceMic = false
		if audio.preferredInput?.portType == .builtInMic { try? audio.setPreferredInput(nil) }
	}

	// MARK: - Mic

	/// Picks echo cancellation for the current output and installs the capture tap.
	/// The engine must be stopped.
	private func configureMic() {
		let input = engine.inputNode
		input.removeTap(onBus: 0)

		let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
		let speaker = outputs.contains { $0.portType == .builtInSpeaker || $0.portType == .builtInReceiver }
		if input.isVoiceProcessingEnabled != speaker {
			do {
				try input.setVoiceProcessingEnabled(speaker)
				log.notice("Mic echo cancellation \(speaker ? "on" : "off", privacy: .public)")
			} catch {
				log.error("Mic voice processing: \(error.localizedDescription, privacy: .public)")
			}
		}
		if speaker {
			// Our own game audio isn't ducked, but don't squash anything else either
			input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
		}

		let hardware = input.outputFormat(forBus: 0)
		guard hardware.sampleRate > 0, hardware.channelCount > 0,
			let target = Self.micFormat,
			let converter = AVAudioConverter(from: hardware, to: target)
		else {
			log.error("Mic: no usable input format (\(hardware.description, privacy: .public))")
			return
		}
		converter.downmix = true
		let ratio = target.sampleRate / hardware.sampleRate
		// ~20 ms per tap; the bridge regroups it into the 10 ms frames the console wants
		input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(hardware.sampleRate / 50), format: hardware) { [weak self] buffer, _ in
			self?.sendMic(buffer, converter: converter, target: target, ratio: ratio)
		}
	}

	/// Tap thread
	private func sendMic(_ buffer: AVAudioPCMBuffer, converter: AVAudioConverter, target: AVAudioFormat, ratio: Double) {
		guard micLive, buffer.frameLength > 0 else { return }
		let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
		guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
		var fed = false
		var error: NSError?
		converter.convert(to: out, error: &error) { _, status in
			if fed {
				status.pointee = .noDataNow
				return nil
			}
			fed = true
			status.pointee = .haveData
			return buffer
		}
		guard error == nil, out.frameLength > 0, let samples = out.int16ChannelData?[0] else { return }
		// Under the lock so stop() can't let the session be destroyed mid-push
		micLock.withLock {
			guard micSending, let micSession else { return }
			ck_session_mic_push(micSession, samples, Int(out.frameLength))
		}
	}

	// MARK: - Recovery (main thread)

	private func activateAudioSession() {
		let audioSession = AVAudioSession.sharedInstance()
		do {
			if micEnabled {
				// A2DP keeps game audio full quality on Bluetooth headphones,
				// using the phone's mic. On iOS 26, AirPods that support it record at full quality
				// too, instead of dropping to the hands-free profile.
				var options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothA2DP]
				if mixWithMusic { options.insert(.mixWithOthers) }
				if #available(iOS 26.0, *), !preferStereo {
					options.insert(.bluetoothHighQualityRecording)
				}
				try audioSession.setCategory(.playAndRecord, mode: .default, options: options)
			} else {
				try audioSession.setCategory(.playback, mode: .default, options: mixWithMusic ? [.mixWithOthers] : [])
			}
			// Hardware preferences are advisory. A refusal must not prevent activation.
			try? audioSession.setPreferredSampleRate(48_000)
			try? audioSession.setPreferredIOBufferDuration(0.005)
			try audioSession.setActive(true)
			let bluetooth = audioSession.currentRoute.outputs.contains {
				[AVAudioSession.Port.bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains($0.portType)
			}
			// A larger reserve absorbs brief gaps on a wireless route on start or after an underrun.
			// 30 ms initially on Bluetooth, up to 40 ms after an underrun.
			// Wired headphones and speakers keep the existing 20 ms reserve.
			basePrimeFrames = preferStereo && bluetooth ? 1440 : 960
			primeFrames = basePrimeFrames
			if preferStereo, bluetooth, micEnabled,
				let input = audioSession.availableInputs?.first(where: { $0.portType == .builtInMic }) {
				if audioSession.preferredInput?.uid != input.uid {
					try audioSession.setPreferredInput(input)
					selectedDeviceMic = true
				}
			} else {
				releaseDeviceMic()
			}
		} catch {
			log.error("Audio session: \(error.localizedDescription, privacy: .public)")
		}
	}

	/// Reconnects our node (the output format may have changed) and starts the engine again.
	private func restart(reason: String) {
		guard let source, session != nil, !outputPaused, let format = Self.format else { return }
		log.notice("Restarting audio: \(reason, privacy: .public)")
		engine.stop()
		activateAudioSession()
		engine.disconnectNodeOutput(source)
		engine.connect(source, to: engine.mainMixerNode, format: format)
		primed = false
		// The route may have moved between the speaker and headphones
		if micEnabled { configureMic() }
		do {
			try engine.start()
		} catch {
			log.error("Audio engine restart: \(error.localizedDescription, privacy: .public)")
		}
	}

	/// The audio server restarted: every engine is dead, so start over with a new one.
	private func rebuild() {
		guard let session else { return }
		log.notice("Rebuilding audio after a media services reset")
		let mic = micEnabled
		let live = micLive
		let paused = outputPaused
		stop()
		engine = AVAudioEngine()
		start(session: session, mic: mic, preferStereo: preferStereo)
		micLive = live
		if paused { pauseOutput() }
	}
}

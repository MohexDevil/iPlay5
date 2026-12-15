import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Measures the current internet download link with two bounded HTTPS transfers.
enum InternetSpeedTest {
	static func downloadMbps() async throws -> Double {
		let configuration = URLSessionConfiguration.ephemeral
		configuration.urlCache = nil
		configuration.urlCredentialStorage = nil
		configuration.httpCookieStorage = nil
		configuration.httpShouldSetCookies = false
		configuration.timeoutIntervalForRequest = 5
		configuration.timeoutIntervalForResource = 6
		let download = Download()
		let session = URLSession(configuration: configuration, delegate: download, delegateQueue: nil)
		defer { session.invalidateAndCancel() }
		return try await withTaskCancellationHandler {
			let first = try await download.sample(750_000, session: session)
			let bytes: Int
			switch first {
			case 80...: bytes = 32_000_000
			case 15...: bytes = 8_000_000
			case 3...: bytes = 1_500_000
			default: bytes = 500_000
			}
			return try await download.sample(bytes, session: session)
		} onCancel: {
			download.cancel()
		}
	}

	private final class Download: NSObject, URLSessionDataDelegate, @unchecked Sendable {
		private struct Transfer {
			let task: URLSessionDataTask
			let expected: Int
			let completion: CheckedContinuation<Double, Error>
			var startedAt: TimeInterval?
			var received = 0
		}

		private let lock = NSLock()
		private var transfer: Transfer?
		private var cancelled = false

		func sample(_ bytes: Int, session: URLSession) async throws -> Double {
			var components = URLComponents()
			components.scheme = "https"
			components.host = "speed.cloudflare.com"
			components.path = "/__down"
			components.queryItems = [
				URLQueryItem(name: "bytes", value: String(bytes)),
				URLQueryItem(name: "cacheBust", value: UUID().uuidString)
			]
			guard let url = components.url else { throw URLError(.badURL) }
			var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
			request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
			return try await withCheckedThrowingContinuation { completion in
				let started = lock.withLock {
					guard !cancelled else { return false }
					let task = session.dataTask(with: request)
					transfer = Transfer(task: task, expected: bytes, completion: completion)
					task.resume()
					return true
				}
				if !started { completion.resume(throwing: CancellationError()) }
			}
		}

		func cancel() {
			let task = lock.withLock {
				cancelled = true
				return transfer?.task
			}
			task?.cancel()
		}

		func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
			newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
		) {
			completionHandler(nil)
		}

		func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
			completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
		) {
			let accepted = lock.withLock {
				guard let current = transfer, current.task === dataTask, !cancelled,
					let response = response as? HTTPURLResponse, response.statusCode == 200,
					response.expectedContentLength == -1 || response.expectedContentLength == Int64(current.expected)
				else { return false }
				transfer?.startedAt = ProcessInfo.processInfo.systemUptime
				return true
			}
			completionHandler(accepted ? .allow : .cancel)
		}

		func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
			let tooLong = lock.withLock {
				guard let current = transfer, current.task === dataTask else { return true }
				transfer?.received += data.count
				return current.received + data.count > current.expected
			}
			if tooLong { dataTask.cancel() }
		}

		func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
			let current: Transfer? = lock.withLock {
				guard let current = transfer, current.task === task else { return nil }
				transfer = nil
				return current
			}
			guard let current else { return }
			if let error {
				current.completion.resume(throwing: error)
			} else if let start = current.startedAt, current.received == current.expected {
				let elapsed = ProcessInfo.processInfo.systemUptime - start
				guard elapsed > 0 else {
					current.completion.resume(throwing: URLError(.cannotDecodeContentData))
					return
				}
				current.completion.resume(returning: Double(current.received) * 8 / elapsed / 1_000_000)
			} else {
				current.completion.resume(throwing: URLError(.badServerResponse))
			}
		}
	}
}

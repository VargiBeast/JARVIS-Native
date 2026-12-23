import Foundation
import JARVISCore

/// Reads public pages as text. No cookies, sign-ins, scripts or uploads.
enum WebReader {
    private final class Redirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(request.url.map(WebAddress.isPublic) == true ? request : nil)
        }
    }

    static func read(_ target: String) async -> AgentOutcome {
        guard let url = WebAddress.target(target), WebAddress.isPublic(url) else {
            return .init("I can only read public https pages.", succeeded: false)
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 25
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, response) = try await session.bytes(from: url, delegate: Redirects())
            guard let http = response as? HTTPURLResponse else { return .init("The site gave no usable answer.", succeeded: false) }
            guard (200..<300).contains(http.statusCode) else { return .init("The site answered with status \(http.statusCode).", succeeded: false) }
            let type = http.mimeType ?? "text/html"
            guard type.hasPrefix("text/") || type.contains("json") || type.contains("xhtml") else {
                return .init("That address is a \(type) file, not a page I can read.", succeeded: false)
            }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count >= 1_500_000 { break }
            }
            let body = String(decoding: data, as: UTF8.self)
            let text = type.contains("html") ? WebText.extract(html: body) : String(body.prefix(8000))
            guard text.count > 40 else { return .init("The page has no readable text. It may need a real browser.", succeeded: false) }
            return .init("Page: \(http.url?.absoluteString ?? url.absoluteString)\n" + text)
        } catch { return .init(error.localizedDescription, succeeded: false) }
    }
}

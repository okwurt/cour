import Foundation

// Port of Http.java: same desktop-Chrome user agent, same 15 s timeouts,
// same Referer/Origin handling. Miruro's pages and the stream CDNs check
// these headers, so they are not decoration.
enum Http {
    static let ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

    enum HttpError: Error, CustomStringConvertible {
        case badURL(String)
        case noResponse
        case status(Int, String)

        var description: String {
            switch self {
            case .badURL(let u): return "Bad URL: \(u)"
            case .noResponse: return "No HTTP response"
            case .status(let code, let u): return "HTTP \(code) for \(u)"
            }
        }
    }

    static func get(_ urlString: String, referer: String? = nil, origin: String? = nil) async throws -> String {
        let data = try await getData(urlString, referer: referer, origin: origin)
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func getData(_ urlString: String, referer: String? = nil, origin: String? = nil) async throws -> Data {
        guard let url = URL(string: urlString) else { throw HttpError.badURL(urlString) }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        if let referer, !referer.isEmpty { req.setValue(referer, forHTTPHeaderField: "Referer") }
        if let origin, !origin.isEmpty { req.setValue(origin, forHTTPHeaderField: "Origin") }
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw HttpError.noResponse }
        guard (200..<300).contains(http.statusCode) else { throw HttpError.status(http.statusCode, urlString) }
        return data
    }

    static func post(_ urlString: String, body: String) async throws -> String {
        guard let url = URL(string: urlString) else { throw HttpError.badURL(urlString) }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.httpMethod = "POST"
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = body.data(using: .utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw HttpError.noResponse }
        guard (200..<300).contains(http.statusCode) else { throw HttpError.status(http.statusCode, urlString) }
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// Java URLEncoder.encode(s, "UTF-8"): form encoding, space as '+'.
    static func enc(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: ".-*_")
        let escaped = s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
        return escaped.replacingOccurrences(of: "%20", with: "+")
    }
}

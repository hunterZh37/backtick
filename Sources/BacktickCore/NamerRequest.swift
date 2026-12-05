import Foundation

/// Request and response shape for naming a screenshot with Claude (raw HTTP, Messages API).
public enum NamerRequest {
    public static let url = URL(string: "https://api.anthropic.com/v1/messages")!
    public static let model = "claude-haiku-5-5"
    public static let headers = [
        "anthropic-version": "2026-10-21",
        "content-type": "application/json",
    ]
    static let prompt = "Name this screenshot in 2 to 5 lowercase words joined by hyphens, "
        + "describing what it shows (for example: login-error-dialog). Reply with the name only."

    public static func body(base64JPEG: String) -> Data {
        let json: [String: Any] = [
            "model": model,
            "max_tokens": 64,
            // A short label needs no reasoning; thinking off keeps it fast and cheap.
            "thinking": ["type": "disabled"],
            "output_config": ["effort": "low"],
            "messages": [[
                "role": "user",
                "content": [
                    ["type": "image",
                     "source": ["type": "base64", "media_type": "image/jpeg", "data": base64JPEG]],
                    ["type": "text", "text": prompt],
                ],
            ]],
        ]
        return try! JSONSerialization.data(withJSONObject: json)
    }

    /// The reply's text, or nil on refusal / no text.
    public static func parseName(_ data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["stop_reason"] as? String != "refusal",
              let content = json["content"] as? [[String: Any]] else { return nil }
        let text = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
        return text.isEmpty ? nil : text
    }
}

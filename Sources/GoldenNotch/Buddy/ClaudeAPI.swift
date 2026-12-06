import Foundation

/// Minimal client for Anthropic's Messages API (raw HTTPS; there is no official Swift SDK).
/// Request shape follows https://platform.claude.com/docs (Messages API, streaming, images).
enum ClaudeAPI {
    struct ModelOption: Identifiable {
        let id: String
        let name: String
    }

    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let apiVersion = "2026-10-21"
    /// "Automatic": the cheapest model that fits each question, never Opus.
    static let autoModel = "auto"
    static let defaultModel = autoModel
    static let cheapModel = "claude-haiku-5-5"
    static let capableModel = "claude-sonnet-5-5"

    /// Automatic's choice for a question: Haiku for a quick look at the screen, Sonnet when the
    /// question is long or asks for reasoning, writing or fixing. No extra request is made to decide.
    static func pick(for question: String) -> String {
        let text = question.lowercased()
        let words = text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        if words.count > 30 { return capableModel }
        let heavy: Set<String> = ["why", "explain", "debug", "error", "bug", "fix", "code", "write", "rewrite", "draft",
                                  "compare", "plan", "analyze", "analyse", "summarize", "summarise", "translate",
                                  "calculate", "solve", "review", "refactor", "prove", "step", "steps", "walk"]
        return words.contains(where: heavy.contains) ? capableModel : cheapModel
    }

    /// The model to send for this question, given the one picked in Settings.
    static func resolve(_ setting: String, question: String) -> String {
        setting == autoModel ? pick(for: question) : setting
    }

    /// The model that works the Mac for you: multi-step jobs need more than Haiku, so Automatic uses Sonnet.
    static func controlModel(_ setting: String) -> String {
        setting == autoModel ? capableModel : setting
    }

    /// Token counts from a streamed line, when it carries any ("message_start" has what was sent,
    /// "message_delta" what was written).
    static func usage(line: String) -> (sent: Int, cached: Int, written: Int)? {
        guard line.hasPrefix("data:"), line.contains("\"usage\""),
              let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces).data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let counts = (object["usage"] as? [String: Any]) ?? ((object["message"] as? [String: Any])?["usage"] as? [String: Any])
        return counts.map { usage($0) }
    }

    static func usage(_ usage: [String: Any]) -> (sent: Int, cached: Int, written: Int) {
        let cached = usage["cache_read_input_tokens"] as? Int ?? 0
        let sent = (usage["input_tokens"] as? Int ?? 0) + (usage["cache_creation_input_tokens"] as? Int ?? 0) + cached
        return (sent, cached, usage["output_tokens"] as? Int ?? 0)
    }

    static let models: [ModelOption] = [
        ModelOption(id: autoModel, name: "Automatic (Haiku for quick questions, Sonnet for harder ones)"),
        ModelOption(id: "claude-opus-5-5", name: "Claude Opus 5.5 (smartest)"),
        ModelOption(id: "claude-sonnet-5-5", name: "Claude Sonnet 5.5 (faster)"),
        ModelOption(id: "claude-haiku-5-5", name: "Claude Haiku 5.5 (fastest, cheapest)"),
    ]

    /// Server-side fallback on a safety decline is available for Opus 5.5 and Sonnet 5.5, not Haiku 5.5.
    private static func supportsFallbacks(_ model: String) -> Bool {
        model == "claude-opus-5-5" || model == "claude-sonnet-5-5"
    }

    /// `cachedContext` (an app guide) goes first in the system prompt and is marked for prompt caching,
    /// so repeat questions about the same app cost less.
    /// The headers every request needs.
    static func baseRequest(apiKey: String) -> URLRequest {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        // Keys that aren't tied to one workspace must say which workspace to use.
        let workspace = Prefs.buddyWorkspaceID
        if !workspace.isEmpty { request.setValue(workspace, forHTTPHeaderField: "anthropic-workspace-id") }
        request.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")
        return request
    }

    /// Offered to Claude when you let Buddy control this Mac: calling it hands the job to the computer tools.
    static let useComputerTool: [String: Any] = [
        "name": "use_computer",
        "description": "Take over this Mac's mouse and keyboard and do the task for them. Call it only when they ask you to do something on their Mac (open, click, type, fill in, move, change a setting). Don't call it when they ask a question or ask how to do something.",
        "input_schema": [
            "type": "object",
            "properties": ["task": ["type": "string", "description": "The task, in their words."]],
            "required": ["task"],
            "additionalProperties": false,
        ] as [String: Any],
    ]

    static func makeRequest(apiKey: String, model: String, system: String, cachedContext: String? = nil, messages: [[String: Any]],
                            effort: String = "low", tools: [[String: Any]] = []) throws -> URLRequest {
        // The parts that stay the same come first and are marked for caching: GoldenNotch's own guide
        // (the same for every question), then the guide for the app in front.
        var blocks: [[String: Any]] = []
        for context in [SelfGuide.text, cachedContext] {
            if let context, !context.isEmpty {
                blocks.append(["type": "text", "text": context, "cache_control": ["type": "ephemeral"]])
            }
        }
        var systemValue: Any = system
        if !blocks.isEmpty { systemValue = blocks + [["type": "text", "text": system]] }
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            "stream": true,
            "system": systemValue,
            "messages": messages,
            "output_config": ["effort": effort],
        ]
        if !tools.isEmpty { body["tools"] = tools }

        var request = baseRequest(apiKey: apiKey)
        if supportsFallbacks(model) {
            body["fallbacks"] = "default"
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    enum Event {
        case text(String)
        /// Claude called a tool with this name.
        case toolUse(String)
        case stop(String)
        case error(String)
    }

    /// Parses one Server-Sent Events line from the streaming response.
    static func parse(line: String) -> Event? {
        guard line.hasPrefix("data:") else { return nil }
        let json = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["type"] as? String else { return nil }

        switch type {
        case "content_block_delta":
            if let delta = object["delta"] as? [String: Any],
               delta["type"] as? String == "text_delta",
               let text = delta["text"] as? String {
                return .text(text)
            }
        case "content_block_start":
            if let block = object["content_block"] as? [String: Any], block["type"] as? String == "tool_use",
               let name = block["name"] as? String {
                return .toolUse(name)
            }
        case "message_delta":
            if let delta = object["delta"] as? [String: Any],
               let stop = delta["stop_reason"] as? String {
                return .stop(stop)
            }
        case "error":
            let message = (object["error"] as? [String: Any])?["message"] as? String
            return .error(message ?? "The Claude API returned an error.")
        default:
            break
        }
        return nil
    }

    static func errorMessage(status: Int, body: String) -> String {
        var detail: String?
        if let data = body.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let error = object["error"] as? [String: Any] {
            detail = error["message"] as? String
        }
        switch status {
        case 401:
            return "Your API key was rejected. Check it in Settings."
        case 403:
            return "This API key isn't allowed to use that model."
        case 429:
            return "Claude is rate limited right now. Try again in a moment."
        case 529:
            return "Claude is overloaded right now. Try again in a moment."
        default:
            return detail ?? "The Claude API returned error \(status)."
        }
    }
}

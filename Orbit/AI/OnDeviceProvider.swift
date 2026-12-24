import Foundation

enum OnDeviceAvailability: Equatable, Sendable {
    case available
    case deviceNotEligible
    case appleIntelligenceNotEnabled
    case modelNotReady
    case unavailable

    var reason: String? {
        switch self {
        case .available: nil
        case .deviceNotEligible: "This device does not support Apple Intelligence."
        case .appleIntelligenceNotEnabled: "Apple Intelligence is turned off. Turn it on in Settings under “Apple Intelligence & Siri”."
        case .modelNotReady: "The Apple Intelligence model is still downloading. Try again later."
        case .unavailable: "Apple Intelligence is not available on this device."
        }
    }
}

struct OnDeviceDraftSchema: Equatable, Sendable {
    static let blockKinds = ["title", "text", "value", "ring", "progress"]
    static let noKey = "none"
    static let maxBlocks = 5

    var keys: [String]
    var colors: [String] = OnDeviceDraft.colors
    var minBlocks = 1
}

protocol OnDeviceLanguageModel: Sendable {
    var availability: OnDeviceAvailability { get }
    func pick(instructions: String, prompt: String, choices: [String], limit: Int) async throws -> [String]
    func draft(instructions: String, prompt: String, schema: OnDeviceDraftSchema) async throws -> String
    func respond(instructions: String, prompt: String) async throws -> String
}

extension OnDeviceLanguageModel {
    func respond(instructions: String, prompt: String) async throws -> String {
        throw AIError.onDeviceUnavailable(availability)
    }
}

struct UnavailableOnDeviceModel: OnDeviceLanguageModel {
    var availability: OnDeviceAvailability { .unavailable }

    func pick(instructions: String, prompt: String, choices: [String], limit: Int) async throws -> [String] {
        throw AIError.onDeviceUnavailable(.unavailable)
    }

    func draft(instructions: String, prompt: String, schema: OnDeviceDraftSchema) async throws -> String {
        throw AIError.onDeviceUnavailable(.unavailable)
    }
}

struct OnDeviceProvider: AIProvider {
    var model: any OnDeviceLanguageModel
    var prompt: CompactPrompt

    func reply(to conversation: AIConversation) async throws -> AIReply {
        guard model.availability == .available else { throw AIError.onDeviceUnavailable(model.availability) }
        guard let request = conversation.request else { throw AIError.unreadableResponse(.appleIntelligence) }
        let plan = prompt.plan(for: request.instruction, types: try await types(for: request.instruction))
        let text = Self.text(for: conversation.turns, request: request)
        let instructions = request.current == nil ? plan.instructions : Self.editInstructions + plan.instructions
        guard instructions.count + text.count <= CompactPrompt.maxPromptCharacters else {
            throw request.current == nil ? AIError.contextTooLong : AIError.tooLargeToEditOnDevice
        }
        let json = try await model.draft(instructions: instructions, prompt: text,
                                         schema: OnDeviceDraftSchema(keys: plan.bindings.map(\.key), minBlocks: request.current == nil ? 1 : 0))
        guard let draft = try? JSONValue.decode(Data(json.utf8)) else { throw AIError.unreadableResponse(.appleIntelligence) }
        let bindings = Dictionary(plan.bindings.map { ($0.key, $0) }) { first, _ in first }
        let manifest: JSONValue
        if let current = request.current {
            guard let original = try? JSONValue.decode(current.encoded()) else { throw AIError.unreadableResponse(.appleIntelligence) }
            manifest = OnDeviceDraft.apply(draft, to: original, bindings: bindings)
            if manifest == original { throw AIError.tooComplexOnDevice }
        } else {
            manifest = OnDeviceDraft.manifest(from: draft, bindings: bindings)
        }
        let reply = (try? manifest.encoded(pretty: true)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        return AIReply(text: reply, content: draft)
    }

    func testConnection() async throws {
        guard model.availability == .available else { throw AIError.onDeviceUnavailable(model.availability) }
    }

    func types(for instruction: String) async throws -> [String] {
        let named = prompt.namedTypes(in: instruction)
        guard named.count < CompactPrompt.maxTypes else { return named }
        let picked: [String]
        do {
            picked = try await model.pick(instructions: CompactPrompt.typeInstructions, prompt: instruction,
                                          choices: prompt.types, limit: CompactPrompt.maxTypes)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            picked = []
        }
        var seen = Set<String>()
        return (named + picked).filter { prompt.types.contains($0) && seen.insert($0).inserted }
    }

    static let editInstructions = """
    You change an existing app. Keep name, symbol, tint and summary unless the change asks for new ones. \
    Add blocks only for new parts the change asks for; the existing parts stay as they are.

    """

    static func text(for turns: [AITurn], request: MiniAppRequest) -> String {
        var text = request.instruction
        if let current = request.current {
            text = """
            Current app: name "\(current.name)", symbol \(current.symbol), \
            tint \((try? JSONValue.decode(current.encoded()))?["tint"]?.string ?? "blue"), summary "\(current.summary ?? "")".
            It shows: \(current.dataBindings.joined(separator: ", ")).
            Change: \(request.instruction)
            """
        }
        guard case .repair(let issues) = turns.last,
              let previous = turns.reversed().lazy.compactMap({ turn -> AIReply? in
                  if case .assistant(let reply) = turn { reply } else { nil }
              }).first,
              let draft = previous.content.flatMap({ try? $0.encoded() }) else { return text }
        return """
        \(text)

        Your previous draft:
        \(String(decoding: draft, as: UTF8.self))

        \(issues)
        """
    }
}

enum AIProviderSelection {
    static func resolve(preferred: AIProviderKind, hasKey: (AIProviderKind) -> Bool,
                        onDevice: OnDeviceAvailability) -> Result<AIProviderKind, AIError> {
        switch preferred {
        case .appleIntelligence:
            return onDevice == .available ? .success(.appleIntelligence) : .failure(.onDeviceUnavailable(onDevice))
        case .anthropic, .deepseek, .chatgpt:
            if hasKey(preferred) { return .success(preferred) }
            return onDevice == .available ? .success(.appleIntelligence) : .failure(.missingKey(preferred))
        }
    }
}

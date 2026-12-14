#if canImport(FoundationModels)
import Foundation
import FoundationModels

/// `SystemLanguageModel.default` with guided generation: the reply always has the draft's shape,
/// with keys and colors from fixed lists.
struct FoundationLanguageModel: OnDeviceLanguageModel {
    var availability: OnDeviceAvailability {
        switch SystemLanguageModel.default.availability {
        case .available: .available
        case .unavailable(.deviceNotEligible): .deviceNotEligible
        case .unavailable(.appleIntelligenceNotEnabled): .appleIntelligenceNotEnabled
        case .unavailable(.modelNotReady): .modelNotReady
        case .unavailable: .unavailable
        }
    }

    func pick(instructions: String, prompt: String, choices: [String], limit: Int) async throws -> [String] {
        let picks = DynamicGenerationSchema(name: "Picks", properties: [
            .init(name: "choices", schema: DynamicGenerationSchema(arrayOf: DynamicGenerationSchema(name: "Choice", anyOf: choices),
                                                                   minimumElements: 0, maximumElements: limit)),
        ])
        let session = LanguageModelSession(model: .default, instructions: instructions)
        do {
            let json = try await session.respond(to: prompt, schema: GenerationSchema(root: picks, dependencies: [])).content.jsonString
            return (try? JSONValue.decode(Data(json.utf8)))?["choices"]?.array?.compactMap(\.string) ?? []
        } catch let error as LanguageModelSession.GenerationError {
            throw Self.error(for: error)
        }
    }

    func draft(instructions: String, prompt: String, schema: OnDeviceDraftSchema) async throws -> String {
        let session = LanguageModelSession(model: .default, instructions: instructions)
        do {
            return try await session.respond(to: prompt, schema: Self.generationSchema(schema)).content.jsonString
        } catch let error as LanguageModelSession.GenerationError {
            throw Self.error(for: error)
        }
    }

    func respond(instructions: String, prompt: String) async throws -> String {
        let session = LanguageModelSession(model: .default, instructions: instructions)
        do {
            return try await session.respond(to: prompt).content
        } catch let error as LanguageModelSession.GenerationError {
            throw Self.error(for: error)
        }
    }

    static func generationSchema(_ schema: OnDeviceDraftSchema) throws -> GenerationSchema {
        let text = DynamicGenerationSchema(type: String.self)
        let block = DynamicGenerationSchema(name: "Block", properties: [
            .init(name: "kind", schema: DynamicGenerationSchema(name: "Kind", anyOf: OnDeviceDraftSchema.blockKinds)),
            .init(name: "text", description: "German heading, label or sentence", schema: text),
            .init(name: "key", schema: DynamicGenerationSchema(name: "Key", anyOf: [OnDeviceDraftSchema.noKey] + schema.keys)),
        ])
        let draft = DynamicGenerationSchema(name: "MiniApp", properties: [
            .init(name: "name", description: "Short German name", schema: text),
            .init(name: "symbol", description: "SF Symbol name", schema: text),
            .init(name: "tint", schema: DynamicGenerationSchema(name: "Tint", anyOf: schema.colors)),
            .init(name: "summary", description: "One short German line", schema: text),
            .init(name: "blocks", schema: DynamicGenerationSchema(arrayOf: block, minimumElements: schema.minBlocks,
                                                                  maximumElements: OnDeviceDraftSchema.maxBlocks)),
        ])
        return try GenerationSchema(root: draft, dependencies: [])
    }

    static func error(for error: LanguageModelSession.GenerationError) -> AIError {
        switch error {
        case .exceededContextWindowSize: .contextTooLong
        case .guardrailViolation: .guardrail
        case .unsupportedLanguageOrLocale: .unsupportedLanguage
        case .assetsUnavailable: .onDeviceUnavailable(.modelNotReady)
        case .refusal: .refused
        case .rateLimited, .concurrentRequests: .rateLimited(.appleIntelligence)
        default: .badRequest(.appleIntelligence, error.localizedDescription)
        }
    }
}
#endif

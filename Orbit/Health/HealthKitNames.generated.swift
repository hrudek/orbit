// Generated from docs/data-bindings.json by scripts/generate-bindings.mjs. Do not edit.
import HealthKit

/// German texts for HealthKit values, keyed by HealthKit's own enums so the compiler checks every name.
enum HealthKitNames {
    static let stateOfMindKind: [HKStateOfMind.Kind: String] = [
        .momentaryEmotion: "Gefühl",
        .dailyMood: "Tagesstimmung",
    ]

    static let stateOfMindValenceClassification: [HKStateOfMind.ValenceClassification: String] = [
        .veryUnpleasant: "sehr unangenehm",
        .unpleasant: "unangenehm",
        .slightlyUnpleasant: "leicht unangenehm",
        .neutral: "neutral",
        .slightlyPleasant: "leicht angenehm",
        .pleasant: "angenehm",
        .veryPleasant: "sehr angenehm",
    ]

    static let stateOfMindLabel: [HKStateOfMind.Label: String] = [
        .amazed: "Erstaunt",
        .amused: "Amüsiert",
        .angry: "Wütend",
        .annoyed: "Genervt",
        .anxious: "Ängstlich",
        .ashamed: "Beschämt",
        .brave: "Mutig",
        .calm: "Ruhig",
        .confident: "Selbstbewusst",
        .content: "Zufrieden",
        .disappointed: "Enttäuscht",
        .discouraged: "Entmutigt",
        .disgusted: "Angewidert",
        .drained: "Ausgelaugt",
        .embarrassed: "Verlegen",
        .excited: "Aufgeregt",
        .frustrated: "Frustriert",
        .grateful: "Dankbar",
        .guilty: "Schuldig",
        .happy: "Glücklich",
        .hopeful: "Hoffnungsvoll",
        .hopeless: "Hoffnungslos",
        .indifferent: "Gleichgültig",
        .irritated: "Gereizt",
        .jealous: "Eifersüchtig",
        .joyful: "Freudig",
        .lonely: "Einsam",
        .overwhelmed: "Überwältigt",
        .passionate: "Leidenschaftlich",
        .peaceful: "Friedlich",
        .proud: "Stolz",
        .relieved: "Erleichtert",
        .sad: "Traurig",
        .satisfied: "Erfüllt",
        .scared: "Verängstigt",
        .stressed: "Gestresst",
        .surprised: "Überrascht",
        .worried: "Besorgt",
    ]

    static let stateOfMindAssociation: [HKStateOfMind.Association: String] = [
        .community: "Gemeinschaft",
        .currentEvents: "Aktuelles Geschehen",
        .dating: "Dating",
        .education: "Bildung",
        .family: "Familie",
        .fitness: "Fitness",
        .friends: "Freunde",
        .health: "Gesundheit",
        .hobbies: "Hobbys",
        .identity: "Identität",
        .money: "Geld",
        .partner: "Partnerschaft",
        .selfCare: "Selbstfürsorge",
        .spirituality: "Spiritualität",
        .tasks: "Aufgaben",
        .travel: "Reisen",
        .weather: "Wetter",
        .work: "Arbeit",
    ]

    static let gad7AssessmentRisk: [HKGAD7Assessment.Risk: String] = [
        .noneToMinimal: "minimal",
        .mild: "leicht",
        .moderate: "mittelgradig",
        .severe: "schwer",
    ]

    static let phq9AssessmentRisk: [HKPHQ9Assessment.Risk: String] = [
        .noneToMinimal: "minimal",
        .mild: "leicht",
        .moderate: "mittelgradig",
        .moderatelySevere: "mittelgradig bis schwer",
        .severe: "schwer",
    ]
}

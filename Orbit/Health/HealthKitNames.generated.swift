// Generated from docs/data-bindings.json by scripts/generate-bindings.mjs. Do not edit.
import HealthKit

/// German texts for HealthKit values, keyed by HealthKit's own enums so the compiler checks every name.
enum HealthKitNames {
    static let stateOfMindKind: [HKStateOfMind.Kind: String] = [
        HKStateOfMind.Kind.momentaryEmotion: "Gefühl",
        HKStateOfMind.Kind.dailyMood: "Tagesstimmung",
    ]

    static let stateOfMindValenceClassification: [HKStateOfMind.ValenceClassification: String] = [
        HKStateOfMind.ValenceClassification.veryUnpleasant: "sehr unangenehm",
        HKStateOfMind.ValenceClassification.unpleasant: "unangenehm",
        HKStateOfMind.ValenceClassification.slightlyUnpleasant: "leicht unangenehm",
        HKStateOfMind.ValenceClassification.neutral: "neutral",
        HKStateOfMind.ValenceClassification.slightlyPleasant: "leicht angenehm",
        HKStateOfMind.ValenceClassification.pleasant: "angenehm",
        HKStateOfMind.ValenceClassification.veryPleasant: "sehr angenehm",
    ]

    static let stateOfMindLabel: [HKStateOfMind.Label: String] = [
        HKStateOfMind.Label.amazed: "Erstaunt",
        HKStateOfMind.Label.amused: "Amüsiert",
        HKStateOfMind.Label.angry: "Wütend",
        HKStateOfMind.Label.annoyed: "Genervt",
        HKStateOfMind.Label.anxious: "Ängstlich",
        HKStateOfMind.Label.ashamed: "Beschämt",
        HKStateOfMind.Label.brave: "Mutig",
        HKStateOfMind.Label.calm: "Ruhig",
        HKStateOfMind.Label.confident: "Selbstbewusst",
        HKStateOfMind.Label.content: "Zufrieden",
        HKStateOfMind.Label.disappointed: "Enttäuscht",
        HKStateOfMind.Label.discouraged: "Entmutigt",
        HKStateOfMind.Label.disgusted: "Angewidert",
        HKStateOfMind.Label.drained: "Ausgelaugt",
        HKStateOfMind.Label.embarrassed: "Verlegen",
        HKStateOfMind.Label.excited: "Aufgeregt",
        HKStateOfMind.Label.frustrated: "Frustriert",
        HKStateOfMind.Label.grateful: "Dankbar",
        HKStateOfMind.Label.guilty: "Schuldig",
        HKStateOfMind.Label.happy: "Glücklich",
        HKStateOfMind.Label.hopeful: "Hoffnungsvoll",
        HKStateOfMind.Label.hopeless: "Hoffnungslos",
        HKStateOfMind.Label.indifferent: "Gleichgültig",
        HKStateOfMind.Label.irritated: "Gereizt",
        HKStateOfMind.Label.jealous: "Eifersüchtig",
        HKStateOfMind.Label.joyful: "Freudig",
        HKStateOfMind.Label.lonely: "Einsam",
        HKStateOfMind.Label.overwhelmed: "Überwältigt",
        HKStateOfMind.Label.passionate: "Leidenschaftlich",
        HKStateOfMind.Label.peaceful: "Friedlich",
        HKStateOfMind.Label.proud: "Stolz",
        HKStateOfMind.Label.relieved: "Erleichtert",
        HKStateOfMind.Label.sad: "Traurig",
        HKStateOfMind.Label.satisfied: "Erfüllt",
        HKStateOfMind.Label.scared: "Verängstigt",
        HKStateOfMind.Label.stressed: "Gestresst",
        HKStateOfMind.Label.surprised: "Überrascht",
        HKStateOfMind.Label.worried: "Besorgt",
    ]

    static let stateOfMindAssociation: [HKStateOfMind.Association: String] = [
        HKStateOfMind.Association.community: "Gemeinschaft",
        HKStateOfMind.Association.currentEvents: "Aktuelles Geschehen",
        HKStateOfMind.Association.dating: "Dating",
        HKStateOfMind.Association.education: "Bildung",
        HKStateOfMind.Association.family: "Familie",
        HKStateOfMind.Association.fitness: "Fitness",
        HKStateOfMind.Association.friends: "Freunde",
        HKStateOfMind.Association.health: "Gesundheit",
        HKStateOfMind.Association.hobbies: "Hobbys",
        HKStateOfMind.Association.identity: "Identität",
        HKStateOfMind.Association.money: "Geld",
        HKStateOfMind.Association.partner: "Partnerschaft",
        HKStateOfMind.Association.selfCare: "Selbstfürsorge",
        HKStateOfMind.Association.spirituality: "Spiritualität",
        HKStateOfMind.Association.tasks: "Aufgaben",
        HKStateOfMind.Association.travel: "Reisen",
        HKStateOfMind.Association.weather: "Wetter",
        HKStateOfMind.Association.work: "Arbeit",
    ]

    static let electrocardiogramClassification: [HKElectrocardiogram.Classification: String] = [
        HKElectrocardiogram.Classification.sinusRhythm: "Sinusrhythmus",
        HKElectrocardiogram.Classification.atrialFibrillation: "Vorhofflimmern",
        HKElectrocardiogram.Classification.inconclusiveLowHeartRate: "Nicht eindeutig: niedrige Herzfrequenz",
        HKElectrocardiogram.Classification.inconclusiveHighHeartRate: "Nicht eindeutig: hohe Herzfrequenz",
        HKElectrocardiogram.Classification.inconclusivePoorReading: "Nicht eindeutig: schlechte Aufzeichnung",
        HKElectrocardiogram.Classification.inconclusiveOther: "Nicht eindeutig",
        HKElectrocardiogram.Classification.unrecognized: "Nicht erkannt",
    ]

    static let electrocardiogramSymptomsStatus: [HKElectrocardiogram.SymptomsStatus: String] = [
        HKElectrocardiogram.SymptomsStatus.none: "keine Symptome",
        HKElectrocardiogram.SymptomsStatus.present: "Symptome",
    ]

    static let visionPrescriptionType: [HKVisionPrescriptionType: String] = [
        HKVisionPrescriptionType.glasses: "Brille",
        HKVisionPrescriptionType.contacts: "Kontaktlinsen",
    ]

    static let categoryValueSeverity: [HKCategoryValueSeverity: String] = [
        HKCategoryValueSeverity.unspecified: "vorhanden",
        HKCategoryValueSeverity.notPresent: "nicht vorhanden",
        HKCategoryValueSeverity.mild: "leicht",
        HKCategoryValueSeverity.moderate: "mittel",
        HKCategoryValueSeverity.severe: "stark",
    ]

    static let categoryValuePresence: [HKCategoryValuePresence: String] = [
        HKCategoryValuePresence.present: "vorhanden",
        HKCategoryValuePresence.notPresent: "nicht vorhanden",
    ]

    static let categoryValueAppetiteChanges: [HKCategoryValueAppetiteChanges: String] = [
        HKCategoryValueAppetiteChanges.unspecified: "verändert",
        HKCategoryValueAppetiteChanges.noChange: "unverändert",
        HKCategoryValueAppetiteChanges.decreased: "weniger",
        HKCategoryValueAppetiteChanges.increased: "mehr",
    ]

    static let categoryValueAppleStandHour: [HKCategoryValueAppleStandHour: String] = [
        HKCategoryValueAppleStandHour.stood: "gestanden",
        HKCategoryValueAppleStandHour.idle: "nicht gestanden",
    ]

    static let categoryValueAppleWalkingSteadinessEvent: [HKCategoryValueAppleWalkingSteadinessEvent: String] = [
        HKCategoryValueAppleWalkingSteadinessEvent.initialLow: "niedrig",
        HKCategoryValueAppleWalkingSteadinessEvent.initialVeryLow: "sehr niedrig",
        HKCategoryValueAppleWalkingSteadinessEvent.repeatLow: "weiterhin niedrig",
        HKCategoryValueAppleWalkingSteadinessEvent.repeatVeryLow: "weiterhin sehr niedrig",
    ]

    static let categoryValueCervicalMucusQuality: [HKCategoryValueCervicalMucusQuality: String] = [
        HKCategoryValueCervicalMucusQuality.dry: "trocken",
        HKCategoryValueCervicalMucusQuality.sticky: "klebrig",
        HKCategoryValueCervicalMucusQuality.creamy: "cremig",
        HKCategoryValueCervicalMucusQuality.watery: "wässrig",
        HKCategoryValueCervicalMucusQuality.eggWhite: "spinnbar",
    ]

    static let categoryValueContraceptive: [HKCategoryValueContraceptive: String] = [
        HKCategoryValueContraceptive.unspecified: "nicht angegeben",
        HKCategoryValueContraceptive.implant: "Implantat",
        HKCategoryValueContraceptive.injection: "Spritze",
        HKCategoryValueContraceptive.intrauterineDevice: "Spirale",
        HKCategoryValueContraceptive.intravaginalRing: "Vaginalring",
        HKCategoryValueContraceptive.oral: "Pille",
        HKCategoryValueContraceptive.patch: "Pflaster",
    ]

    static let categoryValueMenopausalState: [HKCategoryValueMenopausalState: String] = [
        HKCategoryValueMenopausalState.menopause: "Menopause",
        HKCategoryValueMenopausalState.perimenopause: "Perimenopause",
        HKCategoryValueMenopausalState.none: "keine",
    ]

    static let categoryValueVaginalBleeding: [HKCategoryValueVaginalBleeding: String] = [
        HKCategoryValueVaginalBleeding.unspecified: "Blutung",
        HKCategoryValueVaginalBleeding.light: "leicht",
        HKCategoryValueVaginalBleeding.medium: "mittel",
        HKCategoryValueVaginalBleeding.heavy: "stark",
        HKCategoryValueVaginalBleeding.none: "keine",
    ]

    static let categoryValueOvulationTestResult: [HKCategoryValueOvulationTestResult: String] = [
        HKCategoryValueOvulationTestResult.negative: "negativ",
        HKCategoryValueOvulationTestResult.luteinizingHormoneSurge: "LH-Anstieg",
        HKCategoryValueOvulationTestResult.indeterminate: "unklar",
        HKCategoryValueOvulationTestResult.estrogenSurge: "Östrogenanstieg",
    ]

    static let categoryValuePregnancyTestResult: [HKCategoryValuePregnancyTestResult: String] = [
        HKCategoryValuePregnancyTestResult.negative: "negativ",
        HKCategoryValuePregnancyTestResult.positive: "positiv",
        HKCategoryValuePregnancyTestResult.indeterminate: "unklar",
    ]

    static let categoryValueProgesteroneTestResult: [HKCategoryValueProgesteroneTestResult: String] = [
        HKCategoryValueProgesteroneTestResult.negative: "negativ",
        HKCategoryValueProgesteroneTestResult.positive: "positiv",
        HKCategoryValueProgesteroneTestResult.indeterminate: "unklar",
    ]

    static let gad7AssessmentRisk: [HKGAD7Assessment.Risk: String] = [
        HKGAD7Assessment.Risk.noneToMinimal: "minimal",
        HKGAD7Assessment.Risk.mild: "leicht",
        HKGAD7Assessment.Risk.moderate: "mittelgradig",
        HKGAD7Assessment.Risk.severe: "schwer",
    ]

    static let phq9AssessmentRisk: [HKPHQ9Assessment.Risk: String] = [
        HKPHQ9Assessment.Risk.noneToMinimal: "minimal",
        HKPHQ9Assessment.Risk.mild: "leicht",
        HKPHQ9Assessment.Risk.moderate: "mittelgradig",
        HKPHQ9Assessment.Risk.moderatelySevere: "mittelgradig bis schwer",
        HKPHQ9Assessment.Risk.severe: "schwer",
    ]

    /// The values mini-app actions name, by their case name.
    static let stateOfMindLabelByName: [String: HKStateOfMind.Label] = [
        "amazed": HKStateOfMind.Label.amazed,
        "amused": HKStateOfMind.Label.amused,
        "angry": HKStateOfMind.Label.angry,
        "annoyed": HKStateOfMind.Label.annoyed,
        "anxious": HKStateOfMind.Label.anxious,
        "ashamed": HKStateOfMind.Label.ashamed,
        "brave": HKStateOfMind.Label.brave,
        "calm": HKStateOfMind.Label.calm,
        "confident": HKStateOfMind.Label.confident,
        "content": HKStateOfMind.Label.content,
        "disappointed": HKStateOfMind.Label.disappointed,
        "discouraged": HKStateOfMind.Label.discouraged,
        "disgusted": HKStateOfMind.Label.disgusted,
        "drained": HKStateOfMind.Label.drained,
        "embarrassed": HKStateOfMind.Label.embarrassed,
        "excited": HKStateOfMind.Label.excited,
        "frustrated": HKStateOfMind.Label.frustrated,
        "grateful": HKStateOfMind.Label.grateful,
        "guilty": HKStateOfMind.Label.guilty,
        "happy": HKStateOfMind.Label.happy,
        "hopeful": HKStateOfMind.Label.hopeful,
        "hopeless": HKStateOfMind.Label.hopeless,
        "indifferent": HKStateOfMind.Label.indifferent,
        "irritated": HKStateOfMind.Label.irritated,
        "jealous": HKStateOfMind.Label.jealous,
        "joyful": HKStateOfMind.Label.joyful,
        "lonely": HKStateOfMind.Label.lonely,
        "overwhelmed": HKStateOfMind.Label.overwhelmed,
        "passionate": HKStateOfMind.Label.passionate,
        "peaceful": HKStateOfMind.Label.peaceful,
        "proud": HKStateOfMind.Label.proud,
        "relieved": HKStateOfMind.Label.relieved,
        "sad": HKStateOfMind.Label.sad,
        "satisfied": HKStateOfMind.Label.satisfied,
        "scared": HKStateOfMind.Label.scared,
        "stressed": HKStateOfMind.Label.stressed,
        "surprised": HKStateOfMind.Label.surprised,
        "worried": HKStateOfMind.Label.worried,
    ]

    /// The values mini-app actions name, by their case name.
    static let categoryValueSeverityByName: [String: HKCategoryValueSeverity] = [
        "unspecified": HKCategoryValueSeverity.unspecified,
        "notPresent": HKCategoryValueSeverity.notPresent,
        "mild": HKCategoryValueSeverity.mild,
        "moderate": HKCategoryValueSeverity.moderate,
        "severe": HKCategoryValueSeverity.severe,
    ]

    /// The values mini-app actions name, by their case name.
    static let categoryValueVaginalBleedingByName: [String: HKCategoryValueVaginalBleeding] = [
        "unspecified": HKCategoryValueVaginalBleeding.unspecified,
        "light": HKCategoryValueVaginalBleeding.light,
        "medium": HKCategoryValueVaginalBleeding.medium,
        "heavy": HKCategoryValueVaginalBleeding.heavy,
        "none": HKCategoryValueVaginalBleeding.none,
    ]

    /// The German text of a category sample's value, for `health.<type>.latestValue`.
    static func categoryValueText(typeID: String, value: Int) -> String? {
        switch typeID {
        case "appleStandHour":
            HKCategoryValueAppleStandHour(rawValue: value).flatMap { categoryValueAppleStandHour[$0] }
        case "appleWalkingSteadinessEvent":
            HKCategoryValueAppleWalkingSteadinessEvent(rawValue: value).flatMap { categoryValueAppleWalkingSteadinessEvent[$0] }
        case "menstrualFlow", "bleedingAfterPregnancy", "bleedingDuringPregnancy", "bleedingAfterMenopause":
            HKCategoryValueVaginalBleeding(rawValue: value).flatMap { categoryValueVaginalBleeding[$0] }
        case "ovulationTestResult":
            HKCategoryValueOvulationTestResult(rawValue: value).flatMap { categoryValueOvulationTestResult[$0] }
        case "pregnancyTestResult":
            HKCategoryValuePregnancyTestResult(rawValue: value).flatMap { categoryValuePregnancyTestResult[$0] }
        case "progesteroneTestResult":
            HKCategoryValueProgesteroneTestResult(rawValue: value).flatMap { categoryValueProgesteroneTestResult[$0] }
        case "cervicalMucusQuality":
            HKCategoryValueCervicalMucusQuality(rawValue: value).flatMap { categoryValueCervicalMucusQuality[$0] }
        case "contraceptive":
            HKCategoryValueContraceptive(rawValue: value).flatMap { categoryValueContraceptive[$0] }
        case "menopausalState":
            HKCategoryValueMenopausalState(rawValue: value).flatMap { categoryValueMenopausalState[$0] }
        case "abdominalCramps", "acne", "bladderIncontinence", "bloating", "breastPain", "chestTightnessOrPain", "chills", "constipation", "coughing", "diarrhea", "dizziness", "drySkin", "fainting", "fatigue", "fever", "generalizedBodyAche", "hairLoss", "headache", "heartburn", "hotFlashes", "lossOfSmell", "lossOfTaste", "lowerBackPain", "memoryLapse", "nausea", "nightSweats", "pelvicPain", "rapidPoundingOrFlutteringHeartbeat", "runnyNose", "shortnessOfBreath", "sinusCongestion", "skippedHeartbeat", "soreThroat", "vaginalDryness", "vomiting", "wheezing":
            HKCategoryValueSeverity(rawValue: value).flatMap { categoryValueSeverity[$0] }
        case "appetiteChanges":
            HKCategoryValueAppetiteChanges(rawValue: value).flatMap { categoryValueAppetiteChanges[$0] }
        case "moodChanges", "sleepChanges":
            HKCategoryValuePresence(rawValue: value).flatMap { categoryValuePresence[$0] }
        default: nil
        }
    }
}

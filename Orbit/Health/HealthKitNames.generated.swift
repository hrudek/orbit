// Generated from docs/data-bindings.json by scripts/generate-bindings.mjs. Do not edit.
import HealthKit

/// Display texts for HealthKit values, keyed by HealthKit's own enums so the compiler checks every name.
enum HealthKitNames {
    static let stateOfMindKind: [HKStateOfMind.Kind: String] = [
        HKStateOfMind.Kind.momentaryEmotion: "Emotion",
        HKStateOfMind.Kind.dailyMood: "Daily mood",
    ]

    static let stateOfMindValenceClassification: [HKStateOfMind.ValenceClassification: String] = [
        HKStateOfMind.ValenceClassification.veryUnpleasant: "very unpleasant",
        HKStateOfMind.ValenceClassification.unpleasant: "unpleasant",
        HKStateOfMind.ValenceClassification.slightlyUnpleasant: "slightly unpleasant",
        HKStateOfMind.ValenceClassification.neutral: "neutral",
        HKStateOfMind.ValenceClassification.slightlyPleasant: "slightly pleasant",
        HKStateOfMind.ValenceClassification.pleasant: "pleasant",
        HKStateOfMind.ValenceClassification.veryPleasant: "very pleasant",
    ]

    static let stateOfMindLabel: [HKStateOfMind.Label: String] = [
        HKStateOfMind.Label.amazed: "Amazed",
        HKStateOfMind.Label.amused: "Amused",
        HKStateOfMind.Label.angry: "Angry",
        HKStateOfMind.Label.annoyed: "Annoyed",
        HKStateOfMind.Label.anxious: "Anxious",
        HKStateOfMind.Label.ashamed: "Ashamed",
        HKStateOfMind.Label.brave: "Brave",
        HKStateOfMind.Label.calm: "Calm",
        HKStateOfMind.Label.confident: "Confident",
        HKStateOfMind.Label.content: "Content",
        HKStateOfMind.Label.disappointed: "Disappointed",
        HKStateOfMind.Label.discouraged: "Discouraged",
        HKStateOfMind.Label.disgusted: "Disgusted",
        HKStateOfMind.Label.drained: "Drained",
        HKStateOfMind.Label.embarrassed: "Embarrassed",
        HKStateOfMind.Label.excited: "Excited",
        HKStateOfMind.Label.frustrated: "Frustrated",
        HKStateOfMind.Label.grateful: "Grateful",
        HKStateOfMind.Label.guilty: "Guilty",
        HKStateOfMind.Label.happy: "Happy",
        HKStateOfMind.Label.hopeful: "Hopeful",
        HKStateOfMind.Label.hopeless: "Hopeless",
        HKStateOfMind.Label.indifferent: "Indifferent",
        HKStateOfMind.Label.irritated: "Irritated",
        HKStateOfMind.Label.jealous: "Jealous",
        HKStateOfMind.Label.joyful: "Joyful",
        HKStateOfMind.Label.lonely: "Lonely",
        HKStateOfMind.Label.overwhelmed: "Overwhelmed",
        HKStateOfMind.Label.passionate: "Passionate",
        HKStateOfMind.Label.peaceful: "Peaceful",
        HKStateOfMind.Label.proud: "Proud",
        HKStateOfMind.Label.relieved: "Relieved",
        HKStateOfMind.Label.sad: "Sad",
        HKStateOfMind.Label.satisfied: "Satisfied",
        HKStateOfMind.Label.scared: "Scared",
        HKStateOfMind.Label.stressed: "Stressed",
        HKStateOfMind.Label.surprised: "Surprised",
        HKStateOfMind.Label.worried: "Worried",
    ]

    static let stateOfMindAssociation: [HKStateOfMind.Association: String] = [
        HKStateOfMind.Association.community: "Community",
        HKStateOfMind.Association.currentEvents: "Current events",
        HKStateOfMind.Association.dating: "Dating",
        HKStateOfMind.Association.education: "Education",
        HKStateOfMind.Association.family: "Family",
        HKStateOfMind.Association.fitness: "Fitness",
        HKStateOfMind.Association.friends: "Friends",
        HKStateOfMind.Association.health: "Health",
        HKStateOfMind.Association.hobbies: "Hobbies",
        HKStateOfMind.Association.identity: "Identity",
        HKStateOfMind.Association.money: "Money",
        HKStateOfMind.Association.partner: "Partner",
        HKStateOfMind.Association.selfCare: "Self-care",
        HKStateOfMind.Association.spirituality: "Spirituality",
        HKStateOfMind.Association.tasks: "Tasks",
        HKStateOfMind.Association.travel: "Travel",
        HKStateOfMind.Association.weather: "Weather",
        HKStateOfMind.Association.work: "Work",
    ]

    static let electrocardiogramClassification: [HKElectrocardiogram.Classification: String] = [
        HKElectrocardiogram.Classification.sinusRhythm: "Sinus rhythm",
        HKElectrocardiogram.Classification.atrialFibrillation: "Atrial fibrillation",
        HKElectrocardiogram.Classification.inconclusiveLowHeartRate: "Inconclusive: low heart rate",
        HKElectrocardiogram.Classification.inconclusiveHighHeartRate: "Inconclusive: high heart rate",
        HKElectrocardiogram.Classification.inconclusivePoorReading: "Inconclusive: poor recording",
        HKElectrocardiogram.Classification.inconclusiveOther: "Inconclusive",
        HKElectrocardiogram.Classification.unrecognized: "Unrecognized",
    ]

    static let electrocardiogramSymptomsStatus: [HKElectrocardiogram.SymptomsStatus: String] = [
        HKElectrocardiogram.SymptomsStatus.none: "no symptoms",
        HKElectrocardiogram.SymptomsStatus.present: "symptoms",
    ]

    static let visionPrescriptionType: [HKVisionPrescriptionType: String] = [
        HKVisionPrescriptionType.glasses: "Glasses",
        HKVisionPrescriptionType.contacts: "Contact lenses",
    ]

    static let categoryValueSeverity: [HKCategoryValueSeverity: String] = [
        HKCategoryValueSeverity.unspecified: "present",
        HKCategoryValueSeverity.notPresent: "not present",
        HKCategoryValueSeverity.mild: "mild",
        HKCategoryValueSeverity.moderate: "moderate",
        HKCategoryValueSeverity.severe: "severe",
    ]

    static let categoryValuePresence: [HKCategoryValuePresence: String] = [
        HKCategoryValuePresence.present: "present",
        HKCategoryValuePresence.notPresent: "not present",
    ]

    static let categoryValueAppetiteChanges: [HKCategoryValueAppetiteChanges: String] = [
        HKCategoryValueAppetiteChanges.unspecified: "changed",
        HKCategoryValueAppetiteChanges.noChange: "no change",
        HKCategoryValueAppetiteChanges.decreased: "decreased",
        HKCategoryValueAppetiteChanges.increased: "increased",
    ]

    static let categoryValueAppleStandHour: [HKCategoryValueAppleStandHour: String] = [
        HKCategoryValueAppleStandHour.stood: "stood",
        HKCategoryValueAppleStandHour.idle: "not stood",
    ]

    static let categoryValueAppleWalkingSteadinessEvent: [HKCategoryValueAppleWalkingSteadinessEvent: String] = [
        HKCategoryValueAppleWalkingSteadinessEvent.initialLow: "low",
        HKCategoryValueAppleWalkingSteadinessEvent.initialVeryLow: "very low",
        HKCategoryValueAppleWalkingSteadinessEvent.repeatLow: "still low",
        HKCategoryValueAppleWalkingSteadinessEvent.repeatVeryLow: "still very low",
    ]

    static let categoryValueCervicalMucusQuality: [HKCategoryValueCervicalMucusQuality: String] = [
        HKCategoryValueCervicalMucusQuality.dry: "dry",
        HKCategoryValueCervicalMucusQuality.sticky: "sticky",
        HKCategoryValueCervicalMucusQuality.creamy: "creamy",
        HKCategoryValueCervicalMucusQuality.watery: "watery",
        HKCategoryValueCervicalMucusQuality.eggWhite: "egg white",
    ]

    static let categoryValueContraceptive: [HKCategoryValueContraceptive: String] = [
        HKCategoryValueContraceptive.unspecified: "unspecified",
        HKCategoryValueContraceptive.implant: "Implant",
        HKCategoryValueContraceptive.injection: "Injection",
        HKCategoryValueContraceptive.intrauterineDevice: "IUD",
        HKCategoryValueContraceptive.intravaginalRing: "vaginal ring",
        HKCategoryValueContraceptive.oral: "pill",
        HKCategoryValueContraceptive.patch: "Patch",
    ]

    static let categoryValueMenopausalState: [HKCategoryValueMenopausalState: String] = [
        HKCategoryValueMenopausalState.menopause: "Menopause",
        HKCategoryValueMenopausalState.perimenopause: "Perimenopause",
        HKCategoryValueMenopausalState.none: "none",
    ]

    static let categoryValueVaginalBleeding: [HKCategoryValueVaginalBleeding: String] = [
        HKCategoryValueVaginalBleeding.unspecified: "bleeding",
        HKCategoryValueVaginalBleeding.light: "light",
        HKCategoryValueVaginalBleeding.medium: "medium",
        HKCategoryValueVaginalBleeding.heavy: "heavy",
        HKCategoryValueVaginalBleeding.none: "none",
    ]

    static let categoryValueOvulationTestResult: [HKCategoryValueOvulationTestResult: String] = [
        HKCategoryValueOvulationTestResult.negative: "negative",
        HKCategoryValueOvulationTestResult.luteinizingHormoneSurge: "LH surge",
        HKCategoryValueOvulationTestResult.indeterminate: "indeterminate",
        HKCategoryValueOvulationTestResult.estrogenSurge: "Estrogen surge",
    ]

    static let categoryValuePregnancyTestResult: [HKCategoryValuePregnancyTestResult: String] = [
        HKCategoryValuePregnancyTestResult.negative: "negative",
        HKCategoryValuePregnancyTestResult.positive: "positive",
        HKCategoryValuePregnancyTestResult.indeterminate: "indeterminate",
    ]

    static let categoryValueProgesteroneTestResult: [HKCategoryValueProgesteroneTestResult: String] = [
        HKCategoryValueProgesteroneTestResult.negative: "negative",
        HKCategoryValueProgesteroneTestResult.positive: "positive",
        HKCategoryValueProgesteroneTestResult.indeterminate: "indeterminate",
    ]

    static let gad7AssessmentRisk: [HKGAD7Assessment.Risk: String] = [
        HKGAD7Assessment.Risk.noneToMinimal: "minimal",
        HKGAD7Assessment.Risk.mild: "mild",
        HKGAD7Assessment.Risk.moderate: "moderate",
        HKGAD7Assessment.Risk.severe: "severe",
    ]

    static let phq9AssessmentRisk: [HKPHQ9Assessment.Risk: String] = [
        HKPHQ9Assessment.Risk.noneToMinimal: "minimal",
        HKPHQ9Assessment.Risk.mild: "mild",
        HKPHQ9Assessment.Risk.moderate: "moderate",
        HKPHQ9Assessment.Risk.moderatelySevere: "moderately severe",
        HKPHQ9Assessment.Risk.severe: "severe",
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

    /// The display text of a category sample's value, for `health.<type>.latestValue`.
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

// Generated from docs/miniapp.schema.json by scripts/sync-schema.mjs. Do not edit.
export const manifestSchema = {
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "https://github.com/hrudek/orbit/docs/miniapp.schema.json",
  "title": "Orbit mini-app manifest",
  "description": "formatVersion 1, revision 1.1. See docs/miniapp-format.md.",
  "type": "object",
  "additionalProperties": false,
  "required": [
    "formatVersion",
    "id",
    "name",
    "symbol",
    "tint",
    "version",
    "dataBindings",
    "layout",
    "widgets"
  ],
  "properties": {
    "formatVersion": {
      "const": 1
    },
    "id": {
      "type": "string",
      "pattern": "^[a-z0-9][a-z0-9-]{0,63}$"
    },
    "name": {
      "type": "string",
      "minLength": 1
    },
    "symbol": {
      "$ref": "#/$defs/symbolName"
    },
    "tint": {
      "$ref": "#/$defs/color"
    },
    "version": {
      "type": "integer",
      "minimum": 1
    },
    "summary": {
      "type": "string"
    },
    "dataBindings": {
      "type": "array",
      "uniqueItems": true,
      "items": {
        "$ref": "#/$defs/dataKey"
      }
    },
    "layout": {
      "$ref": "#/$defs/node"
    },
    "widgets": {
      "type": "object",
      "additionalProperties": false,
      "properties": {
        "systemSmall": {
          "$ref": "#/$defs/node"
        },
        "systemMedium": {
          "$ref": "#/$defs/node"
        },
        "systemLarge": {
          "$ref": "#/$defs/node"
        },
        "accessoryCircular": {
          "$ref": "#/$defs/node"
        },
        "accessoryRectangular": {
          "$ref": "#/$defs/node"
        },
        "accessoryInline": {
          "$ref": "#/$defs/node"
        }
      }
    }
  },
  "$defs": {
    "dataKey": {
      "description": "A data key; see the Data keys section of docs/miniapp-format.md.",
      "anyOf": [
        {
          "enum": [
            "date.now",
            "health.steps.today",
            "health.steps.goal",
            "health.steps.progress",
            "health.steps.updated",
            "health.sleep.asleep",
            "health.sleep.inBed",
            "health.sleep.bedtime",
            "health.sleep.wakeTime",
            "health.sleep.core",
            "health.sleep.deep",
            "health.sleep.rem",
            "health.sleep.awake",
            "health.sleep.asleepAvg7d",
            "health.workout.last.type",
            "health.workout.last.start",
            "health.workout.last.end",
            "health.workout.last.duration",
            "health.workout.last.activeEnergy",
            "health.workout.last.distance",
            "health.workout.today.count",
            "health.workout.today.duration",
            "health.workout.week.count",
            "health.workout.week.duration",
            "health.workout.week.activeEnergy",
            "health.activity.move",
            "health.activity.moveGoal",
            "health.activity.moveTime",
            "health.activity.moveTimeGoal",
            "health.activity.moveProgress",
            "health.activity.exercise",
            "health.activity.exerciseGoal",
            "health.activity.stand",
            "health.activity.standGoal",
            "health.characteristic.dateOfBirth",
            "health.characteristic.age",
            "health.characteristic.biologicalSex",
            "health.characteristic.bloodType",
            "health.characteristic.fitzpatrickSkinType",
            "health.characteristic.wheelchairUse",
            "health.characteristic.activityMoveMode",
            "health.stateOfMind.latest.valence",
            "health.stateOfMind.latest.feeling",
            "health.stateOfMind.latest.kind",
            "health.stateOfMind.latest.labels",
            "health.stateOfMind.latest.associations",
            "health.stateOfMind.latest.date",
            "health.stateOfMind.count7d",
            "health.stateOfMind.valenceAvg7d",
            "health.gad7.score",
            "health.gad7.risk",
            "health.gad7.date",
            "health.phq9.score",
            "health.phq9.risk",
            "health.phq9.date",
            "health.ecg.latest.classification",
            "health.ecg.latest.averageHeartRate",
            "health.ecg.latest.symptoms",
            "health.ecg.latest.date",
            "health.ecg.count7d",
            "health.audiogram.latestDate",
            "health.heartbeatSeries.latestDate",
            "health.medications.active.count",
            "health.medications.active.names",
            "health.medications.today.scheduled",
            "health.medications.today.taken",
            "health.medications.today.skipped",
            "health.medications.today.missed",
            "health.medications.lastTaken.name",
            "health.medications.lastTaken.date",
            "health.visionPrescription.latest.type",
            "health.visionPrescription.latest.issued",
            "health.visionPrescription.latest.expires",
            "calendar.next.title",
            "calendar.next.start",
            "calendar.next.end",
            "calendar.next.location",
            "calendar.next.calendar",
            "calendar.next.color",
            "calendar.next2.title",
            "calendar.next2.start",
            "calendar.next2.end",
            "calendar.next2.location",
            "calendar.next2.calendar",
            "calendar.next2.color",
            "calendar.next3.title",
            "calendar.next3.start",
            "calendar.next3.end",
            "calendar.next3.location",
            "calendar.next3.calendar",
            "calendar.next3.color",
            "calendar.today.count",
            "calendar.today.remaining",
            "calendar.tomorrow.count",
            "calendar.freeUntil",
            "calendar.busyUntil",
            "reminders.open.count",
            "reminders.today.count",
            "reminders.overdue.count",
            "reminders.next.title",
            "reminders.next.due",
            "reminders.next.list",
            "reminders.next2.title",
            "reminders.next2.due",
            "reminders.next2.list",
            "reminders.next3.title",
            "reminders.next3.due",
            "reminders.next3.list",
            "contacts.birthdays.count",
            "contacts.birthdays.next.name",
            "contacts.birthdays.next.date",
            "contacts.birthdays.next.days",
            "contacts.birthdays.next.age",
            "contacts.birthdays.next2.name",
            "contacts.birthdays.next2.date",
            "contacts.birthdays.next2.days",
            "contacts.birthdays.next2.age",
            "contacts.birthdays.next3.name",
            "contacts.birthdays.next3.date",
            "contacts.birthdays.next3.days",
            "contacts.birthdays.next3.age",
            "location.place",
            "location.name",
            "location.latitude",
            "location.longitude",
            "location.updated",
            "weather.temperature",
            "weather.condition",
            "weather.symbol",
            "weather.code",
            "weather.high",
            "weather.low",
            "weather.precipitation",
            "weather.sunrise",
            "weather.sunset",
            "weather.updated",
            "motion.activity",
            "motion.activity.symbol",
            "motion.updated",
            "device.battery.level",
            "device.battery.state",
            "device.battery.charging"
          ]
        },
        {
          "type": "string",
          "pattern": "^health\\.(stepCount|distanceWalkingRunning|distanceCycling|distanceWheelchair|distanceSwimming|distanceDownhillSnowSports|distanceRowing|distancePaddleSports|distanceCrossCountrySkiing|distanceSkatingSports|flightsClimbed|nikeFuel|pushCount|swimmingStrokeCount|activeEnergyBurned|basalEnergyBurned|appleExerciseTime|appleMoveTime|appleStandTime|timeInDaylight|insulinDelivery|numberOfAlcoholicBeverages|inhalerUsage|numberOfTimesFallen|dietaryEnergyConsumed|dietaryWater|dietaryCaffeine|dietaryProtein|dietaryCarbohydrates|dietaryFiber|dietarySugar|dietaryFatTotal|dietaryFatSaturated|dietaryFatMonounsaturated|dietaryFatPolyunsaturated|dietaryCholesterol|dietarySodium|dietaryPotassium|dietaryCalcium|dietaryIron|dietaryMagnesium|dietaryPhosphorus|dietaryZinc|dietaryCopper|dietaryManganese|dietaryChloride|dietarySelenium|dietaryIodine|dietaryChromium|dietaryMolybdenum|dietaryVitaminA|dietaryVitaminB6|dietaryVitaminB12|dietaryVitaminC|dietaryVitaminD|dietaryVitaminE|dietaryVitaminK|dietaryThiamin|dietaryRiboflavin|dietaryNiacin|dietaryPantothenicAcid|dietaryFolate|dietaryBiotin)\\.(today|yesterday|sum7d|avg7d)$"
        },
        {
          "type": "string",
          "pattern": "^health\\.(vo2Max|walkingSpeed|walkingStepLength|walkingAsymmetryPercentage|walkingDoubleSupportPercentage|appleWalkingSteadiness|sixMinuteWalkTestDistance|stairAscentSpeed|stairDescentSpeed|runningSpeed|runningStrideLength|runningPower|runningGroundContactTime|runningVerticalOscillation|cyclingSpeed|cyclingPower|cyclingFunctionalThresholdPower|cyclingCadence|crossCountrySkiingSpeed|paddleSportsSpeed|rowingSpeed|physicalEffort|workoutEffortScore|estimatedWorkoutEffortScore|underwaterDepth|waterTemperature|height|bodyMass|bodyMassIndex|leanBodyMass|bodyFatPercentage|waistCircumference|bodyTemperature|basalBodyTemperature|appleSleepingWristTemperature|heartRate|restingHeartRate|walkingHeartRateAverage|heartRateVariabilitySDNN|heartRateVariabilityRMSSD|heartRateRecoveryOneMinute|atrialFibrillationBurden|oxygenSaturation|respiratoryRate|bloodPressureSystolic|bloodPressureDiastolic|bloodGlucose|bloodAlcoholContent|electrodermalActivity|forcedExpiratoryVolume1|forcedVitalCapacity|peakExpiratoryFlowRate|peripheralPerfusionIndex|appleSleepingBreathingDisturbances|environmentalAudioExposure|headphoneAudioExposure|environmentalSoundReduction|uvExposure)\\.(latest|latestDate|todayAvg|todayMin|todayMax|avg7d|min7d|max7d)$"
        },
        {
          "type": "string",
          "pattern": "^health\\.(appleStandHour|mindfulSession|handwashingEvent|toothbrushingEvent|highHeartRateEvent|lowHeartRateEvent|irregularHeartRhythmEvent|lowCardioFitnessEvent|appleWalkingSteadinessEvent|environmentalAudioExposureEvent|headphoneAudioExposureEvent|sleepApneaEvent|hypertensionEvent|menstrualFlow|intermenstrualBleeding|infrequentMenstrualCycles|irregularMenstrualCycles|persistentIntermenstrualBleeding|prolongedMenstrualPeriods|ovulationTestResult|pregnancyTestResult|progesteroneTestResult|cervicalMucusQuality|sexualActivity|contraceptive|pregnancy|lactation|bleedingAfterPregnancy|bleedingDuringPregnancy|menopausalState|bleedingAfterMenopause|abdominalCramps|acne|appetiteChanges|bladderIncontinence|bloating|breastPain|chestTightnessOrPain|chills|constipation|coughing|diarrhea|dizziness|drySkin|fainting|fatigue|fever|generalizedBodyAche|hairLoss|headache|heartburn|hotFlashes|lossOfSmell|lossOfTaste|lowerBackPain|memoryLapse|moodChanges|nausea|nightSweats|pelvicPain|rapidPoundingOrFlutteringHeartbeat|runnyNose|shortnessOfBreath|sinusCongestion|skippedHeartbeat|sleepChanges|soreThroat|vaginalDryness|vomiting|wheezing)\\.(countToday|count7d|durationToday|duration7d|latestDate)$"
        },
        {
          "type": "string",
          "pattern": "^health\\.(appleStandHour|appleWalkingSteadinessEvent|menstrualFlow|ovulationTestResult|pregnancyTestResult|progesteroneTestResult|cervicalMucusQuality|contraceptive|bleedingAfterPregnancy|bleedingDuringPregnancy|menopausalState|bleedingAfterMenopause|abdominalCramps|acne|appetiteChanges|bladderIncontinence|bloating|breastPain|chestTightnessOrPain|chills|constipation|coughing|diarrhea|dizziness|drySkin|fainting|fatigue|fever|generalizedBodyAche|hairLoss|headache|heartburn|hotFlashes|lossOfSmell|lossOfTaste|lowerBackPain|memoryLapse|moodChanges|nausea|nightSweats|pelvicPain|rapidPoundingOrFlutteringHeartbeat|runnyNose|shortnessOfBreath|sinusCongestion|skippedHeartbeat|sleepChanges|soreThroat|vaginalDryness|vomiting|wheezing)\\.(latestValue)$"
        }
      ]
    },
    "numericKey": {
      "description": "A data key that holds a number.",
      "anyOf": [
        {
          "enum": [
            "health.steps.today",
            "health.steps.goal",
            "health.steps.progress",
            "health.sleep.asleep",
            "health.sleep.inBed",
            "health.sleep.core",
            "health.sleep.deep",
            "health.sleep.rem",
            "health.sleep.awake",
            "health.sleep.asleepAvg7d",
            "health.workout.last.duration",
            "health.workout.last.activeEnergy",
            "health.workout.last.distance",
            "health.workout.today.count",
            "health.workout.today.duration",
            "health.workout.week.count",
            "health.workout.week.duration",
            "health.workout.week.activeEnergy",
            "health.activity.move",
            "health.activity.moveGoal",
            "health.activity.moveTime",
            "health.activity.moveTimeGoal",
            "health.activity.moveProgress",
            "health.activity.exercise",
            "health.activity.exerciseGoal",
            "health.activity.stand",
            "health.activity.standGoal",
            "health.characteristic.age",
            "health.stateOfMind.latest.valence",
            "health.stateOfMind.count7d",
            "health.stateOfMind.valenceAvg7d",
            "health.gad7.score",
            "health.phq9.score",
            "health.ecg.latest.averageHeartRate",
            "health.ecg.count7d",
            "health.medications.active.count",
            "health.medications.today.scheduled",
            "health.medications.today.taken",
            "health.medications.today.skipped",
            "health.medications.today.missed",
            "calendar.today.count",
            "calendar.today.remaining",
            "calendar.tomorrow.count",
            "reminders.open.count",
            "reminders.today.count",
            "reminders.overdue.count",
            "contacts.birthdays.count",
            "contacts.birthdays.next.days",
            "contacts.birthdays.next.age",
            "contacts.birthdays.next2.days",
            "contacts.birthdays.next2.age",
            "contacts.birthdays.next3.days",
            "contacts.birthdays.next3.age",
            "location.latitude",
            "location.longitude",
            "weather.temperature",
            "weather.code",
            "weather.high",
            "weather.low",
            "weather.precipitation",
            "device.battery.level",
            "device.battery.charging"
          ]
        },
        {
          "type": "string",
          "pattern": "^health\\.(stepCount|distanceWalkingRunning|distanceCycling|distanceWheelchair|distanceSwimming|distanceDownhillSnowSports|distanceRowing|distancePaddleSports|distanceCrossCountrySkiing|distanceSkatingSports|flightsClimbed|nikeFuel|pushCount|swimmingStrokeCount|activeEnergyBurned|basalEnergyBurned|appleExerciseTime|appleMoveTime|appleStandTime|timeInDaylight|insulinDelivery|numberOfAlcoholicBeverages|inhalerUsage|numberOfTimesFallen|dietaryEnergyConsumed|dietaryWater|dietaryCaffeine|dietaryProtein|dietaryCarbohydrates|dietaryFiber|dietarySugar|dietaryFatTotal|dietaryFatSaturated|dietaryFatMonounsaturated|dietaryFatPolyunsaturated|dietaryCholesterol|dietarySodium|dietaryPotassium|dietaryCalcium|dietaryIron|dietaryMagnesium|dietaryPhosphorus|dietaryZinc|dietaryCopper|dietaryManganese|dietaryChloride|dietarySelenium|dietaryIodine|dietaryChromium|dietaryMolybdenum|dietaryVitaminA|dietaryVitaminB6|dietaryVitaminB12|dietaryVitaminC|dietaryVitaminD|dietaryVitaminE|dietaryVitaminK|dietaryThiamin|dietaryRiboflavin|dietaryNiacin|dietaryPantothenicAcid|dietaryFolate|dietaryBiotin)\\.(today|yesterday|sum7d|avg7d)$"
        },
        {
          "type": "string",
          "pattern": "^health\\.(vo2Max|walkingSpeed|walkingStepLength|walkingAsymmetryPercentage|walkingDoubleSupportPercentage|appleWalkingSteadiness|sixMinuteWalkTestDistance|stairAscentSpeed|stairDescentSpeed|runningSpeed|runningStrideLength|runningPower|runningGroundContactTime|runningVerticalOscillation|cyclingSpeed|cyclingPower|cyclingFunctionalThresholdPower|cyclingCadence|crossCountrySkiingSpeed|paddleSportsSpeed|rowingSpeed|physicalEffort|workoutEffortScore|estimatedWorkoutEffortScore|underwaterDepth|waterTemperature|height|bodyMass|bodyMassIndex|leanBodyMass|bodyFatPercentage|waistCircumference|bodyTemperature|basalBodyTemperature|appleSleepingWristTemperature|heartRate|restingHeartRate|walkingHeartRateAverage|heartRateVariabilitySDNN|heartRateVariabilityRMSSD|heartRateRecoveryOneMinute|atrialFibrillationBurden|oxygenSaturation|respiratoryRate|bloodPressureSystolic|bloodPressureDiastolic|bloodGlucose|bloodAlcoholContent|electrodermalActivity|forcedExpiratoryVolume1|forcedVitalCapacity|peakExpiratoryFlowRate|peripheralPerfusionIndex|appleSleepingBreathingDisturbances|environmentalAudioExposure|headphoneAudioExposure|environmentalSoundReduction|uvExposure)\\.(latest|todayAvg|todayMin|todayMax|avg7d|min7d|max7d)$"
        },
        {
          "type": "string",
          "pattern": "^health\\.(appleStandHour|mindfulSession|handwashingEvent|toothbrushingEvent|highHeartRateEvent|lowHeartRateEvent|irregularHeartRhythmEvent|lowCardioFitnessEvent|appleWalkingSteadinessEvent|environmentalAudioExposureEvent|headphoneAudioExposureEvent|sleepApneaEvent|hypertensionEvent|menstrualFlow|intermenstrualBleeding|infrequentMenstrualCycles|irregularMenstrualCycles|persistentIntermenstrualBleeding|prolongedMenstrualPeriods|ovulationTestResult|pregnancyTestResult|progesteroneTestResult|cervicalMucusQuality|sexualActivity|contraceptive|pregnancy|lactation|bleedingAfterPregnancy|bleedingDuringPregnancy|menopausalState|bleedingAfterMenopause|abdominalCramps|acne|appetiteChanges|bladderIncontinence|bloating|breastPain|chestTightnessOrPain|chills|constipation|coughing|diarrhea|dizziness|drySkin|fainting|fatigue|fever|generalizedBodyAche|hairLoss|headache|heartburn|hotFlashes|lossOfSmell|lossOfTaste|lowerBackPain|memoryLapse|moodChanges|nausea|nightSweats|pelvicPain|rapidPoundingOrFlutteringHeartbeat|runnyNose|shortnessOfBreath|sinusCongestion|skippedHeartbeat|sleepChanges|soreThroat|vaginalDryness|vomiting|wheezing)\\.(countToday|count7d|durationToday|duration7d)$"
        }
      ]
    },
    "operand": {
      "description": "A number is a constant, a string is a numeric data key.",
      "oneOf": [
        {
          "type": "number"
        },
        {
          "$ref": "#/$defs/numericKey"
        }
      ]
    },
    "template": {
      "description": "Literal text; {key} or {key:format} inserts a data value; {{ and }} are literal braces.",
      "type": "string"
    },
    "symbolName": {
      "type": "string",
      "minLength": 1,
      "description": "An SF Symbol name."
    },
    "color": {
      "oneOf": [
        {
          "enum": [
            "tint",
            "primary",
            "secondary",
            "tertiary",
            "red",
            "orange",
            "yellow",
            "green",
            "mint",
            "teal",
            "cyan",
            "blue",
            "indigo",
            "purple",
            "pink",
            "brown",
            "gray",
            "white",
            "black"
          ]
        },
        {
          "type": "string",
          "pattern": "^#[0-9A-Fa-f]{6}$"
        }
      ]
    },
    "format": {
      "enum": [
        "plain",
        "number",
        "decimal",
        "percent",
        "time",
        "date",
        "weekday",
        "duration",
        "unit"
      ]
    },
    "textStyle": {
      "enum": [
        "largeTitle",
        "title",
        "title2",
        "title3",
        "headline",
        "subheadline",
        "body",
        "callout",
        "footnote",
        "caption",
        "caption2"
      ]
    },
    "weight": {
      "enum": [
        "regular",
        "medium",
        "semibold",
        "bold",
        "heavy",
        "black"
      ]
    },
    "alignment": {
      "enum": [
        "leading",
        "center",
        "trailing",
        "top",
        "bottom",
        "topLeading",
        "topTrailing",
        "bottomLeading",
        "bottomTrailing"
      ]
    },
    "length": {
      "type": "number",
      "minimum": 0
    },
    "node": {
      "oneOf": [
        {
          "$ref": "#/$defs/stack"
        },
        {
          "$ref": "#/$defs/text"
        },
        {
          "$ref": "#/$defs/number"
        },
        {
          "$ref": "#/$defs/meter"
        },
        {
          "$ref": "#/$defs/gauge"
        },
        {
          "$ref": "#/$defs/symbol"
        },
        {
          "$ref": "#/$defs/spacer"
        },
        {
          "$ref": "#/$defs/divider"
        }
      ]
    },
    "stack": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "children"
      ],
      "properties": {
        "type": {
          "enum": [
            "vstack",
            "hstack",
            "zstack"
          ]
        },
        "children": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/node"
          }
        },
        "spacing": {
          "$ref": "#/$defs/length"
        },
        "alignment": {
          "$ref": "#/$defs/alignment"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/color"
        },
        "expand": {
          "type": "boolean"
        }
      }
    },
    "text": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "text"
      ],
      "properties": {
        "type": {
          "const": "text"
        },
        "text": {
          "$ref": "#/$defs/template"
        },
        "style": {
          "$ref": "#/$defs/textStyle"
        },
        "weight": {
          "$ref": "#/$defs/weight"
        },
        "alignment": {
          "$ref": "#/$defs/alignment"
        },
        "lineLimit": {
          "type": "integer",
          "minimum": 1
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/color"
        },
        "expand": {
          "type": "boolean"
        }
      }
    },
    "number": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "value"
      ],
      "properties": {
        "type": {
          "const": "number"
        },
        "value": {
          "$ref": "#/$defs/operand"
        },
        "format": {
          "$ref": "#/$defs/format"
        },
        "style": {
          "$ref": "#/$defs/textStyle"
        },
        "weight": {
          "$ref": "#/$defs/weight"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/color"
        },
        "expand": {
          "type": "boolean"
        }
      }
    },
    "meter": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "value",
        "goal"
      ],
      "properties": {
        "type": {
          "enum": [
            "ring",
            "progress"
          ]
        },
        "value": {
          "$ref": "#/$defs/operand"
        },
        "goal": {
          "$ref": "#/$defs/operand"
        },
        "lineWidth": {
          "$ref": "#/$defs/length",
          "description": "ring only"
        },
        "size": {
          "$ref": "#/$defs/length",
          "description": "ring only"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/color"
        },
        "expand": {
          "type": "boolean"
        }
      }
    },
    "gauge": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "value",
        "goal"
      ],
      "properties": {
        "type": {
          "const": "gauge"
        },
        "value": {
          "$ref": "#/$defs/operand"
        },
        "goal": {
          "$ref": "#/$defs/operand"
        },
        "text": {
          "$ref": "#/$defs/template"
        },
        "symbol": {
          "$ref": "#/$defs/symbolName"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/color"
        },
        "expand": {
          "type": "boolean"
        }
      }
    },
    "symbol": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "name"
      ],
      "properties": {
        "type": {
          "const": "symbol"
        },
        "name": {
          "$ref": "#/$defs/symbolName"
        },
        "style": {
          "$ref": "#/$defs/textStyle"
        },
        "size": {
          "$ref": "#/$defs/length"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/color"
        },
        "expand": {
          "type": "boolean"
        }
      }
    },
    "spacer": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type"
      ],
      "properties": {
        "type": {
          "const": "spacer"
        },
        "minLength": {
          "$ref": "#/$defs/length"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/color"
        },
        "expand": {
          "type": "boolean"
        }
      }
    },
    "divider": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type"
      ],
      "properties": {
        "type": {
          "const": "divider"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/color"
        },
        "expand": {
          "type": "boolean"
        }
      }
    }
  }
} as const;

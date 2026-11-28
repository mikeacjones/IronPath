import Foundation
import Testing
@testable import IronPath

// MARK: - Fixtures

private let lbsPlates: [AvailablePlate] = [45, 35, 25, 10, 5, 2.5].map { AvailablePlate(weight: $0) }
private let kgPlates: [AvailablePlate] = [25, 20, 15, 10, 5, 2.5, 1.25].map { AvailablePlate(weight: $0) }

private func makeProfile(
    unit: WeightUnit = .pounds,
    plates: [AvailablePlate]? = nil,
    bar: Double? = nil,
    customBar: Double = 0,
    dumbbellIncrement: Double? = nil,
    dumbbells: Set<Double>? = nil,
    cable: CableMachineConfig? = nil,
    exercisePlates: [String: [AvailablePlate]] = [:],
    machineWeights: [String: Double] = [:],
    singleSided: [String: Bool] = [:]
) -> GymProfile {
    GymProfile(
        name: "Test Gym",
        availableEquipment: Set(Equipment.allCases),
        preferredWeightUnit: unit,
        defaultCableConfig: cable ?? .defaultConfigForUnit(unit),
        dumbbellIncrement: dumbbellIncrement ?? GymProfile.defaultDumbbellIncrement(for: unit),
        dumbbellMinWeight: GymProfile.defaultDumbbellMinWeight(for: unit),
        dumbbellMaxWeight: GymProfile.defaultDumbbellMaxWeight(for: unit),
        availableDumbbells: dumbbells,
        defaultAvailablePlates: plates ?? (unit == .kilograms ? kgPlates : lbsPlates),
        exercisePlateConfigs: exercisePlates,
        selectedBarWeight: bar ?? GymProfile.defaultBarWeight(for: unit),
        customBarWeight: customBar,
        exerciseMachineWeights: machineWeights,
        exerciseSingleSided: singleSided
    )
}

private let us = Locale(identifier: "en_US")
private let germany = Locale(identifier: "de_DE")

private func load(_ profile: GymProfile, unit: WeightUnit? = nil, locale: Locale = us) -> EquipmentLoad {
    EquipmentLoad(profile: profile, unit: unit ?? profile.preferredWeightUnit, locale: locale)
}

// MARK: - Tests

struct EquipmentLoadTests {

    // MARK: Plate-loaded

    /// Greedy filling took a 45 first and then could not finish 25 with 35s, so it rejected
    /// 185 even though two 35s per side make it exactly.
    @Test
    func twoThirtyFivesPerSideWithNoTwentyFivesIsLoadable() {
        let profile = makeProfile(plates: [AvailablePlate(weight: 45), AvailablePlate(weight: 35)])
        let station = load(profile).on(.barbell)

        #expect(station.isLoadable(185))
        #expect(station.breakdown(of: 185) == .plates(
            base: 45,
            perSide: [EquipmentLoad.PlateCount(plate: 35, count: 2)],
            singleSided: false
        ))
        #expect(station.nearest(to: 185) == 185)
    }

    @Test
    func defaultPlatesBreakdownIsHeaviestFirst() {
        let station = load(makeProfile()).on(.barbell)

        #expect(station.breakdown(of: 225) == .plates(
            base: 45,
            perSide: [EquipmentLoad.PlateCount(plate: 45, count: 2)],
            singleSided: false
        ))
        #expect(station.breakdown(of: 195) == .plates(
            base: 45,
            perSide: [EquipmentLoad.PlateCount(plate: 45, count: 1), EquipmentLoad.PlateCount(plate: 25, count: 1), EquipmentLoad.PlateCount(plate: 5, count: 1)],
            singleSided: false
        ))
        #expect(station.breakdown(of: 46) == nil)
    }

    @Test
    func limitedPlateCountsRestrictLoadableWeights() {
        // One 45 and two 20s per side: per side 45, 20, 40, 65, 85 are possible; 90 is not.
        let plates = [AvailablePlate(weight: 45, count: 1), AvailablePlate(weight: 20, count: 2)]
        let station = load(makeProfile(plates: plates)).on(.barbell)

        #expect(station.isLoadable(45 + 2 * 85))
        #expect(!station.isLoadable(45 + 2 * 90))
        #expect(station.isLoadable(45 + 2 * 65))
        #expect(station.nearest(to: 45 + 2 * 90) == 45 + 2 * 85)
        // Nothing above the plates on hand.
        #expect(station.next(above: 215) == nil)
    }

    @Test
    func weightsBelowTheBarAreNotLoadable() {
        let station = load(makeProfile()).on(.barbell)

        #expect(!station.isLoadable(20))
        #expect(station.nearest(to: 20) == 45)
        #expect(station.isLoadable(45))
        #expect(station.next(below: 45) == nil)
        #expect(station.next(above: 45) == 50)
    }

    @Test
    func singleSidedExerciseLoadsPlatesOnOneSide() {
        let profile = makeProfile(machineWeights: ["T-Bar Row": 20], singleSided: ["T-Bar Row": true])
        let station = load(profile).on(.barbell, exercise: "T-Bar Row")

        #expect(station.baseWeight == 20)
        #expect(station.breakdown(of: 65) == .plates(
            base: 20,
            perSide: [EquipmentLoad.PlateCount(plate: 45, count: 1)],
            singleSided: true
        ))
        // The same plates on a two-sided bar make 110.
        #expect(station.next(above: 65) == 67.5)
    }

    @Test
    func perExercisePlatesAndSledWeightOverrideDefaults() {
        let profile = makeProfile(
            exercisePlates: ["Leg Press": [AvailablePlate(weight: 45)]],
            machineWeights: ["Leg Press": 100]
        )
        let configured = load(profile).on(.legPress, exercise: "Leg Press")
        let other = load(profile).on(.legPress, exercise: "Hack Squat")

        #expect(configured.baseWeight == 100)
        #expect(configured.isLoadable(190))
        #expect(!configured.isLoadable(195))
        // 100 and 190 are the neighbours of 150; 190 is closer.
        #expect(configured.nearest(to: 150) == 190)

        #expect(other.baseWeight == 0)
        #expect(other.isLoadable(5))
    }

    @Test
    func customBarWeightIsUsedWhenSelected() {
        let profile = makeProfile(bar: GymSettings.customBarWeightTag, customBar: 33)
        let station = load(profile).on(.barbell)

        #expect(station.baseWeight == 33)
        #expect(station.isLoadable(33))
        #expect(station.nearest(to: 30) == 33)
        #expect(station.isLoadable(33 + 2 * 45))
    }

    @Test
    func baseWeightPerEquipment() {
        let pounds = load(makeProfile())
        #expect(pounds.on(.barbell).baseWeight == 45)
        #expect(pounds.on(.squat).baseWeight == 45)
        #expect(pounds.on(.trapBar).baseWeight == 45)
        #expect(pounds.on(.smithMachine).baseWeight == 20)
        #expect(pounds.on(.legPress).baseWeight == 0)
        #expect(pounds.on(.dumbbells).baseWeight == nil)
        #expect(pounds.on(.cables).baseWeight == nil)

        let kilograms = load(makeProfile(unit: .kilograms))
        #expect(kilograms.on(.barbell).baseWeight == 20)
        #expect(kilograms.on(.smithMachine).baseWeight == 10)
    }

    @Test
    func plateChangeAddsOnlyTheMissingPlates() {
        let station = load(makeProfile()).on(.barbell)

        #expect(station.plateChange(from: 135, to: 185) == [EquipmentLoad.PlateCount(plate: 25, count: 1)])
        #expect(station.plateChange(from: 185, to: 135) == [EquipmentLoad.PlateCount(plate: 25, count: -1)])
        #expect(station.plateChange(from: 135, to: 135) == nil)
        #expect(station.plateChange(from: 135, to: 136) == nil)
        #expect(load(makeProfile()).on(.dumbbells).plateChange(from: 10, to: 20) == nil)
    }

    @Test
    func plateChangeTakesPlatesOffWhenAddingNeedsAReshuffle() {
        // Only 45s and 35s: going from one 45 per side to two 35s per side swaps plates.
        let profile = makeProfile(plates: [AvailablePlate(weight: 45), AvailablePlate(weight: 35)])
        let station = load(profile).on(.barbell)

        #expect(station.plateChange(from: 135, to: 185) == [
            EquipmentLoad.PlateCount(plate: 45, count: -1),
            EquipmentLoad.PlateCount(plate: 35, count: 2)
        ])
    }

    // MARK: Units

    @Test
    func unitInEffectIsTheWorkoutsUnitElseTheProfilesUnit() {
        let profile = makeProfile(unit: .pounds)
        let kilogramWorkout = Workout(name: "Pull", exercises: [], weightUnit: .kilograms)

        #expect(EquipmentLoad(profile: profile, locale: us).unit == .pounds)
        #expect(EquipmentLoad(profile: profile, workout: nil, locale: us).unit == .pounds)
        #expect(EquipmentLoad(profile: profile, workout: kilogramWorkout, locale: us).unit == .kilograms)
        #expect(EquipmentLoad(profile: makeProfile(unit: .kilograms), workout: kilogramWorkout, locale: us).unit == .kilograms)
        #expect(EquipmentLoad(profile: profile, unit: .kilograms, locale: us).unit == .kilograms)
    }

    @Test
    func poundEquipmentIsLoadableInKilogramsAtDisplayPrecision() {
        // A 45 lb bar and 45 lb plates seen in kg: 45 lb is 20.41 kg.
        let station = load(makeProfile(unit: .pounds), unit: .kilograms).on(.barbell)

        #expect(station.baseWeight.map { abs($0 - 20.41164) < 0.001 } == true)
        #expect(station.isLoadable(20.41))
        #expect(!station.isLoadable(20))
        // 135 lb is 61.23 kg.
        #expect(station.isLoadable(61.23))
        #expect(station.isLoadable(station.nearest(to: 61)))
    }

    @Test
    func kilogramEquipmentShowsValuesLikeNinetyNinePointTwoOneInPounds() {
        // 20 kg bar with 10 and 2.5 kg plates per side makes 45 kg, which is 99.21 lbs.
        let station = load(makeProfile(unit: .kilograms), unit: .pounds).on(.barbell)

        #expect(station.isLoadable(99.21))
        #expect(station.nearest(to: 99) == station.nearest(to: 99.21))
        #expect(!station.isLoadable(100))
        let reader = load(makeProfile(unit: .kilograms), unit: .pounds)
        #expect(reader.text(99.21) == "99.21 lbs")
        // Show and read round trip keeps the weight loadable.
        let shown = reader.text(station.nearest(to: 99), showingUnit: false)
        #expect(reader.weight(from: shown).map(station.isLoadable) == true)
    }

    @Test
    func weightFromOtherUnitConvertsIntoTheUnitInEffect() {
        let kilograms = load(makeProfile(), unit: .kilograms)
        #expect(abs(kilograms.weight(100, from: .pounds) - 45.3592) < 0.0001)
        #expect(kilograms.weight(100, from: .kilograms) == 100)
        #expect(abs(load(makeProfile()).weight(100, from: .kilograms) - 220.462) < 0.0001)
    }

    // MARK: Dumbbells, cables, kettlebells, unconstrained

    @Test
    func dumbbellRangeUsesMinMaxAndIncrement() {
        let station = load(makeProfile()).on(.dumbbells)

        #expect(station.isConstrained)
        #expect(station.isLoadable(5))
        #expect(station.isLoadable(120))
        #expect(!station.isLoadable(122.5))
        #expect(station.nearest(to: 52) == 50)
        #expect(station.nearest(to: 200) == 120)
        #expect(station.nearest(to: 1) == 5)
        #expect(station.next(above: 120) == nil)
        #expect(station.next(above: 50) == 55)
        #expect(station.next(below: 50) == 45)
        #expect(station.breakdown(of: 50) == .fixed)
        #expect(station.breakdown(of: 52) == nil)
    }

    @Test
    func explicitDumbbellSetOverridesTheRange() {
        let station = load(makeProfile(dumbbells: [10, 12.5, 20])).on(.dumbbells)

        #expect(station.isLoadable(12.5))
        #expect(!station.isLoadable(15))
        #expect(station.nearest(to: 16) == 12.5)
        #expect(station.next(above: 12.5) == 20)
        #expect(station.next(below: 10) == nil)
        #expect(station.nearby(12, count: 7) == [10, 12.5, 20])
    }

    @Test
    func tieRoundsToTheLowerWeight() {
        let station = load(makeProfile(dumbbells: [10, 20])).on(.dumbbells)
        #expect(station.nearest(to: 15) == 10)

        let range = load(makeProfile()).on(.dumbbells)
        #expect(range.nearest(to: 52.5) == 50)
        #expect(range.nearest(to: 52.6) == 55)
    }

    @Test
    func cableStackWithFreeWeights() {
        let config = CableMachineConfig(
            name: "Stack",
            plateTiers: [CableMachineConfig.PlateTier(plateWeight: 10, plateCount: 5)],
            freeWeights: [CableMachineConfig.FreeWeight(weight: 2.5, count: 1)]
        )
        let station = load(makeProfile(cable: config)).on(.cables)

        #expect(station.isLoadable(0))
        #expect(station.isLoadable(10))
        #expect(station.isLoadable(12.5))
        #expect(station.isLoadable(52.5))
        #expect(!station.isLoadable(5))
        #expect(!station.isLoadable(55))
        #expect(station.breakdown(of: 12.5) == .stack(pin: 1, pinWeight: 10, freeWeight: 2.5))
        #expect(station.breakdown(of: 30) == .stack(pin: 3, pinWeight: 30, freeWeight: 0))
        #expect(station.nearest(to: 5) == 2.5)
        #expect(station.nearest(to: 60) == 52.5)
        #expect(station.nearby(25, count: 3).count == 3)
    }

    @Test
    func perExerciseCableConfigOverridesTheDefault() {
        let heavy = CableMachineConfig(name: "Heavy", plateTiers: [CableMachineConfig.PlateTier(plateWeight: 20, plateCount: 4)])
        var profile = makeProfile()
        profile.cableMachineConfigs["Lat Pulldown"] = heavy
        let current = load(profile)

        #expect(current.on(.cables, exercise: "Lat Pulldown").isLoadable(60))
        #expect(!current.on(.cables, exercise: "Lat Pulldown").isLoadable(65))
        #expect(current.on(.cables, exercise: "Face Pull").isLoadable(65))
        #expect(current.on(.cables).isLoadable(65))
    }

    @Test
    func kettlebellsUseABuiltInStandardSetInTheUnitInEffect() {
        let pounds = load(makeProfile()).on(.kettlebells)
        #expect(pounds.isConstrained)
        #expect(pounds.nearest(to: 22) == 20)
        #expect(pounds.nearest(to: 65) == 60)
        #expect(pounds.isLoadable(35))
        #expect(!pounds.isLoadable(36))

        let kilograms = load(makeProfile(unit: .kilograms)).on(.kettlebells)
        #expect(kilograms.nearest(to: 17) == 16)
        #expect(kilograms.nearest(to: 18) == 16)
        #expect(kilograms.nearest(to: 19) == 20)

        // Used as they are in the unit in effect, not converted from the profile's unit.
        #expect(load(makeProfile(unit: .pounds), unit: .kilograms).on(.kettlebells).isLoadable(16))
    }

    @Test
    func equipmentWithNoDataIsUnconstrained() {
        let station = load(makeProfile()).on(.bench)

        #expect(!station.isConstrained)
        #expect(station.isLoadable(0))
        #expect(station.isLoadable(37.3))
        #expect(!station.isLoadable(-1))
        #expect(station.nearest(to: 37.3) == 37.3)
        #expect(station.next(above: 10) == nil)
        #expect(station.nearby(37.3) == [37.3])
        #expect(station.breakdown(of: 37.3) == .fixed)
    }

    // MARK: nearest is always loadable

    @Test
    func nearestIsAlwaysLoadableForEveryRuleAndUnitPair() {
        let limitedPlates = [AvailablePlate(weight: 45, count: 2), AvailablePlate(weight: 10, count: 3), AvailablePlate(weight: 2.5, count: 2)]
        let cable = CableMachineConfig(
            name: "Stack",
            plateTiers: [CableMachineConfig.PlateTier(plateWeight: 9, plateCount: 6), CableMachineConfig.PlateTier(plateWeight: 12.5, plateCount: 4)],
            freeWeights: [CableMachineConfig.FreeWeight(weight: 2.5, count: 2)]
        )

        let profiles: [GymProfile] = [
            makeProfile(unit: .pounds),
            makeProfile(unit: .kilograms),
            makeProfile(unit: .pounds, plates: limitedPlates, cable: cable),
            makeProfile(unit: .kilograms, plates: limitedPlates, dumbbells: [4, 6, 10, 12.5, 25], singleSided: ["Row": true])
        ]
        let equipment: [Equipment] = [.barbell, .squat, .trapBar, .smithMachine, .legPress, .dumbbells, .cables, .kettlebells, .bench]

        for profile in profiles {
            for unit in WeightUnit.allCases {
                let current = load(profile, unit: unit)
                for item in equipment {
                    for exercise in [nil, "Row"] {
                        let station = current.on(item, exercise: exercise)
                        var x = 0.0
                        while x <= 450 {
                            let nearest = station.nearest(to: x)
                            #expect(
                                station.isLoadable(nearest),
                                "nearest(to: \(x)) = \(nearest) not loadable on \(item) in \(unit) for a \(profile.preferredWeightUnit) profile"
                            )
                            x += 7.31
                        }
                    }
                }
            }
        }
    }

    @Test
    func nearestIsTheClosestLoadableWeight() {
        let station = load(makeProfile()).on(.barbell)
        for x in stride(from: 45.0, through: 400.0, by: 1.3) {
            let nearest = station.nearest(to: x)
            let neighbours = [station.next(below: nearest), station.next(above: nearest)].compactMap { $0 }
            for neighbour in neighbours {
                #expect(abs(nearest - x) <= abs(neighbour - x) + 1e-9)
            }
        }
    }

    @Test
    func nearbyIsCenteredAscendingAndBounded() {
        let station = load(makeProfile()).on(.dumbbells)

        #expect(station.nearby(50) == [35, 40, 45, 50, 55, 60, 65])
        #expect(station.nearby(5) == [5, 10, 15, 20, 25, 30, 35])
        #expect(station.nearby(120) == [90, 95, 100, 105, 110, 115, 120])
        #expect(station.nearby(50, count: 3) == [45, 50, 55])
    }

    // MARK: Gym Profile unit change

    @Test
    func convertEquipmentMigratesPoundsProfileToKilograms() {
        var profile = makeProfile(unit: .pounds, plates: [AvailablePlate(weight: 45), AvailablePlate(weight: 2.5)], bar: 45)

        EquipmentLoad.convertEquipment(in: &profile, to: .kilograms)

        #expect(profile.preferredWeightUnit == .kilograms)
        #expect(profile.selectedBarWeight == 20)
        #expect(profile.defaultCableConfig.plateTiers.first?.plateWeight == 2.5)
        #expect(profile.dumbbellIncrement == 2.5)
        #expect(profile.dumbbellMaxWeight == 55)
        #expect(profile.defaultAvailablePlates.map(\.weight) == [20, 1.25])
    }

    @Test
    func convertEquipmentMigratesKilogramsProfileToPoundsAndKeepsCustomBarTag() {
        var profile = makeProfile(
            unit: .kilograms,
            bar: GymSettings.customBarWeightTag,
            customBar: 15,
            machineWeights: ["Leg Press": 50]
        )
        profile.exercisePlateConfigs["Leg Press"] = [AvailablePlate(weight: 20, count: 4)]

        EquipmentLoad.convertEquipment(in: &profile, to: .pounds)

        #expect(profile.preferredWeightUnit == .pounds)
        #expect(profile.selectedBarWeight == GymSettings.customBarWeightTag)
        #expect(profile.customBarWeight == 32.5)
        #expect(profile.exerciseMachineWeights["Leg Press"] == 110)
        #expect(profile.exercisePlateConfigs["Leg Press"] == [AvailablePlate(weight: 45, count: 4)])
        #expect(profile.defaultCableConfig.plateTiers.first?.plateWeight == 5)
    }

    @Test
    func convertEquipmentToTheSameUnitChangesNothing() {
        let original = makeProfile(unit: .pounds)
        var profile = original

        EquipmentLoad.convertEquipment(in: &profile, to: .pounds)

        #expect(profile.selectedBarWeight == original.selectedBarWeight)
        #expect(profile.defaultAvailablePlates == original.defaultAvailablePlates)
        #expect(profile.dumbbellMaxWeight == original.dumbbellMaxWeight)
    }

    // MARK: Show

    @Test
    func textShowsWeightWithOptionalUnit() {
        let current = load(makeProfile())

        #expect(current.text(245) == "245 lbs")
        #expect(current.text(245, showingUnit: false) == "245")
        #expect(current.text(2.5) == "2.5 lbs")
        #expect(current.text(1.25, showingUnit: false) == "1.25")
        #expect(current.text(1234.5) == "1,234.5 lbs")
        #expect(load(makeProfile(unit: .kilograms)).text(100) == "100 kg")
    }

    @Test
    func textUsesTheLocalesDecimalSeparator() {
        let current = load(makeProfile(unit: .kilograms), locale: germany)

        #expect(current.text(102.5) == "102,5 kg")
        #expect(current.text(1234.5, showingUnit: false) == "1.234,5")
    }

    @Test
    func volumeAbbreviatesThousandsAndMillions() {
        let current = load(makeProfile())

        #expect(current.volume(950) == "950 lbs")
        #expect(current.volume(12_500) == "12.5K lbs")
        #expect(current.volume(12_000, showingUnit: false) == "12K")
        #expect(current.volume(1_240_000) == "1.2M lbs")
    }

    @Test
    func promptTextAlwaysUsesADotWithoutGrouping() {
        #expect(load(makeProfile(), locale: germany).promptText(102.5) == "102.5")
        #expect(load(makeProfile(), locale: germany).promptText(1234.5) == "1234.5")
        #expect(load(makeProfile(), locale: us).promptText(245) == "245")
        #expect(load(makeProfile(), locale: us).promptText(1.25) == "1.25")
        #expect(load(makeProfile(), locale: Locale(identifier: "fr_FR")).promptText(102.5) == "102.5")
    }

    @Test
    func promptEquipmentSummaryListsLoadableEquipmentWithDots() {
        let profile = makeProfile(unit: .kilograms, dumbbells: [2.5, 5])
        let summary = load(profile, locale: germany).promptEquipmentSummary()

        #expect(summary.contains("Weight unit: kg"))
        #expect(summary.contains("Dumbbells: 2.5, 5"))
        #expect(summary.contains("Barbell: base weight 20"))
    }

    // MARK: Read

    @Test
    func weightFromTextReadsTheDevicesDecimalSeparatorAndGrouping() {
        let english = load(makeProfile(), locale: us)
        #expect(english.weight(from: "102.5") == 102.5)
        #expect(english.weight(from: "245") == 245)
        #expect(english.weight(from: "0") == 0)
        #expect(english.weight(from: ".5") == 0.5)
        #expect(english.weight(from: " 1,234.5 ") == 1234.5)

        let german = load(makeProfile(), locale: germany)
        #expect(german.weight(from: "102,5") == 102.5)
        #expect(german.weight(from: "1.234,5") == 1234.5)
        #expect(german.weight(from: "245") == 245)

        let french = load(makeProfile(), locale: Locale(identifier: "fr_FR"))
        #expect(french.weight(from: "102,5") == 102.5)
        #expect(french.weight(from: "1\u{202F}234,5") == 1234.5)
    }

    @Test
    func weightFromTextReturnsNilForEmptyNegativeOrNonNumericText() {
        for locale in [us, germany] {
            let current = load(makeProfile(), locale: locale)
            for text in ["", "   ", "-5", "-0.5", "abc", "12abc", "1e3", "inf", "nan", ".", "+5", "5 lbs"] {
                #expect(current.weight(from: text) == nil, "\(text) in \(locale.identifier)")
            }
        }
    }

    @Test
    func weightFromTextRejectsTwoDecimalSeparators() {
        #expect(load(makeProfile(), locale: us).weight(from: "1.2.3") == nil)
        #expect(load(makeProfile(), locale: germany).weight(from: "1,2,3") == nil)
    }

    @Test
    func textRoundTripsThroughWeightFromText() {
        for locale in [us, germany] {
            let current = load(makeProfile(unit: .kilograms), unit: .pounds, locale: locale)
            for value in [0, 5, 99.21, 102.5, 1234.5, 220.46] {
                let shown = current.text(value, showingUnit: false)
                #expect(current.weight(from: shown) == value, "\(shown) in \(locale.identifier)")
            }
        }
    }
}

// Added after simulator testing: switching a profile on the standard plate set
// to kg produced 16.25 kg and 11.25 kg plates.
@Suite struct EquipmentLoadStandardSetConversionTests {
    @Test func standardLbsPlatesBecomeStandardKgPlates() {
        var profile = makeProfile(unit: .pounds)
        profile.defaultAvailablePlates = GymProfile.standardPlates(for: .pounds)
        EquipmentLoad.convertEquipment(in: &profile, to: .kilograms)
        #expect(Set(profile.defaultAvailablePlates) == Set(GymProfile.standardPlates(for: .kilograms)))
    }

    @Test func customPlatesAreConvertedNotReplaced() {
        var profile = makeProfile(unit: .pounds)
        profile.defaultAvailablePlates = [AvailablePlate(weight: 45, count: 2)]
        EquipmentLoad.convertEquipment(in: &profile, to: .kilograms)
        #expect(profile.defaultAvailablePlates == [AvailablePlate(weight: 20, count: 2)])
    }

    @Test func standardDumbbellSetRoundTrips() {
        var profile = makeProfile(unit: .pounds)
        profile.availableDumbbells = Set(GymProfile.standardDumbbells(for: .pounds))
        EquipmentLoad.convertEquipment(in: &profile, to: .kilograms)
        #expect(profile.availableDumbbells == Set(GymProfile.standardDumbbells(for: .kilograms)))
        EquipmentLoad.convertEquipment(in: &profile, to: .pounds)
        #expect(profile.availableDumbbells == Set(GymProfile.standardDumbbells(for: .pounds)))
    }
}

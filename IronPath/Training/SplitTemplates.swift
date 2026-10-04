import Foundation

/// A day in the weekly split and the muscles it trains directly.
struct SessionFocus: Codable, Hashable {
    var name: String
    var muscles: [MuscleGroup]

    static let push = SessionFocus(name: "Push", muscles: [.chest, .shoulders, .triceps])
    static let pull = SessionFocus(name: "Pull", muscles: [.back, .biceps, .shoulders])
    static let legs = SessionFocus(name: "Legs", muscles: [.quads, .hamstrings, .glutes, .calves, .abs])
    static let upper = SessionFocus(name: "Upper", muscles: [.chest, .back, .shoulders, .biceps, .triceps])
    static let lower = SessionFocus(name: "Lower", muscles: [.quads, .hamstrings, .glutes, .calves, .abs])
    static let fullBody = SessionFocus(name: "Full Body", muscles: [.quads, .chest, .back, .hamstrings, .shoulders, .biceps, .triceps, .calves, .abs])
    static let chest = SessionFocus(name: "Chest", muscles: [.chest, .triceps])
    static let back = SessionFocus(name: "Back", muscles: [.back, .biceps])
    static let shoulders = SessionFocus(name: "Shoulders", muscles: [.shoulders, .abs])
    static let arms = SessionFocus(name: "Arms", muscles: [.biceps, .triceps])
    static let chestTriceps = SessionFocus(name: "Chest & Triceps", muscles: [.chest, .triceps])
    static let backBiceps = SessionFocus(name: "Back & Biceps", muscles: [.back, .biceps])
    static let shouldersArms = SessionFocus(name: "Shoulders & Arms", muscles: [.shoulders, .biceps, .triceps])

    /// Choices offered for a one-off quick workout.
    static let quickOptions: [SessionFocus] = [
        .fullBody, .upper, .lower, .push, .pull, .legs, .chestTriceps, .backBiceps, .shouldersArms, .arms
    ]

    var icon: String {
        switch name {
        case "Push": return "arrow.up.forward"
        case "Pull": return "arrow.down.backward"
        case "Legs", "Lower": return "figure.walk"
        case "Upper": return "figure.arms.open"
        case "Arms", "Shoulders & Arms": return "dumbbell.fill"
        default: return "figure.strengthtraining.traditional"
        }
    }
}

enum SplitTemplates {
    /// Weekly session layout for a split preference and training frequency.
    ///
    /// Frequencies the preferred split doesn't support fall back to the closest structure
    /// that still trains each muscle about twice a week.
    static func sessions(for split: WorkoutSplit, daysPerWeek: Int) -> [SessionFocus] {
        let days = min(max(daysPerWeek, 2), 6)
        let fullBodyA = SessionFocus(name: "Full Body A", muscles: SessionFocus.fullBody.muscles)
        let fullBodyB = SessionFocus(name: "Full Body B", muscles: SessionFocus.fullBody.muscles)

        // With 3+ full-body days, big muscles stay in every session and small ones rotate so
        // each is still hit twice a week without every session running long.
        let core: [MuscleGroup] = [.quads, .chest, .back, .hamstrings, .shoulders]
        let rotatingA = SessionFocus(name: "Full Body A", muscles: core + [.biceps, .calves])
        let rotatingB = SessionFocus(name: "Full Body B", muscles: core + [.triceps, .abs])
        let rotatingC = SessionFocus(name: "Full Body C", muscles: [.quads, .chest, .back, .shoulders, .biceps, .triceps, .calves, .abs])

        switch split {
        case .fullBody:
            switch days {
            case 2: return [fullBodyA, fullBodyB]
            case 3: return [rotatingA, rotatingB, rotatingC]
            case 4: return [rotatingA, rotatingB, rotatingA.renamed("Full Body C"), rotatingB.renamed("Full Body D")]
            default: return numbered(.upper, .lower, count: days)
            }
        case .upperLower:
            switch days {
            case 2: return [.upper, .lower]
            case 3: return [.upper.renamed("Upper A"), .lower, .upper.renamed("Upper B")]
            default: return numbered(.upper, .lower, count: days)
            }
        case .pushPullLegs:
            switch days {
            case 2: return [fullBodyA, fullBodyB]
            case 3: return [.push, .pull, .legs]
            case 4: return [.upper.renamed("Upper A"), .lower.renamed("Lower A"), .upper.renamed("Upper B"), .lower.renamed("Lower B")]
            case 5: return [.push, .pull, .legs, .upper, .lower]
            default: return [.push.renamed("Push A"), .pull.renamed("Pull A"), .legs.renamed("Legs A"),
                             .push.renamed("Push B"), .pull.renamed("Pull B"), .legs.renamed("Legs B")]
            }
        case .bro:
            switch days {
            case 2: return [fullBodyA, fullBodyB]
            case 3: return [.push, .pull, .legs]
            case 4: return [.chestTriceps, .backBiceps, .legs, .shouldersArms]
            case 5: return [.chest, .back, .legs, .shoulders, .arms]
            default: return [.chest, .back, .legs, .shoulders, .arms, .lower.renamed("Legs B")]
            }
        }
    }

    /// Explains when the layout differs from the chosen split, or nil when it matches.
    static func adjustmentNote(for split: WorkoutSplit, daysPerWeek: Int) -> String? {
        let days = min(max(daysPerWeek, 2), 6)
        switch (split, days) {
        case (.pushPullLegs, 2), (.bro, 2):
            return "At 2 days a week, \(split.rawValue) would train each muscle only once, so the plan uses two full-body sessions."
        case (.pushPullLegs, 4):
            return "At 4 days a week, Push/Pull/Legs would train legs only once, so the plan uses Upper/Lower to train every muscle twice."
        case (.pushPullLegs, 5):
            return "At 5 days a week, the plan runs Push, Pull, Legs, then Upper and Lower so every muscle is trained twice."
        case (.bro, 3):
            return "At 3 days a week, a body-part split would train each muscle only once, so the plan uses Push/Pull/Legs."
        case (.fullBody, 5), (.fullBody, 6):
            return "Five or more full-body sessions a week is hard to recover from, so the plan uses Upper/Lower."
        default:
            return nil
        }
    }

    private static func numbered(_ first: SessionFocus, _ second: SessionFocus, count: Int) -> [SessionFocus] {
        (0..<count).map { index in
            let base = index.isMultiple(of: 2) ? first : second
            let letter = ["A", "B", "C"][min(index / 2, 2)]
            return base.renamed("\(base.name) \(letter)")
        }
    }
}

private extension SessionFocus {
    func renamed(_ name: String) -> SessionFocus {
        SessionFocus(name: name, muscles: muscles)
    }
}

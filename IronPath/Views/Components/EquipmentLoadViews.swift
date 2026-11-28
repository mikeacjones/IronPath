import SwiftUI

// MARK: - Environment

extension EnvironmentValues {
    /// The Equipment Load for the unit in effect on this screen.
    ///
    /// The root (`gymProfiles(_:workout:)`) sets it from the active Gym Profile and active workout. Screens that show
    /// a different unit (workout history, the historical workout editor, Gym Profile
    /// editing) override it with the `equipmentLoad(...)` modifiers below. Reading it unset
    /// fails in debug builds, see `UnsetEquipmentLoad`.
    ///
    /// Read-only: the modifiers write `providedEquipmentLoad`. Writing through a key path
    /// reads the old value first, which would trip the unset check on every write.
    var equipmentLoad: EquipmentLoad {
        providedEquipmentLoad ?? UnsetEquipmentLoad.value()
    }

    fileprivate var providedEquipmentLoad: EquipmentLoad? {
        get { self[EquipmentLoadKey.self] }
        set { self[EquipmentLoadKey.self] = newValue }
    }
}

private struct EquipmentLoadKey: EnvironmentKey {
    static let defaultValue: EquipmentLoad? = nil
}

/// The value a screen gets when nothing above it set an Equipment Load.
///
/// A screen that forgets would otherwise show pounds without anyone noticing, so in a
/// debug build the read fails with `assertionFailure`. SwiftUI previews and the unit tests
/// render views without the app's root, so they are exempt; a UI test or a debug run of the
/// app is not. Release builds fall back to the default Gym Profile in pounds.
enum UnsetEquipmentLoad {
    /// Whether this process is a place where a missing Equipment Load is a bug.
    static let isEnforced: Bool = {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1"
            && environment["XCTestConfigurationFilePath"] == nil
            && environment["XCTestBundlePath"] == nil
    }()

    /// `failing` and `enforced` exist so a test can observe the failure.
    static func value(
        failing: (String) -> Void = { assertionFailure($0) },
        enforced: Bool = isEnforced
    ) -> EquipmentLoad {
        #if DEBUG
        if enforced {
            failing("No Equipment Load in the environment: set it with gymProfiles(_:workout:) or an equipmentLoad(...) modifier")
        }
        #endif
        return EquipmentLoad(profile: .defaultProfile, unit: .pounds)
    }
}

// MARK: - Setting it

private enum EquipmentLoadSource {
    case workout(Workout)
    case unit(WeightUnit)
    case activeProfileEditing
}

private struct EquipmentLoadProvider: ViewModifier {
    @Environment(GymProfiles.self) private var gymProfiles
    let source: EquipmentLoadSource

    func body(content: Content) -> some View {
        content.environment(\.providedEquipmentLoad, load)
    }

    private var load: EquipmentLoad {
        let profile = gymProfiles.active
        switch source {
        case .workout(let workout):
            return EquipmentLoad(profile: profile, workout: workout)
        case .unit(let unit):
            return EquipmentLoad(profile: profile, unit: unit)
        case .activeProfileEditing:
            return EquipmentLoad(profile: profile, unit: profile.preferredWeightUnit)
        }
    }
}

/// Reads `profiles.active` in its own body, so `.equipmentLoad` is rebuilt on every edit,
/// profile switch and remote change.
private struct GymProfilesRoot: ViewModifier {
    let profiles: GymProfiles
    let workout: Workout?

    func body(content: Content) -> some View {
        content
            .environment(profiles)
            .environment(\.providedEquipmentLoad, profiles.equipmentLoad(workout: workout))
    }
}

extension View {
    /// Root only. Installs `GymProfiles` in the environment and keeps `.equipmentLoad` equal to
    /// `EquipmentLoad(profile: profiles.active, workout: workout)`: the workout's unit during a
    /// workout, else the active Gym Profile's.
    func gymProfiles(_ profiles: GymProfiles, workout: Workout?) -> some View {
        modifier(GymProfilesRoot(profiles: profiles, workout: workout))
    }

    /// Weights below are shown in the unit `workout` was recorded in.
    func equipmentLoad(showing workout: Workout) -> some View {
        modifier(EquipmentLoadProvider(source: .workout(workout)))
    }

    /// Weights below are shown in `unit`.
    func equipmentLoad(showing unit: WeightUnit) -> some View {
        modifier(EquipmentLoadProvider(source: .unit(unit)))
    }

    /// Equipment numbers below are the active Gym Profile's own, in its own unit,
    /// whatever workout is in progress.
    func equipmentLoadEditingActiveGymProfile() -> some View {
        modifier(EquipmentLoadProvider(source: .activeProfileEditing))
    }

    /// Equipment numbers below belong to `profile`, shown in `unit`.
    func equipmentLoad(editing profile: GymProfile?, unit: WeightUnit) -> some View {
        environment(\.providedEquipmentLoad, EquipmentLoad(profile: profile ?? .defaultProfile, unit: unit))
    }
}

// MARK: - WeightText

/// A weight shown in the unit in effect: "245 lbs". Nil shows a dash.
struct WeightText: View {
    @Environment(\.equipmentLoad) private var load
    private let weight: Double?
    private let showingUnit: Bool

    init(_ weight: Double?, showingUnit: Bool = true) {
        self.weight = weight
        self.showingUnit = showingUnit
    }

    var body: some View {
        Text(weight.map { load.text($0, showingUnit: showingUnit) } ?? "—")
    }
}

// MARK: - VolumeText

/// A total volume in the unit in effect: "12.5K lbs", "1.2M lbs".
struct VolumeText: View {
    @Environment(\.equipmentLoad) private var load
    private let volume: Double
    private let showingUnit: Bool

    init(_ volume: Double, showingUnit: Bool = true) {
        self.volume = volume
        self.showingUnit = showingUnit
    }

    var body: some View {
        Text(load.volume(volume, showingUnit: showingUnit))
    }
}

// MARK: - WeightField

/// A text field bound to a weight in the unit in effect.
///
/// Typed text is judged by `WeightFieldModel`: text that is not a weight is refused, an
/// empty field is nil. The text is reformatted only when the field loses focus or the
/// bound value changes to something the text does not already say, never under the cursor.
struct WeightField: View {
    @Environment(\.equipmentLoad) private var load
    @Binding private var weight: Double?
    private let placeholder: String

    @State private var text = ""
    /// Text this view set itself; its change notification must not be read as typing.
    @State private var programmaticText: String?
    @FocusState private var isFocused: Bool

    init(_ weight: Binding<Double?>, placeholder: String = "Weight") {
        self._weight = weight
        self.placeholder = placeholder
    }

    private var model: WeightFieldModel {
        WeightFieldModel(load: load)
    }

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(.decimalPad)
            .focused($isFocused)
            .onAppear { show(weight) }
            .onChange(of: text) { oldText, newText in
                if newText == programmaticText { return }
                programmaticText = nil
                switch model.edit(newText) {
                case .accept(let value):
                    if weight != value { weight = value }
                case .reject:
                    set(text: oldText)
                }
            }
            .onChange(of: weight) { _, newWeight in
                if model.edit(text) != .accept(newWeight) { show(newWeight) }
            }
            .onChange(of: isFocused) { _, focused in
                if !focused { show(weight) }
            }
    }

    private func show(_ weight: Double?) {
        set(text: model.text(for: weight))
    }

    private func set(text newText: String) {
        if text != newText {
            programmaticText = newText
            text = newText
        }
    }
}

#Preview("Weight views") {
    VStack(spacing: 16) {
        WeightText(245)
        WeightText(102.5, showingUnit: false)
        VolumeText(12_500)
        WeightField(.constant(102.5))
            .textFieldStyle(.roundedBorder)
    }
    .padding()
    .equipmentLoad(editing: nil, unit: .kilograms)
}

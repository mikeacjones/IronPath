import Foundation

/// Parses the input of a model tool call into strongly-typed models.
/// Model input is untrusted: every failure is a thrown `WorkoutAIError.unusableReply`.
enum AIToolParser {

    // MARK: - Result Types

    struct EquipmentExercisesResult {
        let equipmentName: String
        let equipmentType: CustomEquipment.CustomEquipmentType
        let exercises: [ExerciseDraft]
    }

    // MARK: - Equipment Exercises Parsing

    /// Parse equipment exercises from tool call response
    static func parseEquipmentExercises(from toolInput: [String: Any]) throws -> EquipmentExercisesResult {
        guard let equipmentName = toolInput["equipment_name"] as? String else {
            throw WorkoutAIError.unusableReply("Missing equipment_name in tool response")
        }

        guard let typeString = toolInput["equipment_type"] as? String else {
            throw WorkoutAIError.unusableReply("Missing equipment_type in tool response")
        }

        guard let exercisesArray = toolInput["exercises"] as? [[String: Any]] else {
            throw WorkoutAIError.unusableReply("Missing or invalid exercises array in tool response")
        }

        let equipmentType: CustomEquipment.CustomEquipmentType =
            typeString == "specific_machine" ? .specificMachine : .equipmentCategory

        let exercises = exercisesArray.compactMap { exerciseDict -> ExerciseDraft? in
            parseExerciseDraft(from: exerciseDict, equipmentName: equipmentName)
        }

        guard !exercises.isEmpty else {
            throw WorkoutAIError.unusableReply("No valid exercises parsed from tool response")
        }

        return EquipmentExercisesResult(
            equipmentName: equipmentName,
            equipmentType: equipmentType,
            exercises: exercises
        )
    }

    // MARK: - Private Helpers

    private static func parseExerciseDraft(from dict: [String: Any], equipmentName: String) -> ExerciseDraft? {
        guard let name = dict["name"] as? String, !name.isEmpty else {
            return nil
        }

        guard let primaryMuscles = dict["primary_muscles"] as? [String], !primaryMuscles.isEmpty else {
            return nil
        }

        let secondaryMuscles = dict["secondary_muscles"] as? [String] ?? []
        let difficulty = dict["difficulty"] as? String ?? "Intermediate"
        let instructions = dict["instructions"] as? String ?? ""
        let formTips = dict["form_tips"] as? String ?? ""

        return ExerciseDraft(
            id: UUID(),
            name: name,
            primaryMuscleGroups: parseMuscleGroups(primaryMuscles),
            secondaryMuscleGroups: parseMuscleGroups(secondaryMuscles),
            equipmentName: equipmentName,
            difficulty: parseDifficulty(difficulty),
            instructions: instructions,
            formTips: formTips
        )
    }

    private static func parseMuscleGroups(_ strings: [String]) -> Set<MuscleGroup> {
        Set(strings.compactMap { string in
            // Try direct match first
            if let muscleGroup = MuscleGroup(rawValue: string) {
                return muscleGroup
            }

            // Try case-insensitive match
            let lowercased = string.lowercased().trimmingCharacters(in: .whitespaces)
            return MuscleGroup.allCases.first { $0.rawValue.lowercased() == lowercased }
        })
    }

    private static func parseDifficulty(_ string: String) -> ExerciseDifficulty {
        // Try direct match
        if let difficulty = ExerciseDifficulty(rawValue: string) {
            return difficulty
        }

        // Try case-insensitive match
        let lowercased = string.lowercased().trimmingCharacters(in: .whitespaces)
        return ExerciseDifficulty.allCases.first { $0.rawValue.lowercased() == lowercased } ?? .intermediate
    }
}

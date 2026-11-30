import SwiftUI

// MARK: - Exercise Group Info

/// Information about an exercise's position within a group
struct ExerciseGroupInfo {
    let group: ExerciseGroup
    let position: Int
    let isFirst: Bool
    let isLast: Bool
}

// MARK: - Superset Header View

/// Header shown in exercise detail sheet when exercise is part of a superset/circuit
struct SupersetHeaderView: View {
    let groupInfo: ExerciseGroupInfo
    let currentExerciseName: String
    let nextExerciseName: String?

    var body: some View {
        VStack(spacing: 8) {
            // Group type badge
            HStack {
                Image(systemName: groupInfo.group.groupType.iconName)
                Text(groupInfo.group.groupType.displayName)
                    .fontWeight(.semibold)

                Spacer()

                // Position indicator
                Text("Exercise \(groupInfo.position + 1) of \(groupInfo.group.exerciseCount)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(groupInfo.group.groupType.swiftUIColor)

            // Progress dots
            HStack(spacing: 6) {
                ForEach(0..<groupInfo.group.exerciseCount, id: \.self) { index in
                    Circle()
                        .fill(index == groupInfo.position ? groupInfo.group.groupType.swiftUIColor : Color.gray.opacity(0.3))
                        .frame(width: 8, height: 8)
                }
            }

            // Instructions
            if groupInfo.group.restBetweenExercises == 0 {
                Text("No rest between exercises - move directly to next")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(groupInfo.group.groupType.swiftUIColor.opacity(0.1))
        .clipShape(.rect(cornerRadius: 20))
    }
}

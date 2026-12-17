import SwiftUI

struct WatchPetView: View {
    @ObservedObject var sessionManager: WatchSessionManager

    private let mint = Color(red: 0.10, green: 0.78, blue: 0.70)
    private let coral = Color(red: 0.96, green: 0.45, blue: 0.45)
    private let indigo = Color(red: 0.45, green: 0.54, blue: 0.98)

    var body: some View {
        let pet = sessionManager.petState
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Text(pet.name)
                    .font(.system(size: 13, weight: .bold))
                Text("Lv.\(pet.level)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(mint)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(mint.opacity(0.18), in: Capsule())
                Spacer()
                Text(pet.moodLabel)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)

            // Tap directly on the pet to pet its head!
            PetCharacterView(
                pet: pet,
                activeAnimation: sessionManager.activePetAnimation,
                animationProgress: sessionManager.petAnimationProgress,
                compactForWatch: true
            )
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture {
                sessionManager.performWatchPetAction(.pet)
            }

            // Compact hunger & happiness indicators
            HStack(spacing: 8) {
                Label("\(Int(pet.hunger.rounded()))", systemImage: "fish.fill")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.orange)
                Label("\(Int(pet.happiness.rounded()))", systemImage: "heart.fill")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(coral)
                Label("\(Int(pet.energy.rounded()))", systemImage: "bolt.fill")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(mint)
            }
            .monospacedDigit()

            // Crisp 3-button OLED interaction dock
            HStack(spacing: 5) {
                petButton(title: "喂食", icon: "fork.knife", tint: .orange) {
                    sessionManager.performWatchPetAction(.eat)
                }
                petButton(title: "玩耍", icon: "tennisball.fill", tint: mint) {
                    sessionManager.performWatchPetAction(.play)
                }
                petButton(
                    title: pet.isSleeping ? "唤醒" : "睡觉",
                    icon: pet.isSleeping ? "sun.max.fill" : "moon.zzz.fill",
                    tint: indigo
                ) {
                    sessionManager.performWatchPetAction(pet.isSleeping ? .wake : .sleep)
                }
            }
            .padding(.horizontal, 2)
        }
        .padding(.vertical, 2)
    }

    private func petButton(title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 9, weight: .semibold))
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background(tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

import SwiftUI

/// Expressive, battery-friendly animated vector pet rendered smoothly on both iPhone and Apple Watch.
struct PetCharacterView: View {
    let pet: WatchPetState
    let activeAnimation: WatchPetAction
    let animationProgress: Double // 0...1 while an interactive burst is playing
    var compactForWatch: Bool = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let isSleeping = pet.isSleeping && activeAnimation != .eat && activeAnimation != .play && activeAnimation != .pet && activeAnimation != .summon
            let breath = sin(t * (isSleeping ? 1.8 : 3.2))
            let tailWave = sin(t * (activeAnimation == .play || activeAnimation == .pet ? 12.0 : 4.2))
            let blinkPhase = t.truncatingRemainder(dividingBy: 3.8)
            let isBlinking = !isSleeping && activeAnimation == .idle && blinkPhase > 3.62

            let jumpOffset: CGFloat = {
                switch activeAnimation {
                case .summon:
                    return -abs(sin(animationProgress * .pi * 2.0)) * (compactForWatch ? 16 : 24)
                case .play:
                    return -abs(sin(t * 9.0)) * (compactForWatch ? 14 : 20)
                case .eat:
                    return -abs(sin(t * 7.5)) * (compactForWatch ? 3 : 5)
                case .pet:
                    return (compactForWatch ? 2 : 3) * abs(sin(t * 7.0))
                default:
                    return CGFloat(breath) * (compactForWatch ? 1.8 : 2.8)
                }
            }()

            let xSway: CGFloat = activeAnimation == .play
                ? CGFloat(sin(t * 5.2)) * (compactForWatch ? 14 : 22)
                : 0

            let scaleX: CGFloat = {
                if activeAnimation == .pet {
                    return 1.0 + 0.09 * CGFloat(abs(sin(t * 7.0)))
                }
                if activeAnimation == .summon {
                    return 0.85 + 0.15 * CGFloat(min(1.0, animationProgress * 2.5))
                }
                return 1.0 + CGFloat(breath) * 0.025
            }()

            let scaleY: CGFloat = {
                if activeAnimation == .pet {
                    return 1.0 - 0.07 * CGFloat(abs(sin(t * 7.0)))
                }
                if activeAnimation == .summon {
                    return 0.85 + 0.15 * CGFloat(min(1.0, animationProgress * 2.5))
                }
                return 1.0 - CGFloat(breath) * 0.02
            }()

            let size: CGFloat = compactForWatch ? 96 : 138

            ZStack {
                // Soft ambient glow behind pet
                Circle()
                    .fill(ambientGlow(isSleeping: isSleeping))
                    .frame(width: size * 1.25, height: size * 1.25)
                    .blur(radius: compactForWatch ? 12 : 20)

                // Soft shadow on ground
                Ellipse()
                    .fill(Color.black.opacity(compactForWatch ? 0.25 : 0.08))
                    .frame(width: size * 0.68, height: size * 0.14)
                    .offset(x: xSway, y: size * 0.44)
                    .scaleEffect(x: max(0.7, 1.0 + jumpOffset / 100.0), y: 1.0)

                // Character body
                ZStack {
                    tailLayer(species: pet.species, size: size, wave: tailWave)
                    bodyLayer(species: pet.species, size: size, isSleeping: isSleeping, isBlinking: isBlinking, t: t)
                }
                .scaleEffect(x: scaleX, y: scaleY)
                .offset(x: xSway, y: jumpOffset)

                // Interactive overlays
                if activeAnimation == .eat {
                    feedingOverlay(size: size, t: t)
                } else if activeAnimation == .pet {
                    heartsOverlay(size: size, t: t)
                } else if activeAnimation == .play {
                    ballOverlay(size: size, t: t)
                } else if activeAnimation == .summon {
                    sparklesOverlay(size: size, t: t)
                } else if isSleeping {
                    sleepZzzOverlay(size: size, t: t)
                } else if pet.hunger < 30 {
                    hungryBubble(size: size)
                }
            }
            .frame(width: size * 1.38, height: size * 1.18)
        }
    }

    private func ambientGlow(isSleeping: Bool) -> RadialGradient {
        let color: Color
        if isSleeping {
            color = Color(red: 0.45, green: 0.54, blue: 0.98).opacity(0.32)
        } else {
            switch pet.species {
            case .orangeCat: color = Color.orange.opacity(0.24)
            case .shiba: color = Color(red: 0.96, green: 0.72, blue: 0.28).opacity(0.24)
            case .penguin: color = Color(red: 0.20, green: 0.72, blue: 0.92).opacity(0.25)
            }
        }
        return RadialGradient(colors: [color, .clear], center: .center, startRadius: 6, endRadius: 72)
    }

    // MARK: - Tail / Flippers

    @ViewBuilder
    private func tailLayer(species: WatchPetSpecies, size: CGFloat, wave: Double) -> some View {
        switch species {
        case .orangeCat:
            Capsule()
                .fill(Color(red: 0.96, green: 0.62, blue: 0.24))
                .frame(width: size * 0.14, height: size * 0.42)
                .rotationEffect(.degrees(38 + wave * 18), anchor: .bottom)
                .offset(x: size * 0.34, y: size * 0.10)
        case .shiba:
            Circle()
                .trim(from: 0.08, to: 0.80)
                .stroke(Color(red: 0.90, green: 0.63, blue: 0.27), style: StrokeStyle(lineWidth: size * 0.12, lineCap: .round))
                .frame(width: size * 0.30, height: size * 0.30)
                .rotationEffect(.degrees(-20 + wave * 20))
                .offset(x: size * 0.36, y: size * 0.08)
        case .penguin:
            HStack(spacing: size * 0.64) {
                Capsule()
                    .fill(Color(red: 0.22, green: 0.35, blue: 0.52))
                    .frame(width: size * 0.14, height: size * 0.32)
                    .rotationEffect(.degrees(22 + wave * 16), anchor: .top)
                Capsule()
                    .fill(Color(red: 0.22, green: 0.35, blue: 0.52))
                    .frame(width: size * 0.14, height: size * 0.32)
                    .rotationEffect(.degrees(-22 - wave * 16), anchor: .top)
            }
            .offset(y: size * 0.12)
        }
    }

    // MARK: - Character Body & Face

    @ViewBuilder
    private func bodyLayer(
        species: WatchPetSpecies,
        size: CGFloat,
        isSleeping: Bool,
        isBlinking: Bool,
        t: TimeInterval
    ) -> some View {
        let primaryColor: Color = {
            switch species {
            case .orangeCat: return Color(red: 0.98, green: 0.69, blue: 0.33)
            case .shiba: return Color(red: 0.92, green: 0.66, blue: 0.30)
            case .penguin: return Color(red: 0.23, green: 0.36, blue: 0.53)
            }
        }()

        let bellyColor: Color = {
            switch species {
            case .orangeCat: return Color(red: 1.0, green: 0.93, blue: 0.82)
            case .shiba: return Color(red: 0.99, green: 0.96, blue: 0.89)
            case .penguin: return Color.white
            }
        }()

        let earTilt: Double = activeAnimation == .pet ? 16 : sin(t * 2.4) * 3

        ZStack {
            // Ears (Cat & Shiba)
            if species == .orangeCat || species == .shiba {
                HStack(spacing: size * 0.30) {
                    PetEarShape()
                        .fill(primaryColor)
                        .overlay(
                            PetEarShape()
                                .fill(Color(red: 1.0, green: 0.76, blue: 0.78))
                                .scaleEffect(0.56)
                                .offset(y: size * 0.03)
                        )
                        .frame(width: size * 0.25, height: size * 0.27)
                        .rotationEffect(.degrees(-18 - earTilt))

                    PetEarShape()
                        .fill(primaryColor)
                        .overlay(
                            PetEarShape()
                                .fill(Color(red: 1.0, green: 0.76, blue: 0.78))
                                .scaleEffect(0.56)
                                .offset(y: size * 0.03)
                        )
                        .frame(width: size * 0.25, height: size * 0.27)
                        .rotationEffect(.degrees(18 + earTilt))
                }
                .offset(y: -size * 0.34)
            }

            // Main plump body
            RoundedRectangle(cornerRadius: size * 0.44, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [primaryColor.opacity(0.95), primaryColor],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: size * 0.80, height: size * 0.78)
                .shadow(color: primaryColor.opacity(0.25), radius: 6, y: 4)

            // Belly / face mask
            if species == .penguin {
                Ellipse()
                    .fill(bellyColor)
                    .frame(width: size * 0.56, height: size * 0.58)
                    .offset(y: size * 0.08)
            } else if species == .shiba {
                Ellipse()
                    .fill(bellyColor)
                    .frame(width: size * 0.62, height: size * 0.44)
                    .offset(y: size * 0.14)
            } else {
                // Cat tabby stripes on forehead + cream belly
                HStack(spacing: size * 0.05) {
                    Capsule().fill(Color(red: 0.82, green: 0.44, blue: 0.12)).frame(width: size * 0.035, height: size * 0.10)
                    Capsule().fill(Color(red: 0.82, green: 0.44, blue: 0.12)).frame(width: size * 0.035, height: size * 0.13)
                    Capsule().fill(Color(red: 0.82, green: 0.44, blue: 0.12)).frame(width: size * 0.035, height: size * 0.10)
                }
                .offset(y: -size * 0.29)

                Ellipse()
                    .fill(bellyColor)
                    .frame(width: size * 0.48, height: size * 0.34)
                    .offset(y: size * 0.20)
            }

            // Shiba eyebrow dots
            if species == .shiba {
                HStack(spacing: size * 0.22) {
                    Circle().fill(bellyColor).frame(width: size * 0.08, height: size * 0.08)
                    Circle().fill(bellyColor).frame(width: size * 0.08, height: size * 0.08)
                }
                .offset(y: -size * 0.14)
            }

            // Eyes
            eyesLayer(size: size, isSleeping: isSleeping, isBlinking: isBlinking)
                .offset(y: -size * 0.03)

            // Rosy cheeks
            HStack(spacing: size * 0.36) {
                Ellipse()
                    .fill(Color(red: 1.0, green: 0.50, blue: 0.56).opacity(activeAnimation == .pet ? 0.65 : 0.38))
                    .frame(width: size * 0.13, height: size * 0.075)
                Ellipse()
                    .fill(Color(red: 1.0, green: 0.50, blue: 0.56).opacity(activeAnimation == .pet ? 0.65 : 0.38))
                    .frame(width: size * 0.13, height: size * 0.075)
            }
            .offset(y: size * 0.06)

            // Nose / Beak / Mouth
            mouthLayer(species: species, size: size, t: t)
                .offset(y: size * 0.09)

            // Little paws / feet
            HStack(spacing: size * 0.26) {
                Capsule()
                    .fill(species == .penguin ? Color.orange : bellyColor)
                    .frame(width: size * 0.16, height: size * 0.10)
                Capsule()
                    .fill(species == .penguin ? Color.orange : bellyColor)
                    .frame(width: size * 0.16, height: size * 0.10)
            }
            .offset(y: size * 0.36)
        }
    }

    @ViewBuilder
    private func eyesLayer(size: CGFloat, isSleeping: Bool, isBlinking: Bool) -> some View {
        let happyEyes = (activeAnimation == .pet || activeAnimation == .eat || activeAnimation == .summon)
        HStack(spacing: size * 0.22) {
            if isSleeping {
                Capsule().fill(Color(red: 0.18, green: 0.20, blue: 0.26)).frame(width: size * 0.13, height: size * 0.028)
                Capsule().fill(Color(red: 0.18, green: 0.20, blue: 0.26)).frame(width: size * 0.13, height: size * 0.028)
            } else if happyEyes {
                HappyEyeArc().stroke(Color(red: 0.16, green: 0.18, blue: 0.24), style: StrokeStyle(lineWidth: max(2, size * 0.032), lineCap: .round))
                    .frame(width: size * 0.14, height: size * 0.08)
                HappyEyeArc().stroke(Color(red: 0.16, green: 0.18, blue: 0.24), style: StrokeStyle(lineWidth: max(2, size * 0.032), lineCap: .round))
                    .frame(width: size * 0.14, height: size * 0.08)
            } else if isBlinking {
                Capsule().fill(Color(red: 0.16, green: 0.18, blue: 0.24)).frame(width: size * 0.12, height: size * 0.026)
                Capsule().fill(Color(red: 0.16, green: 0.18, blue: 0.24)).frame(width: size * 0.12, height: size * 0.026)
            } else {
                ForEach(0..<2, id: \.self) { _ in
                    ZStack(alignment: .topLeading) {
                        Circle()
                            .fill(Color(red: 0.14, green: 0.16, blue: 0.22))
                            .frame(width: size * 0.12, height: size * 0.12)
                        Circle()
                            .fill(Color.white)
                            .frame(width: size * 0.042, height: size * 0.042)
                            .offset(x: size * 0.022, y: size * 0.020)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func mouthLayer(species: WatchPetSpecies, size: CGFloat, t: TimeInterval) -> some View {
        let chomping = activeAnimation == .eat && sin(t * 14.0) > 0
        if species == .penguin {
            Capsule()
                .fill(Color.orange)
                .frame(width: size * 0.16, height: chomping ? size * 0.12 : size * 0.085)
        } else {
            VStack(spacing: size * 0.012) {
                Ellipse()
                    .fill(species == .orangeCat ? Color(red: 0.94, green: 0.45, blue: 0.50) : Color(red: 0.16, green: 0.16, blue: 0.18))
                    .frame(width: size * 0.075, height: size * 0.052)
                if chomping || activeAnimation == .play {
                    Circle()
                        .fill(Color(red: 0.92, green: 0.36, blue: 0.44))
                        .frame(width: size * 0.11, height: size * 0.095)
                } else {
                    Text("ω")
                        .font(.system(size: size * 0.13, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.22, green: 0.20, blue: 0.20))
                        .offset(y: -size * 0.02)
                }
            }
        }
    }

    // MARK: - Action Overlays

    private func feedingOverlay(size: CGFloat, t: TimeInterval) -> some View {
        let cycle = (t * 1.4).truncatingRemainder(dividingBy: 1.0)
        return ZStack {
            Image(systemName: pet.species.foodSymbol)
                .font(.system(size: compactForWatch ? 16 : 22, weight: .bold))
                .foregroundStyle(Color.orange)
                .offset(
                    x: CGFloat((1.0 - cycle) * Double(size) * 0.32),
                    y: CGFloat(-size * 0.18 + cycle * Double(size) * 0.26)
                )
                .opacity(1.0 - cycle * 0.7)

            Image(systemName: "heart.fill")
                .font(.system(size: compactForWatch ? 11 : 15))
                .foregroundStyle(Color(red: 0.98, green: 0.40, blue: 0.52))
                .offset(x: -size * 0.32, y: -size * 0.26 - CGFloat(cycle) * 18)
                .opacity(1.0 - cycle)
        }
    }

    private func heartsOverlay(size: CGFloat, t: TimeInterval) -> some View {
        let c1 = (t * 1.2).truncatingRemainder(dividingBy: 1.0)
        let c2 = (t * 1.2 + 0.5).truncatingRemainder(dividingBy: 1.0)
        return ZStack {
            Image(systemName: "heart.fill")
                .font(.system(size: compactForWatch ? 13 : 18))
                .foregroundStyle(Color(red: 0.98, green: 0.38, blue: 0.54))
                .offset(x: -size * 0.28, y: -size * 0.24 - CGFloat(c1) * 24)
                .opacity(1.0 - c1)

            Image(systemName: "heart.fill")
                .font(.system(size: compactForWatch ? 11 : 15))
                .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.65))
                .offset(x: size * 0.30, y: -size * 0.18 - CGFloat(c2) * 24)
                .opacity(1.0 - c2)
        }
    }

    private func ballOverlay(size: CGFloat, t: TimeInterval) -> some View {
        let bx = CGFloat(sin(t * 5.2 + 0.8)) * size * 0.44
        let by = -abs(CGFloat(cos(t * 5.2))) * size * 0.36 + size * 0.12
        return Circle()
            .fill(
                LinearGradient(
                    colors: [Color(red: 0.10, green: 0.78, blue: 0.70), Color(red: 0.45, green: 0.54, blue: 0.98)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: compactForWatch ? 14 : 20, height: compactForWatch ? 14 : 20)
            .offset(x: bx, y: by)
    }

    private func sparklesOverlay(size: CGFloat, t: TimeInterval) -> some View {
        let pulse = 0.75 + 0.35 * sin(t * 9.0)
        return ZStack {
            Image(systemName: "sparkle")
                .font(.system(size: compactForWatch ? 13 : 18, weight: .bold))
                .foregroundStyle(Color.yellow)
                .scaleEffect(pulse)
                .offset(x: -size * 0.42, y: -size * 0.30)
            Image(systemName: "sparkles")
                .font(.system(size: compactForWatch ? 14 : 20, weight: .bold))
                .foregroundStyle(Color(red: 0.10, green: 0.78, blue: 0.70))
                .scaleEffect(1.3 - pulse * 0.3)
                .offset(x: size * 0.42, y: -size * 0.28)
        }
    }

    private func sleepZzzOverlay(size: CGFloat, t: TimeInterval) -> some View {
        let c1 = (t * 0.45).truncatingRemainder(dividingBy: 1.0)
        let c2 = (t * 0.45 + 0.5).truncatingRemainder(dividingBy: 1.0)
        return ZStack {
            Text("Z")
                .font(.system(size: compactForWatch ? 12 : 16, weight: .bold, design: .rounded))
                .foregroundStyle(Color(red: 0.45, green: 0.54, blue: 0.98))
                .offset(x: size * 0.30, y: -size * 0.18 - CGFloat(c1) * 26)
                .opacity(1.0 - c1)
            Text("z")
                .font(.system(size: compactForWatch ? 10 : 13, weight: .bold, design: .rounded))
                .foregroundStyle(Color(red: 0.55, green: 0.64, blue: 0.98))
                .offset(x: size * 0.42, y: -size * 0.26 - CGFloat(c2) * 22)
                .opacity(1.0 - c2)
        }
    }

    private func hungryBubble(size: CGFloat) -> some View {
        Text("饿啦")
            .font(.system(size: compactForWatch ? 9 : 11, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color.orange.opacity(0.92), in: Capsule())
            .offset(x: size * 0.36, y: -size * 0.38)
    }
}

private struct PetEarShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY),
            control: CGPoint(x: rect.maxX * 0.92, y: rect.midY)
        )
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.midX, y: rect.minY),
            control: CGPoint(x: rect.maxX * 0.08, y: rect.midY)
        )
        path.closeSubpath()
        return path
    }
}

private struct HappyEyeArc: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY),
            control: CGPoint(x: rect.midX, y: rect.minY)
        )
        return path
    }
}

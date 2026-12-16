import SwiftUI

enum ClearTheme {
    // Three restrained semantic accents across the entire app
    static let activity = Color(red: 0.05, green: 0.58, blue: 0.53)     // Calm Mint Teal
    static let sleep = Color(red: 0.36, green: 0.43, blue: 0.96)        // Quiet Indigo
    static let heart = Color(red: 0.91, green: 0.36, blue: 0.36)        // Soft Coral
    static let amber = Color(red: 0.90, green: 0.57, blue: 0.14)        // Gentle Warm Amber

    // Sleep stage shades (restrained indigo spectrum)
    static let sleepDeep = Color(red: 0.24, green: 0.30, blue: 0.78)
    static let sleepCore = Color(red: 0.42, green: 0.50, blue: 0.96)
    static let sleepREM = Color(red: 0.42, green: 0.73, blue: 0.95)
    static let sleepAwake = Color(red: 0.93, green: 0.64, blue: 0.44)

    static let canvas = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.043, green: 0.051, blue: 0.067, alpha: 1)
            : UIColor(red: 0.965, green: 0.969, blue: 0.976, alpha: 1)
    })

    static let cardSurface = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.094, green: 0.110, blue: 0.137, alpha: 1)
            : UIColor.white
    })

    static let subtleSurface = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.145, green: 0.165, blue: 0.200, alpha: 1)
            : UIColor(red: 0.945, green: 0.953, blue: 0.965, alpha: 1)
    })

    static let cardBorder = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.06)
            : UIColor.black.withAlphaComponent(0.045)
    })

    static let inkPrimary = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.95, green: 0.96, blue: 0.98, alpha: 1)
            : UIColor(red: 0.07, green: 0.09, blue: 0.14, alpha: 1)
    })

    static let inkSecondary = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.63, green: 0.67, blue: 0.74, alpha: 1)
            : UIColor(red: 0.42, green: 0.45, blue: 0.51, alpha: 1)
    })

    static func color(for tone: InsightTone) -> Color {
        switch tone {
        case .activity: return activity
        case .sleep: return sleep
        case .recovery: return heart
        case .caution: return amber
        }
    }

    static func color(for stage: SleepStageKind) -> Color {
        switch stage {
        case .deep: return sleepDeep
        case .core: return sleepCore
        case .rem: return sleepREM
        case .awake: return sleepAwake
        case .inBed: return subtleSurface
        }
    }

    static func color(for zone: Int) -> Color {
        switch zone {
        case 1: return Color(red: 0.58, green: 0.64, blue: 0.72)
        case 2: return Color(red: 0.20, green: 0.68, blue: 0.62)
        case 3: return Color(red: 0.24, green: 0.55, blue: 0.92)
        case 4: return amber
        default: return heart
        }
    }
}

struct ClearCard<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(ClearTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(ClearTheme.cardBorder, lineWidth: 1)
        )
    }
}

struct ClearProgressBar: View {
    let progress: Double
    let tint: Color
    var height: CGFloat = 7

    var body: some View {
        GeometryReader { proxy in
            let clamped = max(0, min(1, progress))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(ClearTheme.subtleSurface)
                Capsule()
                    .fill(tint)
                    .frame(width: max(clamped > 0 ? height : 0, proxy.size.width * clamped))
            }
        }
        .frame(height: height)
    }
}

struct SectionHeaderLabel: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ClearTheme.inkSecondary)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ClearTheme.inkSecondary)
            }
        }
    }
}

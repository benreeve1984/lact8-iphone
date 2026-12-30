import SwiftUI

/// Shared colours and surfaces so every screen reads as one app.
enum Theme {
    static let lt1 = Color(red: 0.13, green: 0.68, blue: 0.45)
    static let lt2 = Color(red: 0.96, green: 0.55, blue: 0.13)
    static let heart = Color(red: 0.92, green: 0.26, blue: 0.37)
    static let lactate = Color.accentColor
    static let cardRadius: CGFloat = 18

    static let pageBackground = Color(.systemGroupedBackground)
    static let cardBackground = Color(.secondarySystemGroupedBackground)
    static let fieldBackground = Color(.tertiarySystemFill)

    static func zoneColor(_ name: String) -> Color {
        switch name {
        case "lightgray": return Color(.systemGray3)
        case "lightblue": return Color(red: 0.45, green: 0.72, blue: 0.95)
        case "lightgreen": return Color(red: 0.50, green: 0.82, blue: 0.55)
        case "green": return lt1
        case "yellow": return Color(red: 0.93, green: 0.76, blue: 0.15)
        case "orange": return lt2
        case "red": return Color(red: 0.90, green: 0.30, blue: 0.26)
        case "darkred": return Color(red: 0.66, green: 0.13, blue: 0.18)
        case "purple": return Color(red: 0.58, green: 0.38, blue: 0.86)
        default: return .accentColor
        }
    }

    static func color(for tone: Insight.Tone) -> Color {
        switch tone {
        case .positive: return lt1
        case .neutral: return .accentColor
        case .caution: return lt2
        }
    }
}

extension View {
    /// Standard rounded card surface.
    func card(padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }

    /// Keeps content readable on iPad by capping its width.
    func readableWidth() -> some View {
        self
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
    }
}

/// Title row used at the top of each card.
struct CardHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
    }
}

extension CardHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle, trailing: { EmptyView() })
    }
}

struct InsightRow: View {
    let insight: Insight

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: insight.icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.color(for: insight.tone))
                .frame(width: 30, height: 30)
                .background(Theme.color(for: insight.tone).opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(insight.title)
                    .font(.subheadline.weight(.semibold))
                Text(insight.detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct EmptyStateView<Actions: View>: View {
    let icon: String
    let title: String
    let message: String
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 96, height: 96)
                .background(Color.accentColor.opacity(0.12))
                .clipShape(Circle())
                .accessibilityHidden(true)

            Text(title)
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            VStack(spacing: 10) {
                actions()
            }
            .padding(.top, 6)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 40)
        .frame(maxWidth: 440)
        .frame(maxWidth: .infinity)
    }
}

/// Brief confirmation shown above the tab bar.
struct ToastView: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "checkmark.circle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(Color.black.opacity(0.82))
            .clipShape(Capsule())
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            .accessibilityAddTraits(.isStaticText)
    }
}

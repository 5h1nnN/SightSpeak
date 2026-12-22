import SwiftUI

extension Color {
    static let canvas = Color(red: 0.96, green: 0.96, blue: 0.93)
    static let ink = Color(red: 0.12, green: 0.20, blue: 0.17)
    static let forest = Color(red: 0.15, green: 0.33, blue: 0.26)
    static let leaf = Color(red: 0.85, green: 0.90, blue: 0.80)
    static let muted = Color(red: 0.36, green: 0.42, blue: 0.37)
    static let warm = Color(red: 0.91, green: 0.84, blue: 0.65)
    static let paper = Color(red: 1, green: 1, blue: 0.98)
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded))
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .foregroundStyle(.white)
            .background(Color.forest, in: RoundedRectangle(cornerRadius: 18))
            .opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.75 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var verticalPadding: CGFloat = 13

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, design: .rounded).weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 14)
            .padding(.vertical, verticalPadding)
            .foregroundStyle(Color.forest)
            .background(Color.leaf, in: RoundedRectangle(cornerRadius: 15))
            .opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.75 : 1)
    }
}

extension View {
    func bottomActionBar() -> some View {
        padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(Color.paper.ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) { Divider() }
    }

    func paperCard(padding: CGFloat = 18) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.paper, in: RoundedRectangle(cornerRadius: 20))
    }
}

/// Keep related controls side by side at standard sizes and give larger
/// accessibility text the full width of the screen.
struct AdaptiveRow<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicType
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        let layout = dynamicType.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
            : AnyLayout(HStackLayout(alignment: .top, spacing: spacing))
        layout { content }
    }
}

struct StateBadge: View {
    let label: String
    let color: Color

    var body: some View {
        Text(label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .foregroundStyle(color)
            .background(color.opacity(0.12), in: Capsule())
    }
}

struct SceneImage: View, Equatable {
    let data: Data?
    var height: CGFloat = 180
    var contentMode: ContentMode = .fill

    var body: some View {
        GeometryReader { geometry in
            if let data, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .frame(width: geometry.size.width, height: height)
                    .clipped()
            } else {
                Color.leaf.overlay(Image(systemName: "photo").font(.largeTitle).foregroundStyle(Color.forest))
            }
        }
        .frame(height: height)
        .background(Color.ink.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityLabel("练习场景图片")
    }
}

extension VocabularyStatus {
    var color: Color {
        switch self {
        case .used: .forest
        case .equivalent: .blue
        case .missing: .brown
        case .misused: .orange
        case .uncertain: .muted
        }
    }
}

extension GoalStatus {
    var color: Color {
        switch self {
        case .covered: .forest
        case .missing: .brown
        case .uncertain: .muted
        }
    }
}

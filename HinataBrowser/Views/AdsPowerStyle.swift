import SwiftUI

/// AdsPower 式视觉体系（2026-12-03 Mitchell 定：界面样貌照 AdsPower 搬，
/// 取代此前的 Safari 玻璃风）。颜色取自 AdsPower 官方 logo 资源实测：
/// 品牌蓝 RGB(30,77,255)，字标深蓝 RGB(31,37,66)。只搬外观与布局，
/// 不涉及它的登录/订阅/账号界面。
enum AdsTheme {
    static let brand = Color(red: 30 / 255, green: 77 / 255, blue: 255 / 255)
    static let navy = Color(red: 31 / 255, green: 37 / 255, blue: 66 / 255)

    /// 环境页的氛围底色：浅蓝白渐变（深色模式下退回系统底色 + 一点品牌蓝）
    static func ambientBackground(_ scheme: ColorScheme) -> LinearGradient {
        if scheme == .dark {
            return LinearGradient(
                colors: [Color(red: 0.07, green: 0.09, blue: 0.16),
                         Color(red: 0.04, green: 0.05, blue: 0.09)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        return LinearGradient(
            colors: [Color(red: 0.91, green: 0.94, blue: 1.0),
                     Color(red: 0.97, green: 0.98, blue: 1.0)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// 卡片面（浅色纯白、深色用系统分组面）
    static let card = Color(UIColor.secondarySystemGroupedBackground)
    /// 页面面
    static let surface = Color(UIColor.systemBackground)

    /// 每个环境一个固定强调色（照 AdsPower 插画里蓝/紫/绿的头像配色），
    /// 按环境 ID 稳定派生，同一个环境永远同一个颜色。
    private static let avatarPalette: [Color] = [
        Color(red: 0.12, green: 0.40, blue: 0.96),   // 蓝
        Color(red: 0.49, green: 0.36, blue: 0.96),   // 紫
        Color(red: 0.10, green: 0.72, blue: 0.42),   // 绿
        Color(red: 0.96, green: 0.55, blue: 0.16),   // 橙
        Color(red: 0.93, green: 0.30, blue: 0.55),   // 粉
        Color(red: 0.10, green: 0.65, blue: 0.75)    // 青
    ]

    static func avatarColor(for id: UUID) -> Color {
        var h: UInt64 = 1469598103934665603
        for b in id.uuidString.utf8 {
            h = (h ^ UInt64(b)) &* 1099511628211
        }
        return avatarPalette[Int(h % UInt64(avatarPalette.count))]
    }
}

/// AdsPower 式标记：品牌蓝圆角方 + 白色蝶形 X（代码绘制，不用它的资源文件）
struct AdsPowerMark: View {
    var size: CGFloat = 26

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(AdsTheme.brand)
            ZStack {
                // 上下三角：半透明白（官方字形里是浅蓝白）
                BowtieX(vertical: false)
                    .fill(Color.white.opacity(0.45))
                // 左右三角：实白——四块在中心相接，对角缝形成 X
                BowtieX(vertical: true)
                    .fill(Color.white)
            }
            .frame(width: size * 0.56, height: size * 0.56)
        }
        .frame(width: size, height: size)
    }

    /// 蝶形 X 的一半：vertical = 左右两三角，否 = 上下两三角
    private struct BowtieX: Shape {
        let vertical: Bool
        func path(in rect: CGRect) -> Path {
            let w = rect.width, h = rect.height
            let cx = w / 2, cy = h / 2
            var p = Path()
            if vertical {
                p.move(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: cx, y: cy))
                p.addLine(to: CGPoint(x: 0, y: h))
                p.closeSubpath()
                p.move(to: CGPoint(x: w, y: 0))
                p.addLine(to: CGPoint(x: cx, y: cy))
                p.addLine(to: CGPoint(x: w, y: h))
                p.closeSubpath()
            } else {
                p.move(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: w, y: 0))
                p.addLine(to: CGPoint(x: cx, y: cy))
                p.closeSubpath()
                p.move(to: CGPoint(x: 0, y: h))
                p.addLine(to: CGPoint(x: w, y: h))
                p.addLine(to: CGPoint(x: cx, y: cy))
                p.closeSubpath()
            }
            return p
        }
    }
}

/// 环境头像：强调色圆 + 白色人形（AdsPower 卡片的头像样式）
struct ProfileAvatar: View {
    let profile: BrowserProfile
    var size: CGFloat = 44

    var body: some View {
        Circle()
            .fill(AdsTheme.avatarColor(for: profile.id))
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.48, weight: .medium))
                    .foregroundStyle(.white)
            )
    }
}

/// 底部表单的抓手（AdsPower 的 sheet 容器都带这个小横条）
struct SheetHandle: View {
    var body: some View {
        Capsule()
            .fill(Color.secondary.opacity(0.35))
            .frame(width: 38, height: 5)
            .padding(.top, 8)
    }
}

/// 主按钮：品牌蓝实心、白字、圆角 12（AdsPower ProfilePrimaryButtonStyle 对应物）
struct AdsPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(AdsTheme.brand, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

/// 次按钮：浅蓝底、品牌蓝字（AdsPower ProfileSecondaryButtonStyle 对应物）
struct AdsSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(AdsTheme.brand)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(AdsTheme.brand.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

/// 筛选 chip（AdsPower ProfileFilterConditionChip 对应物）
struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? .white : .primary)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(isSelected ? AdsTheme.brand : AdsTheme.card,
                            in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(isSelected ? 0 : 0.08),
                                          lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }
}

import SwiftUI

// MARK: - Dark Obsidian & Subtle Crimson-Rose Glassmorphism Tokens

enum Glass {
    static let bgBase = Color(hex: 0x06070C)
    static let bgCardHi = Color(hex: 0x12141F)
    static let bgCardLo = Color(hex: 0x180E15)

    static let text = Color(hex: 0xF8FAFC)
    static let textMuted = Color(hex: 0xCBD5E1)
    static let textDim = Color(hex: 0x94A3B8)

    static let rose = Color(hex: 0xE11D48)
    static let roseSoft = Color(hex: 0xFB7185)
    static let roseLight = Color(hex: 0xFDA4AF)
    static let emerald = Color(hex: 0x10B981)
    static let emeraldLight = Color(hex: 0x6EE7B7)
    static let amber = Color(hex: 0xF59E0B)
    static let amberLight = Color(hex: 0xFDE68A)
    static let slate = Color(hex: 0x64748B)

    static let cornerCard: CGFloat = 20
    static let cornerControl: CGFloat = 12

    static func verdictColor(_ verdict: String) -> Color {
        switch verdict.lowercased() {
        case "safe": return emerald
        case "suspicious": return amber
        case "phishing", "fraud": return roseSoft
        case "unverified", "local": return slate
        default: return roseSoft
        }
    }

    static func verdictTextColor(_ verdict: String) -> Color {
        switch verdict.lowercased() {
        case "safe": return emeraldLight
        case "suspicious": return amberLight
        case "phishing", "fraud": return Color(hex: 0xFECDD3)
        case "unverified", "local": return textMuted
        default: return text
        }
    }
}

extension Color {
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

// MARK: - Dark Phishing Theme Album Backdrop

struct GlassBackdrop: View {
    var serverURL: String
    var albumIndex: Int

    private let albumFiles = [
        "album_1_links.png",
        "album_2_sms.png",
        "album_3_txn.png",
        "album_4_analytics.png"
    ]

    var body: some View {
        let idx = min(max(albumIndex, 0), albumFiles.count - 1)
        let base = serverURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let imgURL = URL(string: "\(base)/assets/\(albumFiles[idx])")

        ZStack {
            Glass.bgBase

            if let imgURL {
                AsyncImage(url: imgURL) { phase in
                    if case .success(let image) = phase {
                        image
                            .resizable()
                            .scaledToFill()
                            .opacity(0.72)
                            .scaleEffect(1.02)
                    }
                }
                .id(idx)
                .transition(.opacity)
            }

            // Dark obsidian atmospheric vignette scrim
            LinearGradient(
                colors: [
                    Color(hex: 0x06070C).opacity(0.54),
                    Color(hex: 0x06070C).opacity(0.76),
                    Color(hex: 0x06070C).opacity(0.90)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            Circle()
                .fill(Glass.rose.opacity(0.16))
                .frame(width: 380, height: 380)
                .blur(radius: 100)
                .offset(x: -180, y: -240)
        }
        .animation(.easeInOut(duration: 0.6), value: idx)
        .ignoresSafeArea()
    }
}

// MARK: - Dark Frosted Glass Containers

struct GlassCard<Content: View>: View {
    var tint: Color? = nil
    var cornerRadius: CGFloat = Glass.cornerCard
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(
                        LinearGradient(
                            colors: [
                                (tint ?? Glass.bgCardHi).opacity(tint == nil ? 0.72 : 0.28),
                                (tint ?? Glass.bgCardLo).opacity(tint == nil ? 0.56 : 0.14)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .overlay(
                shape.stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.20),
                            (tint ?? Glass.roseSoft).opacity(0.22)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            )
            .shadow(color: Color.black.opacity(0.48), radius: 18, x: 0, y: 10)
    }
}

struct GlassSectionHeader: View {
    let index: String
    let title: String
    var badge: String? = nil

    var body: some View {
        HStack(spacing: 10) {
            Text(index)
                .font(.system(.caption2, design: .monospaced).weight(.bold))
                .foregroundColor(Glass.roseLight)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(Glass.roseSoft.opacity(0.18))
                        .overlay(Capsule().stroke(Glass.roseSoft.opacity(0.35), lineWidth: 1))
                )

            Text(title)
                .font(.system(.headline, design: .rounded).weight(.bold))
                .foregroundColor(Glass.text)

            Spacer()

            if let badge {
                Text(badge)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Glass.textMuted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.08))
                            .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
                    )
            }
        }
    }
}

// MARK: - Dark Glass Interactive Controls

struct GlassButtonStyle: ButtonStyle {
    var primary: Bool = false
    var tint: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Glass.cornerControl, style: .continuous)
        let baseFill: LinearGradient = {
            if primary {
                return LinearGradient(
                    colors: [Glass.rose.opacity(0.92), Glass.roseSoft.opacity(0.84)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            let c = tint ?? Color.white
            return LinearGradient(
                colors: [c.opacity(tint == nil ? 0.10 : 0.24), c.opacity(tint == nil ? 0.06 : 0.14)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }()

        let fgColor: Color = {
            if primary { return .white }
            if tint == Glass.emerald { return Glass.emeraldLight }
            if tint != nil { return Glass.roseLight }
            return Glass.text
        }()

        configuration.label
            .font(.system(.caption, design: .rounded).weight(.semibold))
            .foregroundColor(fgColor)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(baseFill)
                }
            )
            .overlay(
                shape.stroke(
                    primary ? Color.white.opacity(0.34) : (tint ?? Color.white).opacity(tint == nil ? 0.18 : 0.42),
                    lineWidth: 1
                )
            )
            .shadow(
                color: primary ? Glass.rose.opacity(0.32) : Color.black.opacity(0.30),
                radius: configuration.isPressed ? 4 : 10,
                x: 0,
                y: configuration.isPressed ? 1 : 4
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct GlassToggle: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                isOn.toggle()
            }
        } label: {
            GlassCard(cornerRadius: 16) {
                HStack(spacing: 12) {
                    ZStack(alignment: isOn ? .trailing : .leading) {
                        Capsule()
                            .fill(
                                isOn
                                ? LinearGradient(colors: [Glass.rose.opacity(0.90), Glass.roseSoft.opacity(0.85)], startPoint: .leading, endPoint: .trailing)
                                : LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.08)], startPoint: .leading, endPoint: .trailing)
                            )
                            .frame(width: 46, height: 26)
                            .overlay(Capsule().stroke(Color.white.opacity(isOn ? 0.45 : 0.20), lineWidth: 1))
                        Circle()
                            .fill(Color.white)
                            .frame(width: 20, height: 20)
                            .padding(3)
                            .shadow(color: .black.opacity(0.45), radius: 3, x: 0, y: 1)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundColor(Glass.text)
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundColor(Glass.textDim)
                    }

                    Spacer()

                    Text(isOn ? "ON" : "OFF")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(isOn ? Glass.roseLight : Glass.textDim)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(isOn ? Glass.roseSoft.opacity(0.22) : Color.white.opacity(0.06))
                                .overlay(Capsule().stroke(isOn ? Glass.roseSoft.opacity(0.45) : Color.white.opacity(0.16), lineWidth: 1))
                        )
                }
            }
        }
        .buttonStyle(.plain)
    }
}

struct GlassTextField: View {
    let label: String
    @Binding var text: String
    var placeholder: String = ""

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Glass.cornerControl, style: .continuous)
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Glass.textMuted)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(.callout, design: .monospaced))
                .foregroundColor(Glass.text)
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .background(Color.black.opacity(0.45))
                .clipShape(shape)
                .overlay(shape.stroke(Color.white.opacity(0.14), lineWidth: 1))
        }
    }
}

// MARK: - Verdict Pills & Luminous Risk Meters

struct GlassTag: View {
    let verdict: String

    var body: some View {
        let accent = Glass.verdictColor(verdict)
        Text(verdict.uppercased())
            .font(.system(size: 11, weight: .bold))
            .tracking(0.5)
            .foregroundColor(Glass.verdictTextColor(verdict))
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(accent.opacity(0.20))
                    .overlay(Capsule().stroke(accent.opacity(0.48), lineWidth: 1))
            )
    }
}

struct GlassRiskMeter: View {
    let score: Double
    let verdict: String

    var body: some View {
        let clamped = min(max(score, 0.0), 1.0)
        let accent = Glass.verdictColor(verdict)

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Risk Score")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Glass.textDim)
                Spacer()
                Text(String(format: "%.1f%%", clamped * 100.0))
                    .font(.system(.caption, design: .monospaced).weight(.bold))
                    .foregroundColor(Glass.text)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [accent.opacity(0.65), accent],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(geo.size.width * CGFloat(clamped), 6))
                        .shadow(color: accent.opacity(0.65), radius: 8, x: 0, y: 0)
                }
            }
            .frame(height: 10)
        }
    }
}

// MARK: - Analytical & Graphical Dashboard Charts

struct GlassRiskTimelineChart: View {
    let recent: [RecentItem]
    @State private var selectedIndex: Int? = nil

    var body: some View {
        let pts = Array(recent.reversed())
        VStack(alignment: .leading, spacing: 10) {
            GlassSectionHeader(index: "TREND", title: "Risk Trajectory (Last 25 Scans)", badge: "\(pts.count) pts")

            if pts.count < 2 {
                Text("Run at least 2 scans to plot the live risk trajectory curve.")
                    .font(.system(.caption))
                    .foregroundColor(Glass.textDim)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.black.opacity(0.35))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                Canvas { ctx, size in
                    let padL: CGFloat = 10
                    let padR: CGFloat = 10
                    let padT: CGFloat = 12
                    let padB: CGFloat = 12
                    let cw = max(size.width - padL - padR, 1)
                    let ch = max(size.height - padT - padB, 1)

                    let thrY = padT + ch * 0.5
                    var thrPath = Path()
                    thrPath.move(to: CGPoint(x: padL, y: thrY))
                    thrPath.addLine(to: CGPoint(x: padL + cw, y: thrY))
                    ctx.stroke(thrPath, with: .color(Glass.roseSoft.opacity(0.40)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                    let coords: [CGPoint] = pts.enumerated().map { idx, item in
                        let x = padL + (CGFloat(idx) / CGFloat(pts.count - 1)) * cw
                        let y = padT + (1.0 - min(max(item.score, 0), 1)) * ch
                        return CGPoint(x: x, y: y)
                    }

                    var line = Path()
                    var area = Path()
                    for (idx, pt) in coords.enumerated() {
                        if idx == 0 {
                            line.move(to: pt)
                            area.move(to: CGPoint(x: pt.x, y: padT + ch))
                            area.addLine(to: pt)
                        } else {
                            line.addLine(to: pt)
                            area.addLine(to: pt)
                        }
                    }
                    if let last = coords.last {
                        area.addLine(to: CGPoint(x: last.x, y: padT + ch))
                        area.closeSubpath()
                    }

                    ctx.fill(
                        area,
                        with: .linearGradient(
                            Gradient(colors: [Glass.roseSoft.opacity(0.38), Glass.rose.opacity(0.03)]),
                            startPoint: CGPoint(x: 0, y: padT),
                            endPoint: CGPoint(x: 0, y: padT + ch)
                        )
                    )
                    ctx.stroke(line, with: .color(Glass.roseSoft), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                    for (idx, pt) in coords.enumerated() {
                        let c = Glass.verdictColor(pts[idx].verdict)
                        let r: CGFloat = selectedIndex == idx ? 6 : 4
                        let rect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
                        ctx.fill(Path(ellipseIn: rect), with: .color(c))
                        ctx.stroke(Path(ellipseIn: rect), with: .color(Glass.bgBase), lineWidth: 1.5)
                    }
                }
                .frame(height: 160)
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let loc):
                        let idx = Int(((loc.x / 460.0) * CGFloat(pts.count - 1)).rounded())
                        selectedIndex = min(max(idx, 0), pts.count - 1)
                    case .ended:
                        selectedIndex = nil
                    }
                }

                let tipText: String = {
                    if let idx = selectedIndex, pts.indices.contains(idx) {
                        let r = pts[idx]
                        let label = r.kind == "txn" ? "Transaction" : r.input
                        return "#\(r.id) [\(r.verdict)] \(String(format: "%.1f%%", r.score * 100)) · \(label)"
                    }
                    return "Hover chart points to inspect recent risk score trajectory."
                }()
                Text(tipText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(Glass.textMuted)
                    .lineLimit(1)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.black.opacity(0.45))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 1))
            }
        }
    }
}

struct GlassVerdictChart: View {
    let counts: [VerdictCount]

    private var grouped: [(verdict: String, total: Int, start: Double, end: Double)] {
        var map: [String: Int] = [:]
        for item in counts {
            map[item.verdict, default: 0] += item.n
        }
        let sorted = map.map { ($0.key, $0.value) }.sorted { $0.1 > $1.1 }
        let sum = max(sorted.reduce(0) { $0 + $1.1 }, 1)
        var acc = 0.0
        return sorted.map { verdict, total in
            let frac = Double(total) / Double(sum)
            let out = (verdict: verdict, total: total, start: acc, end: acc + frac)
            acc += frac
            return out
        }
    }

    var body: some View {
        let items = grouped
        let total = items.reduce(0) { $0 + $1.total }

        VStack(alignment: .leading, spacing: 12) {
            GlassSectionHeader(index: "DIST", title: "Verdict Breakdown", badge: "\(total) checks")

            if items.isEmpty {
                Text("No checks recorded yet. Run a scan to populate telemetry.")
                    .font(.system(.caption))
                    .foregroundColor(Glass.textDim)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.black.opacity(0.35))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                HStack(spacing: 16) {
                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.08), lineWidth: 16)
                        ForEach(items, id: \.verdict) { item in
                            Circle()
                                .trim(from: item.start, to: item.end)
                                .stroke(Glass.verdictColor(item.verdict), style: StrokeStyle(lineWidth: 16, lineCap: .butt))
                                .rotationEffect(.degrees(-90))
                        }
                        VStack(spacing: 1) {
                            Text("\(total)")
                                .font(.system(.title3, design: .monospaced).weight(.bold))
                                .foregroundColor(Glass.text)
                            Text("TOTAL")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(Glass.textDim)
                        }
                    }
                    .frame(width: 118, height: 118)

                    VStack(spacing: 6) {
                        ForEach(items, id: \.verdict) { item in
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(Glass.verdictColor(item.verdict))
                                    .frame(width: 9, height: 9)
                                Text(item.verdict)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(Glass.text)
                                Spacer()
                                Text("\(item.total) (\(Int((Double(item.total) / Double(max(total, 1)) * 100).rounded()))%)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(Glass.textMuted)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.05))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.09), lineWidth: 1))
                        }
                    }
                }
            }
        }
    }
}

struct GlassConfusionMatrix: View {
    let title: String
    let matrix: ConfusionMatrix

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Glass.textMuted)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                cell("TN", matrix.tn, Glass.emerald, Glass.emeraldLight)
                cell("FP", matrix.fp, Glass.amber, Glass.amberLight)
                cell("FN", matrix.fn, Glass.rose, Glass.roseLight)
                cell("TP", matrix.tp, Glass.roseSoft, Color(hex: 0xFECDD3))
            }
        }
    }

    private func cell(_ label: String, _ val: Int, _ accent: Color, _ textColor: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return HStack {
            Text(label)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
            Spacer()
            Text("\(val)")
                .font(.system(.callout, design: .monospaced).weight(.bold))
        }
        .foregroundColor(textColor)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(accent.opacity(0.16))
        .clipShape(shape)
        .overlay(shape.stroke(accent.opacity(0.32), lineWidth: 1))
    }
}

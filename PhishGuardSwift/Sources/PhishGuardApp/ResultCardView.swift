import SwiftUI

struct ResultCardView: View {
    let item: CheckResult
    let feedbackState: Int?
    let onFeedback: (Int) -> Void

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    GlassTag(verdict: item.verdict)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.url)
                            .font(.system(.callout, design: .monospaced).weight(.semibold))
                            .foregroundColor(Glass.text)
                            .textSelection(.enabled)
                        Text("Check #\(item.id)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(Glass.textDim)
                    }

                    Spacer()
                }

                GlassRiskMeter(score: item.score, verdict: item.verdict)

                if let lookups = item.lookup, !lookups.isEmpty {
                    HStack(spacing: 8) {
                        Text("OSINT:")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Glass.textMuted)
                        ForEach(lookups, id: \.self) { pair in
                            if pair.count >= 2, let dest = URL(string: pair[1]) {
                                Link(destination: dest) {
                                    Text(pair[0])
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(Glass.roseLight)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(
                                            Capsule()
                                                .fill(Glass.roseSoft.opacity(0.16))
                                                .overlay(Capsule().stroke(Glass.roseSoft.opacity(0.34), lineWidth: 1))
                                        )
                                }
                            }
                        }
                    }
                }

                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.18), Color.white.opacity(0.03)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(height: 1)

                VStack(alignment: .leading, spacing: 8) {
                    Text("SHAP & Rule Signals")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Glass.textMuted)

                    ForEach(item.reasons) { reason in
                        ReasonRowView(reason: reason)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        onFeedback(1)
                    } label: {
                        Text(feedbackState == 1 ? "✓ Marked Bad" : "It's Bad")
                    }
                    .buttonStyle(GlassButtonStyle(tint: feedbackState == 1 ? Glass.rose : nil))

                    Button {
                        onFeedback(0)
                    } label: {
                        Text(feedbackState == 0 ? "✓ Marked Safe" : "It's Safe")
                    }
                    .buttonStyle(GlassButtonStyle(tint: feedbackState == 0 ? Glass.emerald : nil))

                    Spacer()
                }
                .padding(.top, 2)
            }
        }
    }
}

struct ReasonRowView: View {
    let reason: ReasonItem

    var body: some View {
        let accent = reason.raisesRisk ? Glass.roseSoft : Glass.emerald
        let signText = reason.raisesRisk ? Glass.roseLight : Glass.emeraldLight
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

        HStack(alignment: .top, spacing: 10) {
            Text(reason.raisesRisk ? "+" : "−")
                .font(.system(.caption, design: .monospaced).weight(.bold))
                .foregroundColor(signText)
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(accent.opacity(0.20))
                        .overlay(Circle().stroke(accent.opacity(0.42), lineWidth: 1))
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(reason.text)
                    .font(.system(size: 13))
                    .foregroundColor(Glass.text)
                Text("\(reason.effect) · impact \(String(format: "%.3f", reason.impact))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(reason.raisesRisk ? Glass.roseSoft : Glass.textDim)
            }

            Spacer()
        }
        .padding(9)
        .background(Color.white.opacity(0.05))
        .clipShape(shape)
        .overlay(shape.stroke(Color.white.opacity(0.09), lineWidth: 1))
    }
}

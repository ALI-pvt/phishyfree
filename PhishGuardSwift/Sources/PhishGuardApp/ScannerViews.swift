import SwiftUI
import UniformTypeIdentifiers

// MARK: - 01 // LINKS, PHONES & PDF

struct LinksAndPDFView: View {
    @ObservedObject var vm: PhishGuardViewModel
    @State private var showPDFPicker = false

    private let demoPayload = [
        "https://www.google.com",
        "https://github.com/login",
        "https://en.wikipedia.org/wiki/Phishing",
        "https://www.amazon.in",
        "http://paypal-secure-login.verify-account.xyz/signin.php?id=88123",
        "http://192.168.12.5/bank/update/confirm.html",
        "http://bit.ly/3xFreeGift",
        "http://secure-upi-kyc-update.top/login?ref=abc@verify",
        "9876543210",
        "9999999999",
        "+91 1409876543",
        "112",
        "tel:+919876543210",
        "http://localhost:8000"
    ].joined(separator: "\n")

    private var liveChips: [(String, Bool)] {
        let lines = vm.urlsInput
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return [] }
        var out: [(String, Bool)] = [("\(lines.count) queued", false)]
        let httpCount = lines.filter { $0.lowercased().hasPrefix("http://") }.count
        if httpCount > 0 { out.append(("\(httpCount) non-HTTPS", true)) }
        let badTld = lines.filter { $0.range(of: #"\.(xyz|top|tk|ml|ga|cf|gq|click|zip|icu)(/|$|\?)"#, options: [.regularExpression, .caseInsensitive]) != nil }.count
        if badTld > 0 { out.append(("\(badTld) risky TLD", true)) }
        let ipCount = lines.filter { $0.range(of: #"\b\d{1,3}(\.\d{1,3}){3}\b"#, options: .regularExpression) != nil }.count
        if ipCount > 0 { out.append(("\(ipCount) raw IP", true)) }
        return out
    }

    var body: some View {
        let editorShape = RoundedRectangle(cornerRadius: Glass.cornerControl, style: .continuous)

        VStack(alignment: .leading, spacing: 16) {
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    GlassSectionHeader(index: "01", title: "Link, Phone & PDF Scanner", badge: "Live Heuristic + ML")

                    Text("Enter one URL or phone number per line (live signal preview updates as you type)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Glass.textMuted)

                    TextEditor(text: $vm.urlsInput)
                        .scrollContentBackground(.hidden)
                        .font(.system(.callout, design: .monospaced))
                        .foregroundColor(Glass.text)
                        .frame(minHeight: 120, maxHeight: 170)
                        .padding(10)
                        .background(Color.black.opacity(0.45))
                        .clipShape(editorShape)
                        .overlay(editorShape.stroke(Color.white.opacity(0.14), lineWidth: 1))

                    LivePreviewStrip(title: "Live pre-scan inspection", chips: liveChips)

                    HStack(spacing: 10) {
                        Button("Scan Links") {
                            Task { await vm.runLinkScan() }
                        }
                        .buttonStyle(GlassButtonStyle(primary: true))
                        .disabled(vm.isBusy)

                        Button("Load Demo Set") {
                            vm.urlsInput = demoPayload
                        }
                        .buttonStyle(GlassButtonStyle())

                        Button("Scan PDF") {
                            showPDFPicker = true
                        }
                        .buttonStyle(GlassButtonStyle(tint: Glass.roseSoft))
                        .disabled(vm.isBusy)

                        Spacer()
                    }
                }
            }

            if let pdf = vm.pdfResult {
                GlassCard(tint: pdf.pdf_warnings.isEmpty ? nil : Glass.rose) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("PDF Audit Verdict")
                                .font(.system(.subheadline, design: .rounded).weight(.bold))
                                .foregroundColor(Glass.text)
                            Spacer()
                            GlassTag(verdict: pdf.verdict)
                        }
                        if pdf.pdf_warnings.isEmpty {
                            Text("No suspicious PDF structure flags (/JS, /OpenAction, /Launch, /EmbeddedFile).")
                                .font(.system(size: 13))
                                .foregroundColor(Glass.textMuted)
                        } else {
                            ForEach(pdf.pdf_warnings, id: \.self) { warn in
                                Text("• \(warn)")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(Color(hex: 0xFECDD3))
                            }
                        }
                    }
                }
            }

            if !vm.linkResults.isEmpty {
                GlassSectionHeader(index: "OUT", title: "Scan Findings", badge: "\(vm.linkResults.count) items")
                ForEach(vm.linkResults) { item in
                    ResultCardView(
                        item: item,
                        feedbackState: vm.feedbackMap[item.id]
                    ) { label in
                        Task { await vm.submitFeedback(id: item.id, label: label) }
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $showPDFPicker,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task { await vm.runPDFScan(fileURL: url) }
            case .failure(let err):
                vm.errorMessage = err.localizedDescription
            }
        }
    }
}

// MARK: - 02 // SMS & EMAIL MESSAGE SCANNER

struct MessageScanView: View {
    @ObservedObject var vm: PhishGuardViewModel

    private var liveChips: [(String, Bool)] {
        let trimmed = vm.messageInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let low = trimmed.lowercased()
        let urgent = ["urgent", "immediately", "blocked", "suspended", "kyc", "verify your", "prize", "lottery"].filter { low.contains($0) }
        let secrets = ["otp", "password", "pin", "cvv", "aadhaar", "pan card"].filter { low.contains($0) }
        var out: [(String, Bool)] = []
        out.append(urgent.isEmpty ? ("0 urgency cues", false) : ("\(urgent.count) urgency cue(s)", true))
        if !secrets.isEmpty {
            out.append(("asks: \(secrets.joined(separator: ", "))", true))
        }
        return out
    }

    var body: some View {
        let editorShape = RoundedRectangle(cornerRadius: Glass.cornerControl, style: .continuous)

        VStack(alignment: .leading, spacing: 16) {
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    GlassSectionHeader(index: "02", title: "SMS / Email Inspector", badge: "Live NLP + Links")

                    Text("Paste suspicious message text (live urgency & credential detector)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Glass.textMuted)

                    TextEditor(text: $vm.messageInput)
                        .scrollContentBackground(.hidden)
                        .font(.system(.callout, design: .monospaced))
                        .foregroundColor(Glass.text)
                        .frame(minHeight: 130, maxHeight: 180)
                        .padding(10)
                        .background(Color.black.opacity(0.45))
                        .clipShape(editorShape)
                        .overlay(editorShape.stroke(Color.white.opacity(0.14), lineWidth: 1))

                    LivePreviewStrip(title: "Live NLP pre-check (\(vm.messageInput.count) chars)", chips: liveChips)

                    HStack(spacing: 8) {
                        Button("Scan Message") {
                            Task { await vm.runMessageScan() }
                        }
                        .buttonStyle(GlassButtonStyle(primary: true))
                        .disabled(vm.isBusy)

                        Button("Preset: KYC Scam") {
                            vm.messageInput = "URGENT! Dear customer, your SBI account is BLOCKED within 24 hours. Update your KYC immediately with OTP and PAN card at http://secure-sbi-kyc.xyz/verify or call 9876543210!!!"
                        }
                        .buttonStyle(GlassButtonStyle())

                        Button("Preset: Safe") {
                            vm.messageInput = "Hi team, meeting notes are uploaded to https://github.com/login for review."
                        }
                        .buttonStyle(GlassButtonStyle())

                        Spacer()
                    }
                }
            }

            if let res = vm.textResult {
                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Message Verdict")
                                .font(.system(.subheadline, design: .rounded).weight(.bold))
                                .foregroundColor(Glass.text)
                            Spacer()
                            GlassTag(verdict: res.verdict)
                        }
                        GlassRiskMeter(score: res.score, verdict: res.verdict)

                        if !res.reasons.isEmpty {
                            Rectangle()
                                .fill(Color.white.opacity(0.14))
                                .frame(height: 1)
                            ForEach(res.reasons) { r in
                                ReasonRowView(reason: r)
                            }
                        }
                    }
                }

                if !res.links.isEmpty {
                    GlassSectionHeader(index: "EXT", title: "Extracted Links & Numbers", badge: "\(res.links.count)")
                    ForEach(res.links) { item in
                        ResultCardView(
                            item: item,
                            feedbackState: vm.feedbackMap[item.id]
                        ) { label in
                            Task { await vm.submitFeedback(id: item.id, label: label) }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 03 // TRANSACTION RISK ANALYZER

struct TransactionScanView: View {
    @ObservedObject var vm: PhishGuardViewModel

    private var liveChips: [(String, Bool)] {
        var out: [(String, Bool)] = []
        out.append((Int(vm.txnNewDevice) ?? 0) != 0 ? ("New Device", true) : ("Known Device", false))
        out.append((Int(vm.txnForeign) ?? 0) != 0 ? ("Foreign", true) : ("Domestic", false))
        if (Int(vm.txnHour) ?? 12) < 5 { out.append(("Late Night", true)) }
        if (Double(vm.txnMerchantRisk) ?? 0) >= 0.5 { out.append(("High Merchant Risk", true)) }
        if (Double(vm.txnAmountVsAvg) ?? 1) >= 4 { out.append(("\(vm.txnAmountVsAvg)x Avg", true)) }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    GlassSectionHeader(index: "03", title: "Transaction Risk Engine", badge: "XGBoost + SHAP")

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 10)], spacing: 10) {
                        GlassTextField(label: "Amount", text: $vm.txnAmount)
                        GlassTextField(label: "Hour (0-23)", text: $vm.txnHour)
                        GlassTextField(label: "New Device (0/1)", text: $vm.txnNewDevice)
                        GlassTextField(label: "Foreign (0/1)", text: $vm.txnForeign)
                        GlassTextField(label: "Merchant Risk (0-1)", text: $vm.txnMerchantRisk)
                        GlassTextField(label: "Txns Last Hour", text: $vm.txnVelocity)
                        GlassTextField(label: "Distance Home (km)", text: $vm.txnDistance)
                        GlassTextField(label: "Account Age (days)", text: $vm.txnAccountAge)
                        GlassTextField(label: "Amount vs Avg", text: $vm.txnAmountVsAvg)
                    }

                    LivePreviewStrip(title: "Live parameter indicators", chips: liveChips)

                    HStack(spacing: 10) {
                        Button("Check Transaction") {
                            Task { await vm.runTransactionScan() }
                        }
                        .buttonStyle(GlassButtonStyle(primary: true))
                        .disabled(vm.isBusy)

                        Button("Preset: High Risk") {
                            vm.applyHighRiskTxnPreset()
                        }
                        .buttonStyle(GlassButtonStyle())

                        Button("Preset: Normal") {
                            vm.applySafeTxnPreset()
                        }
                        .buttonStyle(GlassButtonStyle())

                        Spacer()
                    }
                }
            }

            if let res = vm.txnResult {
                ResultCardView(
                    item: res,
                    feedbackState: vm.feedbackMap[res.id]
                ) { label in
                    Task { await vm.submitFeedback(id: res.id, label: label) }
                }
            }
        }
    }
}

// MARK: - 04 // ANALYTICAL & GRAPHICAL TELEMETRY DASHBOARD

struct DashboardView: View {
    @ObservedObject var vm: PhishGuardViewModel
    @State private var selectedFilter = "ALL"

    private let filterOptions = ["ALL", "Phishing", "Fraud", "Suspicious", "Safe", "Local", "Unverified"]

    var body: some View {
        let filteredRecent = selectedFilter == "ALL"
            ? vm.recent
            : vm.recent.filter { $0.verdict == selectedFilter }

        VStack(alignment: .leading, spacing: 16) {
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    GlassSectionHeader(index: "04", title: "Security Analytics & Model Lab", badge: "Live Telemetry")

                    HStack(spacing: 10) {
                        Button("Refresh Analytics") {
                            Task { await vm.loadDashboard() }
                        }
                        .buttonStyle(GlassButtonStyle(tint: Glass.roseSoft))

                        Button("Retrain URL Model") {
                            Task { await vm.triggerRetrain(kind: "url") }
                        }
                        .buttonStyle(GlassButtonStyle(primary: true))

                        Button("Retrain TXN Model") {
                            Task { await vm.triggerRetrain(kind: "txn") }
                        }
                        .buttonStyle(GlassButtonStyle())

                        Spacer()
                    }

                    if let rt = vm.retrainBanner {
                        Text(rt)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Color(hex: 0xFECDD3))
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Glass.rose.opacity(0.20))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Glass.roseSoft.opacity(0.40), lineWidth: 1))
                    }
                }
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
                kpiCard("Total Checks", "\(vm.totalScansCount)", "Logged in SQLite")
                kpiCard("Threat Rate", vm.threatRateText, "Phishing + Fraud")
                kpiCard("Recent Avg Risk", vm.avgRiskText, "Last \(vm.recent.count) scans")
                kpiCard("Feedback Applied", "\(vm.totalFeedbackCount)", "URL + TXN corrections")
            }

            GlassCard {
                GlassRiskTimelineChart(recent: vm.recent)
            }

            if let stats = vm.stats {
                GlassCard {
                    GlassVerdictChart(counts: stats.counts)
                }

                GlassCard {
                    VStack(alignment: .leading, spacing: 12) {
                        GlassSectionHeader(index: "CMP", title: "Algorithm Benchmark", badge: "PR-AUC & Recall")

                        ForEach(stats.comparison.keys.sorted(), id: \.self) { kind in
                            if let models = stats.comparison[kind] {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(kind == "url" ? "Link Model Candidates (Rose: PR-AUC · Green: Recall)" : "Transaction Model Candidates (Rose: PR-AUC · Green: Recall)")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(Glass.textMuted)

                                    ForEach(models.keys.sorted(), id: \.self) { name in
                                        if let m = models[name] {
                                            let rowShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            VStack(alignment: .leading, spacing: 5) {
                                                HStack {
                                                    Text(name)
                                                        .font(.system(size: 12, weight: .semibold))
                                                        .foregroundColor(Glass.text)
                                                    Spacer()
                                                    Text("PR \(String(format: "%.3f", m.pr_auc)) · Rec \(String(format: "%.3f", m.recall)) · FPR \(String(format: "%.2f%%", m.false_positive_rate * 100))")
                                                        .font(.system(size: 11, design: .monospaced))
                                                        .foregroundColor(Glass.textMuted)
                                                }
                                                miniBar(value: m.pr_auc, color: Glass.roseSoft)
                                                miniBar(value: m.recall, color: Glass.emerald)
                                            }
                                            .padding(10)
                                            .background(Color.white.opacity(0.05))
                                            .clipShape(rowShape)
                                            .overlay(rowShape.stroke(Color.white.opacity(0.10), lineWidth: 1))
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                GlassCard {
                    VStack(alignment: .leading, spacing: 12) {
                        GlassSectionHeader(index: "ML", title: "Deployed Models & Confusion Heatmaps", badge: "XGBoost")

                        ForEach(stats.metrics.keys.sorted(), id: \.self) { key in
                            if let m = stats.metrics[key] {
                                let panelShape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text("\(key.uppercased()) Model")
                                            .font(.system(.callout, design: .rounded).weight(.bold))
                                            .foregroundColor(Glass.text)
                                        Spacer()
                                        Text("Feedback used: \(stats.feedback_used[key] ?? 0)")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundColor(Glass.textMuted)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 3)
                                            .background(Capsule().fill(Color.white.opacity(0.08)))
                                    }

                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 115), spacing: 8)], spacing: 8) {
                                        metricTile("ROC-AUC", String(format: "%.3f", m.roc_auc))
                                        metricTile("PR-AUC", String(format: "%.3f", m.pr_auc))
                                        metricTile("Precision", String(format: "%.3f", m.precision))
                                        metricTile("Recall", String(format: "%.3f", m.recall))
                                        metricTile("FPR", String(format: "%.2f%%", m.false_positive_rate * 100))
                                    }

                                    GlassConfusionMatrix(title: "\(key.uppercased()) Confusion Matrix", matrix: m.confusion)
                                }
                                .padding(12)
                                .background(Color.black.opacity(0.35))
                                .clipShape(panelShape)
                                .overlay(panelShape.stroke(Color.white.opacity(0.12), lineWidth: 1))
                            }
                        }
                    }
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    GlassSectionHeader(index: "LOG", title: "Live Audit Stream", badge: "\(filteredRecent.count) rows")

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(filterOptions, id: \.self) { opt in
                                let active = selectedFilter == opt
                                Button(opt) { selectedFilter = opt }
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(active ? .white : Glass.textMuted)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        Capsule().fill(active ? Glass.rose : Color.white.opacity(0.07))
                                            .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
                                    )
                                    .buttonStyle(.plain)
                            }
                        }
                    }

                    if filteredRecent.isEmpty {
                        Text("No audit records matching \(selectedFilter).")
                            .font(.system(.caption))
                            .foregroundColor(Glass.textDim)
                    } else {
                        ForEach(filteredRecent) { item in
                            let rowShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
                            HStack(alignment: .top, spacing: 10) {
                                GlassTag(verdict: item.verdict)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.kind == "txn" ? "Transaction" : item.input)
                                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                        .foregroundColor(Glass.text)
                                        .lineLimit(2)
                                    if let top = item.reasons.first {
                                        Text(top.text)
                                            .font(.system(size: 11))
                                            .foregroundColor(Glass.textDim)
                                    }
                                }
                                Spacer()
                                Text(String(format: "%.1f%%", item.score * 100))
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundColor(Glass.text)
                            }
                            .padding(10)
                            .background(Color.white.opacity(0.05))
                            .clipShape(rowShape)
                            .overlay(rowShape.stroke(Color.white.opacity(0.09), lineWidth: 1))
                        }
                    }
                }
            }
        }
        .task {
            if vm.stats == nil {
                await vm.loadDashboard()
            }
        }
    }

    private func kpiCard(_ title: String, _ value: String, _ sub: String) -> some View {
        GlassCard(cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Glass.textMuted)
                Text(value)
                    .font(.system(.title2, design: .monospaced).weight(.bold))
                    .foregroundColor(Glass.text)
                Text(sub)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Glass.roseLight)
            }
        }
    }

    private func miniBar(value: Double, color: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Glass.rose.opacity(0.08))
                Capsule()
                    .fill(color.opacity(0.85))
                    .frame(width: max(geo.size.width * CGFloat(min(max(value, 0), 1)), 4))
            }
        }
        .frame(height: 7)
    }

    private func metricTile(_ label: String, _ value: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(Glass.textDim)
            Text(value)
                .font(.system(.callout, design: .monospaced).weight(.bold))
                .foregroundColor(Glass.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(Color.white.opacity(0.05))
        .clipShape(shape)
        .overlay(shape.stroke(Color.white.opacity(0.10), lineWidth: 1))
    }
}

struct LivePreviewStrip: View {
    let title: String
    let chips: [(String, Bool)]

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 11))
                .foregroundColor(Glass.textMuted)
            Spacer()
            HStack(spacing: 6) {
                ForEach(Array(chips.enumerated()), id: \.offset) { _, chip in
                    Text(chip.0)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(chip.1 ? Glass.roseLight : Glass.emeraldLight)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill((chip.1 ? Glass.roseSoft : Glass.emerald).opacity(0.18))
                                .overlay(Capsule().stroke((chip.1 ? Glass.roseSoft : Glass.emerald).opacity(0.35), lineWidth: 1))
                        )
                }
            }
        }
        .padding(9)
        .background(Color.black.opacity(0.38))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 1))
    }
}

import SwiftUI

enum PhishTab: Int, CaseIterable, Identifiable {
    case links = 0
    case message = 1
    case txn = 2
    case dashboard = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .links: return "01 · Links & PDF"
        case .message: return "02 · SMS & Email"
        case .txn: return "03 · Transaction"
        case .dashboard: return "04 · Analytics"
        }
    }

    var albumName: String {
        switch self {
        case .links: return "Album 01/04 · Hook Mesh"
        case .message: return "Album 02/04 · Intercepted Streams"
        case .txn: return "Album 03/04 · Fraud Radar"
        case .dashboard: return "Album 04/04 · SOC Horizon"
        }
    }
}

@MainActor
final class PhishGuardViewModel: ObservableObject {
    @Published var serverURL = "http://127.0.0.1:8000" {
        didSet { api.baseURLString = serverURL }
    }
    @Published var deepScan = false
    @Published var liveMode = true
    @Published var selectedTab: PhishTab = .links
    @Published var albumIndex: Int = 0
    @Published var isBusy = false
    @Published var isConnected = false
    @Published var errorMessage: String?

    @Published var urlsInput = ""
    @Published var linkResults: [CheckResult] = []
    @Published var pdfResult: PdfScanResult?

    @Published var messageInput = ""
    @Published var textResult: TextScanResult?

    @Published var txnAmount = "9000"
    @Published var txnHour = "2"
    @Published var txnNewDevice = "1"
    @Published var txnForeign = "1"
    @Published var txnMerchantRisk = "0.7"
    @Published var txnVelocity = "4"
    @Published var txnDistance = "300"
    @Published var txnAccountAge = "20"
    @Published var txnAmountVsAvg = "8"
    @Published var txnResult: CheckResult?

    @Published var stats: StatsResult?
    @Published var recent: [RecentItem] = []
    @Published var retrainBanner: String?
    @Published var feedbackMap: [Int: Int] = [:]
    @Published var lastSyncText = "—"

    private let api = PhishGuardAPI()

    var totalScansCount: Int {
        stats?.counts.reduce(0) { $0 + $1.n } ?? 0
    }

    var threatRateText: String {
        guard let counts = stats?.counts else { return "—" }
        let total = counts.reduce(0) { $0 + $1.n }
        let threats = counts.filter { $0.verdict == "Phishing" || $0.verdict == "Fraud" }.reduce(0) { $0 + $1.n }
        return total > 0 ? String(format: "%.1f%%", Double(threats) / Double(total) * 100) : "0.0%"
    }

    var avgRiskText: String {
        guard !recent.isEmpty else { return "0.0%" }
        let avg = recent.reduce(0.0) { $0 + $1.score } / Double(recent.count)
        return String(format: "%.1f%%", avg * 100)
    }

    var totalFeedbackCount: Int {
        stats?.feedback_used.values.reduce(0, +) ?? 0
    }

    func applyHighRiskTxnPreset() {
        txnAmount = "9000"; txnHour = "2"; txnNewDevice = "1"; txnForeign = "1"
        txnMerchantRisk = "0.7"; txnVelocity = "4"; txnDistance = "300"; txnAccountAge = "20"; txnAmountVsAvg = "8"
    }

    func applySafeTxnPreset() {
        txnAmount = "420"; txnHour = "14"; txnNewDevice = "0"; txnForeign = "0"
        txnMerchantRisk = "0.08"; txnVelocity = "0"; txnDistance = "2"; txnAccountAge = "1450"; txnAmountVsAvg = "1.1"
    }

    func runLinkScan() async {
        let lines = urlsInput
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return }

        await execute {
            pdfResult = nil
            linkResults = try await api.checkURLs(lines, deep: deepScan)
            await refreshTelemetryQuietly()
        }
    }

    func runPDFScan(fileURL: URL) async {
        await execute {
            let scoped = fileURL.startAccessingSecurityScopedResource()
            defer { if scoped { fileURL.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: fileURL)
            let res = try await api.scanPDF(fileData: data, filename: fileURL.lastPathComponent)
            pdfResult = res
            linkResults = res.links
            await refreshTelemetryQuietly()
        }
    }

    func runMessageScan() async {
        let text = messageInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        await execute {
            textResult = try await api.scanText(text, deep: deepScan)
            await refreshTelemetryQuietly()
        }
    }

    func runTransactionScan() async {
        let req = TxnReq(
            amount: Double(txnAmount) ?? 0,
            hour: Int(txnHour) ?? 0,
            is_new_device: Int(txnNewDevice) ?? 0,
            is_foreign: Int(txnForeign) ?? 0,
            merchant_risk: Double(txnMerchantRisk) ?? 0,
            txns_last_hour: Int(txnVelocity) ?? 0,
            distance_from_home_km: Double(txnDistance) ?? 0,
            account_age_days: Int(txnAccountAge) ?? 0,
            amount_vs_avg: Double(txnAmountVsAvg) ?? 1
        )
        await execute {
            txnResult = try await api.checkTransaction(req)
            await refreshTelemetryQuietly()
        }
    }

    func submitFeedback(id: Int, label: Int) async {
        await execute {
            _ = try await api.sendFeedback(id: id, label: label)
            feedbackMap[id] = label
            await refreshTelemetryQuietly()
        }
    }

    func triggerRetrain(kind: String) async {
        await execute {
            let res = try await api.retrain(kind: kind)
            if let err = res.error {
                retrainBanner = err
            } else if let used = res.feedback_used, let before = res.before, let after = res.after {
                retrainBanner = String(
                    format: "Retrained %@ with %d feedback corrections · FPR %.2f%% → %.2f%% · Recall %.1f%% → %.1f%%",
                    kind.uppercased(), used,
                    before.false_positive_rate * 100, after.false_positive_rate * 100,
                    before.recall * 100, after.recall * 100
                )
            }
            await refreshTelemetryQuietly()
        }
    }

    func loadDashboard() async {
        await execute {
            async let s = api.fetchStats()
            async let r = api.fetchRecent()
            stats = try await s
            recent = try await r
            lastSyncText = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        }
    }

    func refreshTelemetryQuietly() async {
        do {
            async let s = api.fetchStats()
            async let r = api.fetchRecent()
            stats = try await s
            recent = try await r
            isConnected = true
            lastSyncText = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        } catch {
            // Keep scan results visible even if telemetry refresh lags
        }
    }

    private func execute(_ work: () async throws -> Void) async {
        isBusy = true
        errorMessage = nil
        do {
            try await work()
            isConnected = true
        } catch {
            isConnected = false
            errorMessage = error.localizedDescription
        }
        isBusy = false
    }
}

@main
struct PhishGuardApp: App {
    @StateObject private var vm = PhishGuardViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(vm: vm)
                #if os(macOS)
                .frame(minWidth: 940, minHeight: 720)
                #endif
        }
    }
}

struct ContentView: View {
    @ObservedObject var vm: PhishGuardViewModel
    @State private var showServerConfig = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                GlassBackdrop(
                    serverURL: vm.serverURL,
                    albumIndex: vm.albumIndex
                )

                VStack(alignment: .leading, spacing: 12) {
                    headerBar
                    liveTickerBar

                    if showServerConfig {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 8) {
                                GlassTextField(
                                    label: "FastAPI Backend Endpoint (app.py)",
                                    text: $vm.serverURL,
                                    placeholder: "http://127.0.0.1:8000"
                                )
                                Text("Run python app.py (use your Mac LAN IP when testing on a physical iOS device).")
                                    .font(.system(size: 11))
                                    .foregroundColor(Glass.textMuted)
                            }
                        }
                    }

                    GlassToggle(
                        title: "Deep Scan Mode",
                        subtitle: "Live DNS, SSL cert age, RDAP/WHOIS, HTML form inspection & API reputation",
                        isOn: $vm.deepScan
                    )

                    if let err = vm.errorMessage {
                        GlassCard(tint: Glass.rose) {
                            HStack {
                                Text("Error: \(err)")
                                    .font(.system(.caption, design: .rounded).weight(.semibold))
                                    .foregroundColor(Color(hex: 0xFECDD3))
                                Spacer()
                                Button("Dismiss") { vm.errorMessage = nil }
                                    .buttonStyle(GlassButtonStyle())
                            }
                        }
                    }

                    slideNavBar
                    slideProgressStrip

                    // Horizontally Slidable Sections
                    slidableSections(width: max(geo.size.width - 32, 300))
                }
                .padding(16)
            }
        }
        .onChange(of: vm.selectedTab) { newTab in
            vm.albumIndex = newTab.rawValue
        }
        .task {
            while !Task.isCancelled {
                if vm.liveMode {
                    await vm.refreshTelemetryQuietly()
                }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    @ViewBuilder
    private func slidableSections(width: CGFloat) -> some View {
        #if os(iOS)
        TabView(selection: $vm.selectedTab) {
            ScrollView { LinksAndPDFView(vm: vm).padding(.bottom, 20) }.tag(PhishTab.links)
            ScrollView { MessageScanView(vm: vm).padding(.bottom, 20) }.tag(PhishTab.message)
            ScrollView { TransactionScanView(vm: vm).padding(.bottom, 20) }.tag(PhishTab.txn)
            ScrollView { DashboardView(vm: vm).padding(.bottom, 20) }.tag(PhishTab.dashboard)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        #else
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 0) {
                    ScrollView { LinksAndPDFView(vm: vm).padding(.bottom, 24) }
                        .frame(width: width)
                        .id(PhishTab.links)
                    ScrollView { MessageScanView(vm: vm).padding(.bottom, 24) }
                        .frame(width: width)
                        .id(PhishTab.message)
                    ScrollView { TransactionScanView(vm: vm).padding(.bottom, 24) }
                        .frame(width: width)
                        .id(PhishTab.txn)
                    ScrollView { DashboardView(vm: vm).padding(.bottom, 24) }
                        .frame(width: width)
                        .id(PhishTab.dashboard)
                }
            }
            .onChange(of: vm.selectedTab) { tab in
                withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) {
                    proxy.scrollTo(tab, anchor: .leading)
                }
            }
        }
        #endif
    }

    private func stepSlide(_ delta: Int) {
        let all = PhishTab.allCases
        let next = (vm.selectedTab.rawValue + delta + all.count) % all.count
        withAnimation(.easeInOut(duration: 0.22)) {
            vm.selectedTab = all[next]
        }
    }

    private var headerBar: some View {
        GlassCard {
            HStack(spacing: 12) {
                Text("PG")
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(LinearGradient(colors: [Glass.rose.opacity(0.92), Glass.roseSoft.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.3), lineWidth: 1))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text("PhishGuard")
                        .font(.system(.title3, design: .rounded).weight(.bold))
                        .foregroundColor(Glass.text)
                    Text("Dark Obsidian Phishing Intelligence · Slidable Glass Console")
                        .font(.system(size: 11))
                        .foregroundColor(Glass.textDim)
                }

                Spacer()

                if vm.isBusy {
                    Text("Scanning…")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Glass.roseLight)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(Glass.roseSoft.opacity(0.20))
                                .overlay(Capsule().stroke(Glass.roseSoft.opacity(0.42), lineWidth: 1))
                        )
                }

                Button {
                    vm.liveMode.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(vm.liveMode ? Glass.roseSoft : Glass.slate)
                            .frame(width: 7, height: 7)
                        Text(vm.liveMode ? "Live: ON" : "Live: OFF")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(vm.liveMode ? Glass.roseLight : Glass.textMuted)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(vm.liveMode ? Glass.roseSoft.opacity(0.18) : Color.white.opacity(0.08))
                            .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                    )
                }
                .buttonStyle(.plain)

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showServerConfig.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(vm.isConnected ? Glass.emerald : Glass.roseSoft)
                            .frame(width: 8, height: 8)
                            .shadow(color: (vm.isConnected ? Glass.emerald : Glass.rose).opacity(0.75), radius: 5)
                        Text(vm.isConnected ? "API: Online" : "API: Config")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Glass.text)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.08))
                            .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var liveTickerBar: some View {
        GlassCard(cornerRadius: 16) {
            HStack(spacing: 16) {
                tickerStat("Total Scans", "\(vm.totalScansCount)")
                tickerStat("Threat Rate", vm.threatRateText)
                tickerStat("Avg Risk", vm.avgRiskText)
                tickerStat("Last Sync", vm.lastSyncText)
                Spacer()
                Button {
                    vm.albumIndex = (vm.albumIndex + 1) % 4
                } label: {
                    Text(PhishTab(rawValue: vm.albumIndex)?.albumName ?? "Album 01/04")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Glass.roseLight)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(Glass.roseSoft.opacity(0.16))
                                .overlay(Capsule().stroke(Glass.roseSoft.opacity(0.32), lineWidth: 1))
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func tickerStat(_ label: String, _ value: String) -> some View {
        HStack(spacing: 5) {
            Text("\(label):")
                .font(.system(size: 11))
                .foregroundColor(Glass.textDim)
            Text(value)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundColor(Glass.text)
        }
    }

    private var slideNavBar: some View {
        GlassCard(cornerRadius: 18) {
            HStack(spacing: 8) {
                Button { stepSlide(-1) } label: {
                    Text("‹")
                        .font(.headline.bold())
                        .foregroundColor(Glass.text)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)

                HStack(spacing: 6) {
                    ForEach(PhishTab.allCases) { tab in
                        let active = vm.selectedTab == tab
                        let tabShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
                        Button {
                            withAnimation(.easeInOut(duration: 0.20)) {
                                vm.selectedTab = tab
                            }
                        } label: {
                            Text(tab.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(active ? .white : Glass.textDim)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(
                                    tabShape.fill(
                                        active
                                        ? LinearGradient(colors: [Glass.rose.opacity(0.90), Glass.roseSoft.opacity(0.78)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                        : LinearGradient(colors: [Color.clear, Color.clear], startPoint: .top, endPoint: .bottom)
                                    )
                                )
                                .overlay(
                                    tabShape.stroke(active ? Color.white.opacity(0.30) : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button { stepSlide(1) } label: {
                    Text("›")
                        .font(.headline.bold())
                        .foregroundColor(Glass.text)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var slideProgressStrip: some View {
        HStack {
            Text("Swipe or use ‹ / › controls to slide between sections")
                .font(.system(size: 11))
                .foregroundColor(Glass.textDim)
            Spacer()
            HStack(spacing: 6) {
                ForEach(PhishTab.allCases) { tab in
                    let active = vm.selectedTab == tab
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            vm.selectedTab = tab
                        }
                    } label: {
                        Capsule()
                            .fill(active ? Glass.roseSoft : Color.white.opacity(0.24))
                            .frame(width: active ? 24 : 8, height: 7)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 6)
    }
}

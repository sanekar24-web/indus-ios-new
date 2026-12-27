import SwiftUI
import LocalAuthentication
import CryptoKit
import Security

@main
struct INDUSApp: App {
    @StateObject private var store = INDUSStore()
    var body: some Scene { WindowGroup { RootView().environmentObject(store).preferredColorScheme(.light) } }
}

enum Brand {
    static let burgundy = Color(red: 0.43, green: 0.055, blue: 0.14)
    static let wine = Color(red: 0.57, green: 0.12, blue: 0.21)
    static let cream = Color(red: 0.975, green: 0.958, blue: 0.936)
    static let paper = Color.white
    static let ink = Color(red: 0.15, green: 0.13, blue: 0.13)
    static let muted = Color(red: 0.48, green: 0.45, blue: 0.44)
    static let line = Color(red: 0.91, green: 0.88, blue: 0.85)
    static let green = Color(red: 0.12, green: 0.45, blue: 0.29)
}

struct LedgerEntry: Identifiable, Codable {
    var id: String; var title: String; var subtitle: String; var amount: Double; var date: Date; var isCredit: Bool; var category: String
}

@MainActor final class INDUSStore: ObservableObject {
    @Published var entries: [LedgerEntry] { didSet { save() } }
    @Published var privacyMode = false
    @Published var unlocked = false
    private let key = "indus.ledger.v3"
    init() {
        if let data = UserDefaults.standard.data(forKey: key), let saved = try? JSONDecoder().decode([LedgerEntry].self, from: data) { entries = saved }
        else { entries = Self.sampleLedger() }
    }
    static func sampleLedger() -> [LedgerEntry] {
        let cal = Calendar(identifier: .gregorian)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_IN")
        func d(_ s: String) -> Date { f.date(from: s)! }
        var rows: [LedgerEntry] = []
        var date = d("2020-10-05")
        for i in 0..<61 {
            let amount = i < 18 ? 5000.0 : 32800.0
            let ref = String(format: "%011d", 12100000000 + i * 17391)
            rows.append(LedgerEntry(id: "INDUS-UPI-\(i+1)", title: "UPI transfer received", subtitle: "UPI/\(ref)/CR/SELF TRANSFER", amount: amount, date: date, isCredit: true, category: "UPI"))
            date = cal.date(byAdding: .month, value: 1, to: date)!
        }
        rows.append(LedgerEntry(id: "INDUS-FD-001", title: "Fixed deposit opened", subtitle: "Transfer to cumulative fixed deposit", amount: 1_500_000, date: d("2025-10-15"), isCredit: false, category: "Deposit"))
        rows.append(LedgerEntry(id: "INDUS-DEC-21", title: "UPI transfer received", subtitle: "UPI/12135390169/CR/SELF TRANSFER", amount: 6200, date: d("2026-12-21"), isCredit: true, category: "UPI"))
        rows.append(LedgerEntry(id: "INDUS-DEC-23", title: "UPI transfer to own account", subtitle: "UPI/12052893727/DR/OWN ACCOUNT TRANSFER", amount: 50000, date: d("2026-12-23"), isCredit: false, category: "UPI"))
        rows.append(LedgerEntry(id: "INDUS-DEC-26", title: "UPI transfer received", subtitle: "UPI/12141682931/CR/SELF TRANSFER", amount: 8500, date: d("2026-12-26"), isCredit: true, category: "UPI"))
        rows.append(LedgerEntry(id: "INDUS-DEC-28", title: "UPI transfer received", subtitle: "UPI/12152793042/CR/SELF TRANSFER", amount: 12500, date: d("2026-12-28"), isCredit: true, category: "UPI"))
        return rows.sorted { $0.date > $1.date }
    }
    func date(_ value: String) -> Date { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.date(from: value) ?? .now }
    var savingsBalance: Double {
        let opening = 1_000_000.0
        return opening + entries.filter { $0.date > date("2025-10-15") }.reduce(0) { $0 + ($1.isCredit ? $1.amount : -$1.amount) }
    }
    var totalTracked: Double { savingsBalance + 1_500_000 }
    func add(_ entry: LedgerEntry) { entries.insert(entry, at: 0) }
    private func save() { if let data = try? JSONEncoder().encode(entries) { UserDefaults.standard.set(data, forKey: key) } }
    func hasMPIN() -> Bool { KeychainMPIN.read() != nil }
    func saveMPIN(_ pin: String) -> Bool { KeychainMPIN.save(pin) }
    func verifyMPIN(_ pin: String) -> Bool {
        guard let saved = KeychainMPIN.read(), saved.count > 32 else { return false }
        let salt = Data(saved.prefix(16))
        let expected = Data(saved.suffix(32))
        let actual = Data(SHA256.hash(data: salt + Data(pin.utf8)))
        return expected == actual
    }
    func authenticateWithFaceID(onFailure: @escaping (String) -> Void) {
        let context = LAContext()
        context.localizedCancelTitle = "Use MPIN"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            onFailure("Face ID isn't available. Use your MPIN instead.")
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "Unlock INDUS with Face ID") { success, authError in
            DispatchQueue.main.async {
                if success { self.unlocked = true }
                else { onFailure(authError?.localizedDescription ?? "Face ID could not verify you. Please use your MPIN.") }
            }
        }
    }
}


private enum KeychainMPIN {
    private static let service = "com.personal.indus.mpin"
    private static let account = "primary"
    static func read() -> Data? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }
    static func save(_ pin: String) -> Bool {
        guard pin.count == 4, pin.allSatisfy({ $0.isNumber }) else { return false }
        var salt = Data(count: 16)
        let status = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        guard status == errSecSuccess else { return false }
        let digest = Data(SHA256.hash(data: salt + Data(pin.utf8)))
        let payload = salt + digest
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
        var insert = query
        insert[kSecValueData as String] = payload
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(insert as CFDictionary, nil) == errSecSuccess
    }
}

struct RootView: View {
    @EnvironmentObject var store: INDUSStore
    @State private var tab = 0
    var body: some View {
        Group {
            if store.unlocked {
                TabView(selection: $tab) {
                    DashboardView().tabItem { Label("Home", systemImage: "house.fill") }.tag(0)
                    DebitCardView().tabItem { Label("Card", systemImage: "creditcard.fill") }.tag(1)
                    RewardsView().tabItem { Label("Rewards", systemImage: "gift.fill") }.tag(2)
                    ProductsView().tabItem { Label("Services", systemImage: "square.grid.2x2.fill") }.tag(3)
                    ProfileView().tabItem { Label("More", systemImage: "ellipsis.circle.fill") }.tag(4)
                }.tint(Brand.burgundy)
            } else { LockView() }
        }
    }
}

struct UPIWordmark: View {
    var compact = false
    var body: some View {
        HStack(spacing: 2) {
            Text("UPI").font(.system(size: compact ? 11 : 14, weight: .black, design: .rounded)).italic()
            Image(systemName: "arrow.left.arrow.right").font(.system(size: compact ? 8 : 10, weight: .black))
        }.foregroundStyle(Brand.burgundy).padding(.horizontal, compact ? 5 : 7).padding(.vertical, compact ? 3 : 5).background(.white, in: RoundedRectangle(cornerRadius: 5))
    }
}

struct LockView: View {
    @EnvironmentObject var store: INDUSStore
    @State private var pin = ""
    @State private var confirmPin = ""
    @State private var isSettingUp = false
    @State private var isConfirming = false
    @State private var showPINEntry = false
    @State private var message = ""
    @FocusState private var pinFocused: Bool

    var body: some View {
        ZStack {
            Brand.cream.ignoresSafeArea()
            VStack(spacing: 18) {
                Image("IndieLogo").resizable().scaledToFit().frame(width: 188, height: 188).padding(.bottom, 2)
                Text(isSettingUp ? (isConfirming ? "Confirm your MPIN" : "Create your MPIN") : "Welcome back")
                    .font(.title3.weight(.semibold)).foregroundStyle(Brand.ink)
                Text(isSettingUp ? "Set a 4-digit MPIN for secure access." : "Unlock your account securely")
                    .font(.subheadline).foregroundStyle(Brand.muted)

                if isSettingUp || showPINEntry {
                    SecureField("4-digit MPIN", text: isConfirming ? $confirmPin : $pin)
                        .keyboardType(.numberPad).textContentType(.oneTimeCode).multilineTextAlignment(.center)
                        .font(.system(size: 24, weight: .semibold, design: .rounded)).tracking(8)
                        .padding(15).background(.white, in: RoundedRectangle(cornerRadius: 13))
                        .focused($pinFocused).frame(maxWidth: 230)
                        .onChange(of: isConfirming) { _, _ in pinFocused = true }
                    Button(isSettingUp ? (isConfirming ? "Save MPIN" : "Continue") : "Unlock with MPIN") { submitPIN() }
                        .font(.headline).foregroundStyle(.white).frame(maxWidth: 230).padding(.vertical, 14)
                        .background(Brand.burgundy, in: Capsule())
                    if !isSettingUp {
                        Button("Back to Face ID") { showPINEntry = false; pin = ""; message = "" }
                            .font(.subheadline.weight(.medium)).foregroundStyle(Brand.burgundy)
                    }
                } else {
                    Button { store.authenticateWithFaceID { message = $0; showPINEntry = true } } label: {
                        Label("Continue with Face ID", systemImage: "faceid").font(.headline)
                            .foregroundStyle(.white).frame(maxWidth: 260).padding(.vertical, 15)
                            .background(Brand.burgundy, in: Capsule())
                    }
                    if store.hasMPIN() {
                        Button("Use MPIN instead") { showPINEntry = true; message = "" }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Brand.burgundy)
                    } else {
                        Button("Set up MPIN") { isSettingUp = true; showPINEntry = true }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Brand.burgundy)
                    }
                }
                if !message.isEmpty {
                    Text(message).font(.caption).foregroundStyle(Brand.wine).multilineTextAlignment(.center).frame(maxWidth: 280)
                }
                Text("Your MPIN is stored securely on this device.").font(.caption2).foregroundStyle(Brand.muted).padding(.top, 8)
            }.padding(24).frame(maxWidth: .infinity)
        }
        .onAppear {
            if !store.hasMPIN() { isSettingUp = true; showPINEntry = true }
        }
    }

    private func submitPIN() {
        guard pin.count == 4, pin.allSatisfy({ $0.isNumber }) else { message = "Enter all 4 digits."; return }
        if isSettingUp {
            if !isConfirming { isConfirming = true; message = "Enter the same MPIN again."; return }
            guard pin == confirmPin else { confirmPin = ""; message = "The MPINs don't match. Please try again."; return }
            guard store.saveMPIN(pin) else { message = "Couldn't save your MPIN. Please try again."; return }
            isSettingUp = false; isConfirming = false; showPINEntry = false; pin = ""; confirmPin = ""; message = "MPIN set. You can now use Face ID or MPIN."
        } else {
            if store.verifyMPIN(pin) { store.unlocked = true }
            else { pin = ""; message = "Incorrect MPIN. Try again." }
        }
        pinFocused = false
    }
}

struct DashboardView: View {
    @EnvironmentObject var store: INDUSStore
    @State private var showBalance = true
    @State private var showTransfer = false
    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 10) {
                        Image("IndieLogo").resizable().scaledToFit().frame(width: 86, height: 42)
                        Spacer()
                        Image(systemName: "magnifyingglass"); Image(systemName: "qrcode.viewfinder"); Image(systemName: "bell"); Image(systemName: "power")
                    }.font(.system(size: 18, weight: .medium)).foregroundStyle(Brand.ink).padding(.horizontal, 2)
                    HStack { Circle().fill(Brand.cream).frame(width: 30, height: 30).overlay(Text("S").font(.headline).foregroundStyle(Brand.burgundy)); Text("Welcome Sarang").font(.subheadline.weight(.semibold)); Spacer() }
                    VStack(alignment: .leading, spacing: 11) {
                        HStack { Text("SAVINGS ACCOUNT  •••• 2297").font(.caption2.weight(.bold)).foregroundStyle(Brand.muted); Spacer(); Text("＋ Add Money").font(.caption.weight(.semibold)).foregroundStyle(Brand.burgundy) }
                        HStack(alignment: .firstTextBaseline, spacing: 10) { Text(showBalance ? money(store.savingsBalance) : "₹ ••••••••").font(.system(size: 29, weight: .bold, design: .rounded)).foregroundStyle(Brand.ink); Button { showBalance.toggle() } label: { Image(systemName: showBalance ? "eye" : "eye.slash").foregroundStyle(Brand.muted) } }
                        HStack { Label("View Debit Card", systemImage: "creditcard"); Spacer(); Label("Create UPI", systemImage: "plus.circle") }.font(.caption.weight(.medium)).foregroundStyle(Brand.burgundy)
                        HStack { Spacer(); Text("View all Accounts  ⌄").font(.caption2).foregroundStyle(Brand.muted); Spacer() }
                    }.padding(15).background(.white, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(Brand.line, lineWidth: 0.6))
                    HStack(spacing: 5) { ForEach(0..<4) { i in Capsule().fill(i == 0 ? Brand.burgundy : Brand.line).frame(width: i == 0 ? 18 : 5, height: 5) }; Spacer() }
                    HStack(spacing: 0) {
                        quickAction("arrow.left.arrow.right", "Bank Transfer") { showTransfer = true }
                        quickAction("arrow.up.right", "Send Money\nvia UPI") { showTransfer = true }
                        quickAction("indianrupeesign", "Bill Pay /\nRecharge") { showTransfer = true }
                        quickAction("iphone.gen3", "Cash on\nMobile") { showTransfer = true }
                    }.padding(.vertical, 4)
                    DepositBanner()
                    HStack { Text("Tune in with INDIE products").font(.headline); Spacer() }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 4), spacing: 17) {
                        productIcon("qrcode", "Manage UPI"); productIcon("building.columns", "Deposits"); productIcon("indianrupeesign.circle", "Loans"); productIcon("creditcard", "Credit Line")
                        productIcon("chart.line.uptrend.xyaxis", "Mutual Funds"); productIcon("creditcard.fill", "Credit Card"); productIcon("creditcard.and.123", "Debit Card"); productIcon("arrow.clockwise", "Recurring\nPayments")
                    }
                    HStack { Spacer(); Label("Scan any QR", systemImage: "qrcode.viewfinder").font(.caption.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 17).padding(.vertical, 11).background(Brand.wine, in: Capsule()) }
                    HStack { Text("Recent Transactions").font(.headline); Spacer(); NavigationLink("View All") { ActivityView() }.font(.caption).foregroundStyle(Brand.burgundy) }
                    Text("Showing recent transactions for the selected account").font(.caption2).foregroundStyle(Brand.muted)
                    ForEach(store.entries.prefix(4)) { TransactionRow(entry: $0) }
                    HStack { Text("Download Statement"); Spacer(); Text("View More  ›") }.font(.caption.weight(.semibold)).foregroundStyle(Brand.burgundy).padding(.vertical, 8)
                }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 20)
            }.background(Brand.cream).toolbar(.hidden, for: .navigationBar)
        }.sheet(isPresented: $showTransfer) { TransferSheet() }
    }
    func quickAction(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { VStack(spacing: 7) { Image(systemName: symbol).font(.system(size: 19, weight: .semibold)).foregroundStyle(.white).frame(width: 48, height: 48).background(Color(red: 0.12, green: 0.12, blue: 0.13), in: RoundedRectangle(cornerRadius: 10)); Text(title).font(.system(size: 9, weight: .medium)).multilineTextAlignment(.center).foregroundStyle(Brand.ink).frame(maxWidth: .infinity, minHeight: 25) } }.buttonStyle(.plain)
    }
    func productIcon(_ symbol: String, _ title: String) -> some View { VStack(spacing: 6) { Image(systemName: symbol).font(.system(size: 22, weight: .regular)).foregroundStyle(Brand.muted).frame(height: 29); Text(title).font(.system(size: 10, weight: .medium)).multilineTextAlignment(.center).foregroundStyle(Brand.ink).frame(height: 25) }.frame(maxWidth: .infinity) }
}

struct DepositBanner: View {
    var body: some View {
        ZStack(alignment: .leading) {
            LinearGradient(colors: [Brand.burgundy, Brand.wine, Color(red: 0.68, green: 0.25, blue: 0.28)], startPoint: .leading, endPoint: .trailing)
            HStack {
                VStack(alignment: .leading, spacing: 5) { Text("GROW YOUR SAVINGS").font(.system(size: 9, weight: .bold)).tracking(1.2).foregroundStyle(.white.opacity(0.8)); Text("Fixed Deposit").font(.system(size: 17, weight: .bold, design: .serif)).foregroundStyle(.white); Text("Interest rates up to").font(.system(size: 10)).foregroundStyle(.white.opacity(0.9)); Text("6.5% p.a.").font(.system(size: 23, weight: .black, design: .rounded)).foregroundStyle(Color(red: 1, green: 0.84, blue: 0.57)) }
                Spacer()
                ZStack { Circle().fill(.white.opacity(0.1)).frame(width: 92, height: 92); Image(systemName: "banknote.fill").font(.system(size: 38)).foregroundStyle(Color(red: 1, green: 0.84, blue: 0.57)); Image(systemName: "sparkle").font(.system(size: 18)).foregroundStyle(.white).offset(x: 31, y: -28) }
            }.padding(15)
        }.frame(height: 116).clipShape(RoundedRectangle(cornerRadius: 13))
    }
}

struct DebitCardView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 17) {
                    HStack { Text("Debit Card").font(.title2.bold()); Spacer(); Text("● ACTIVE").font(.caption2.bold()).foregroundStyle(Brand.green).padding(.horizontal, 10).padding(.vertical, 6).background(Brand.green.opacity(0.1), in: Capsule()) }
                    VStack(alignment: .leading, spacing: 17) {
                        HStack { Text("INDUS").font(.system(size: 18, weight: .black, design: .serif)).tracking(2); Spacer(); Image(systemName: "wave.3.right").font(.title2) }
                        Spacer(minLength: 5)
                        Text("••••  ••••  ••••  0784").font(.system(size: 21, weight: .semibold, design: .rounded)).tracking(1)
                        HStack { VStack(alignment: .leading, spacing: 3) { Text("CARDHOLDER").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.65)); Text("SARANG S ANEKAR").font(.system(size: 11, weight: .semibold)) }; Spacer(); VStack(alignment: .trailing, spacing: 3) { Text("VALID THRU").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.65)); Text("••/••").font(.system(size: 11, weight: .semibold)) }; Text("VISA").font(.system(size: 21, weight: .black, design: .rounded)).italic() }
                    }.foregroundStyle(.white).padding(19).frame(height: 190).background(LinearGradient(colors: [Color(white: 0.12), Color(white: 0.22)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 17))
                    HStack(spacing: 0) { cardAction("key.fill", "Set / Reset\nPIN"); cardAction("lock.fill", "Card\nControls"); cardAction("globe", "International\nUsage"); cardAction("slider.horizontal.3", "Manage\nCard") }.padding(.vertical, 7)
                    HStack { VStack(alignment: .leading, spacing: 6) { Text("CASH ON MOBILE").font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(.white.opacity(0.75)); Text("Cardless cash, made easy").font(.headline).foregroundStyle(.white); Text("Access cash using your mobile.").font(.caption).foregroundStyle(.white.opacity(0.85)); Text("Explore  →").font(.caption.bold()).foregroundStyle(Color(red: 1, green: 0.84, blue: 0.57)) }; Spacer(); Image(systemName: "iphone.gen3.radiowaves.left.and.right").font(.system(size: 42)).foregroundStyle(.white.opacity(0.9)) }.padding(16).background(Brand.burgundy, in: RoundedRectangle(cornerRadius: 14))
                    HStack { VStack(alignment: .leading, spacing: 6) { Text("REWARDS POINTS").font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(Brand.muted); Text("A little reward goes a long way").font(.headline); Text("Explore and redeem your points.").font(.caption).foregroundStyle(Brand.muted); Text("Redeem Now  →").font(.caption.bold()).foregroundStyle(Brand.burgundy) }; Spacer(); Image(systemName: "gift.fill").font(.system(size: 39)).foregroundStyle(Brand.burgundy) }.padding(16).background(Color(red: 0.91, green: 0.94, blue: 0.96), in: RoundedRectangle(cornerRadius: 14))
                }.padding(16)
            }.background(Brand.cream).toolbar(.hidden, for: .navigationBar)
        }
    }
    func cardAction(_ symbol: String, _ title: String) -> some View { VStack(spacing: 7) { Image(systemName: symbol).font(.system(size: 19)).foregroundStyle(Brand.burgundy); Text(title).font(.system(size: 9, weight: .medium)).multilineTextAlignment(.center).foregroundStyle(Brand.ink) }.frame(maxWidth: .infinity) }
}

struct ActivityView: View {
    @EnvironmentObject var store: INDUSStore
    @State private var search = ""
    @State private var filter = "All"
    var filtered: [LedgerEntry] { store.entries.filter { (filter == "All" || (filter == "Credits" ? $0.isCredit : !$0.isCredit)) && (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.subtitle.localizedCaseInsensitiveContains(search)) } }
    var body: some View {
        NavigationStack { List {
            Section { Picker("Type", selection: $filter) { Text("All").tag("All"); Text("Credits").tag("Credits"); Text("Debits").tag("Debits") }.pickerStyle(.segmented) }
            Section("Transaction history · From 5 October 2020") { ForEach(filtered) { TransactionRow(entry: $0) } }
        }.listStyle(.plain).scrollContentBackground(.hidden).background(Brand.cream).searchable(text: $search, prompt: "Search UPI reference or transfer").navigationTitle("Transactions") }
    }
}

struct TransactionRow: View {
    let entry: LedgerEntry
    var body: some View {
        HStack(spacing: 11) {
            ZStack { Circle().fill((entry.isCredit ? Brand.green : Brand.burgundy).opacity(0.09)); if entry.category == "UPI" { UPIWordmark(compact: true) } else { Image(systemName: entry.isCredit ? "arrow.down.left" : "arrow.up.right").font(.system(size: 14, weight: .bold)).foregroundStyle(entry.isCredit ? Brand.green : Brand.burgundy) } }.frame(width: 39, height: 39)
            VStack(alignment: .leading, spacing: 4) { Text(entry.title).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.ink); Text(entry.subtitle).font(.system(size: 10)).foregroundStyle(Brand.muted).lineLimit(2); Text(entry.date.formatted(date: .abbreviated, time: .omitted)).font(.caption2).foregroundStyle(Brand.muted) }
            Spacer(minLength: 5)
            Text("\(entry.isCredit ? "+" : "−")\(entry.amount.formatted(.currency(code: "INR").precision(.fractionLength(0))))").font(.system(size: 12, weight: .semibold)).foregroundStyle(entry.isCredit ? Brand.green : Brand.ink)
        }.padding(.vertical, 5)
    }
}

struct AccountDetailView: View {
    @EnvironmentObject var store: INDUSStore
    var body: some View { List { Section("Account") { row("Account number", "••••••2297"); row("Account type", "Savings"); row("Status", "Active") }; Section("Latest transfers") { ForEach(store.entries.prefix(12)) { TransactionRow(entry: $0) } } }.scrollContentBackground(.hidden).background(Brand.cream).navigationTitle("My Account") }
    func row(_ a: String, _ b: String) -> some View { HStack { Text(a).foregroundStyle(Brand.muted); Spacer(); Text(b).foregroundStyle(Brand.ink) } }
}

struct FDDetailView: View {
    private let principal = 1_500_000.0
    private var maturity: Double { principal * pow(1 + 0.0625 / 4, 8) }
    var body: some View { ScrollView { VStack(alignment: .leading, spacing: 16) {
        VStack(alignment: .leading, spacing: 10) { Text("CUMULATIVE FIXED DEPOSIT").font(.caption.bold()).tracking(1).foregroundStyle(.white.opacity(0.8)); Text("₹15,00,000").font(.system(size: 32, weight: .bold, design: .rounded)).foregroundStyle(.white); Divider().overlay(.white.opacity(0.3)); HStack { VStack(alignment: .leading) { Text("Interest rate").font(.caption).foregroundStyle(.white.opacity(0.7)); Text("6.25% p.a.").font(.headline).foregroundStyle(.white) }; Spacer(); VStack(alignment: .trailing) { Text("Tenure").font(.caption).foregroundStyle(.white.opacity(0.7)); Text("2 years").font(.headline).foregroundStyle(.white) } } }.padding(20).background(Brand.burgundy, in: RoundedRectangle(cornerRadius: 20))
        VStack(alignment: .leading, spacing: 13) { Text("Maturity overview").font(.headline); fdRow("Opening date", "15 October 2025"); fdRow("Maturity date", "15 October 2027"); fdRow("Compounding", "Quarterly"); fdRow("Payout type", "Cumulative · reinvested"); fdRow("Estimated interest", "₹1,98,081"); fdRow("Estimated maturity value", maturity.formatted(.currency(code: "INR").precision(.fractionLength(0)))) }.padding(17).background(.white, in: RoundedRectangle(cornerRadius: 16))
        Text("Interest remains invested in the cumulative deposit and compounds quarterly. No quarterly interest payout is added to savings. Estimate is before applicable tax.").font(.caption).foregroundStyle(Brand.muted).padding(15).background(.white, in: RoundedRectangle(cornerRadius: 14))
    }.padding(16) }.background(Brand.cream).navigationTitle("Fixed Deposit").navigationBarTitleDisplayMode(.inline) }
    func fdRow(_ a: String, _ b: String) -> some View { HStack { Text(a).font(.subheadline).foregroundStyle(Brand.muted); Spacer(); Text(b).font(.subheadline.weight(.semibold)).multilineTextAlignment(.trailing) } }
}

struct ProductsView: View {
    let items: [(String,String)] = [("Manage UPI","qrcode"),("Deposits","building.columns.fill"),("Loans","indianrupeesign.circle.fill"),("Credit Line","creditcard"),("Mutual Funds","chart.line.uptrend.xyaxis"),("Credit Card","creditcard.fill"),("Debit Card","creditcard.and.123"),("Recurring Payments","arrow.clockwise")]
    var body: some View { NavigationStack { List { ForEach(items, id: \.0) { item in NavigationLink { ProductInfoView(title: item.0, icon: item.1) } label: { Label(item.0, systemImage: item.1).foregroundStyle(Brand.ink) } } }.scrollContentBackground(.hidden).background(Brand.cream).navigationTitle("Services") } }
}
struct ProductInfoView: View {
    let title: String; let icon: String
    var body: some View { VStack(spacing: 15) { Image(systemName: icon).font(.system(size: 42)).foregroundStyle(Brand.burgundy).frame(width: 90, height: 90).background(.white, in: RoundedRectangle(cornerRadius: 22)); Text(title).font(.title2.bold()); Text("Explore your INDUS \(title.lowercased()) section.").font(.subheadline).foregroundStyle(Brand.muted); Spacer() }.padding(.top, 45).frame(maxWidth: .infinity).background(Brand.cream).navigationTitle(title).navigationBarTitleDisplayMode(.inline) }
}
struct RewardsView: View {
    var body: some View { NavigationStack { VStack(spacing: 18) { Image(systemName: "gift.fill").font(.system(size: 50)).foregroundStyle(Brand.burgundy); Text("Rewards").font(.title.bold()); Text("Your rewards and offers").foregroundStyle(Brand.muted); Spacer() }.padding(.top, 60).frame(maxWidth: .infinity).background(Brand.cream).navigationTitle("Rewards") } }
}
struct ProfileView: View {
    @EnvironmentObject var store: INDUSStore
    var body: some View { NavigationStack { List {
        Section { HStack { Image(systemName: "person.crop.circle.fill").font(.largeTitle).foregroundStyle(Brand.burgundy); VStack(alignment: .leading) { Text("Welcome Sarang").font(.headline); Text("INDUS account").font(.caption).foregroundStyle(Brand.muted) } } }
        Section("Security & privacy") { Toggle("Hide balances", isOn: $store.privacyMode); Button { store.unlocked = false } label: { Label("Lock INDUS", systemImage: "lock.fill").foregroundStyle(Brand.burgundy) } }
        Section("About") { Text("INDUS Finance App"); Text("Independent app prototype. Balances and transaction entries are locally stored sample data and are not connected to a bank. No real payments are initiated.").font(.caption).foregroundStyle(Brand.muted) }
    }.scrollContentBackground(.hidden).background(Brand.cream).navigationTitle("More") } }
}

struct TransferSheet: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var store: INDUSStore
    @State private var recipient = "Own account"; @State private var amount = ""; @State private var note = "Own account transfer"
    var body: some View { NavigationStack { Form { Section("Transfer details") { TextField("Recipient / UPI ID", text: $recipient); TextField("Amount (₹)", text: $amount).keyboardType(.decimalPad); TextField("Note", text: $note) }; Section { Text("This saves a local sample ledger entry only. It does not initiate a bank payment.").font(.caption).foregroundStyle(Brand.muted) }; Button("Save transfer entry") { guard let value = Double(amount), value > 0 else { return }; let ref = String(Int.random(in: 10000000000...99999999999)); store.add(LedgerEntry(id: UUID().uuidString, title: "UPI transfer to \(recipient)", subtitle: "UPI/\(ref)/DR/\(note.uppercased())", amount: value, date: .now, isCredit: false, category: "UPI")); dismiss() }.disabled(Double(amount) == nil || (Double(amount) ?? 0) <= 0) }.navigationTitle("New transfer").toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Close") { dismiss() } } } } }
}

func money(_ value: Double) -> String { value.formatted(.currency(code: "INR").precision(.fractionLength(0))) }

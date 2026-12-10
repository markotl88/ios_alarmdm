//
//  SettingsView.swift
//  AlarmDM
//
//  The Ostalo tab: what is on disk, where to find the show elsewhere, and how
//  to reach the person who made the app.
//

import SwiftUI
import UIKit
import WebKit

// MARK: - View model

final class SettingsViewModel: ObservableObject {

    @Published private(set) var bookmarkCount = 0
    @Published private(set) var downloadedCount = 0
    @Published private(set) var downloadedBytes: Int64 = 0
    @Published var deleteFailureMessage: String?

    private let fileService: FileServiceProtocol
    private let repository = PodcastRepository.shared

    init(fileService: FileServiceProtocol = FileService()) {
        self.fileService = fileService
        refresh()
    }

    var hasDownloads: Bool { downloadedCount > 0 }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: downloadedBytes, countStyle: .file)
    }

    var downloadsSummary: String {
        guard hasDownloads else { return String(localized: "Nema preuzetih epizoda") }
        // The plural rules live in the string catalog - Serbian has three
        // forms, English two, and neither belongs in a switch here.
        let episodes = String(localized: "\(downloadedCount) epizoda")
        return "\(episodes) · \(formattedSize)"
    }

    var hasBookmarks: Bool { bookmarkCount > 0 }

    var bookmarksSummary: String {
        guard hasBookmarks else { return String(localized: "Nema zabeleški") }
        return String(localized: "\(bookmarkCount) zabeleška")
    }

    func deleteAllBookmarks() {
        BookmarkLibrary.shared.deleteAll()
        refresh()
    }

    func refresh() {
        downloadedCount = fileService.downloadedFiles().count
        downloadedBytes = fileService.downloadedBytes()
        bookmarkCount = BookmarkLibrary.shared.all().count
    }

    #if DEBUG
    /// A first install, without the install: files, both stores, the iCloud
    /// zone and the defaults. What is left is what a phone that has never seen
    /// this app has.
    @MainActor
    func eraseEverything() async -> String {
        var report: [String] = []

        switch fileService.deleteAllDownloads() {
        case .success: report.append("fajlovi: preuzeto obrisano")
        case .failure(let error): report.append("fajlovi: \(error.localizedDescription)")
        }

        report.append(contentsOf: await AppDatabase.shared.eraseEverything())

        if let bundleId = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleId)
            report.append("podešavanja: vraćena")
        }

        refresh()
        return report.joined(separator: "\n")
    }
    #endif

    func deleteAllDownloads() {
        // Through the library rather than past it. This screen used to call
        // the file service and the repository itself, so nothing was told the
        // files had gone - and an episode playing from one of them kept
        // playing until AVPlayer tried to read past its buffer.
        switch EpisodeLibrary.shared.deleteAllDownloads() {
        case .success:
            deleteFailureMessage = nil
        case .failure(let error):
            deleteFailureMessage = String(localized: "Brisanje nije uspelo: \(error.localizedDescription)")
        }
        refresh()
    }
}

// MARK: - View

struct SettingsView: View {
    @Environment(\.isWideLayout) private var isWide


    @StateObject private var viewModel = SettingsViewModel()
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var flags = FeatureFlags.shared
    @State private var showDeleteConfirmation = false
    @State private var showBookmarkDeleteConfirmation = false
    // Not under DEBUG: the radio section is drawn in a Release build too, for
    // the one install the flag names, and a flag is read while the app runs -
    // it cannot take a reference out of a build that has already happened.
    @State private var isCheckingRadio = false
    @State private var radioCheck: String?
    #if DEBUG
    @State private var showEraseConfirmation = false
    @State private var eraseReport: String?
    #endif
    #if DEBUG && !targetEnvironment(macCatalyst)
    @State private var isComposingLogMail = false
    #endif
    @Environment(\.openURL) private var openURL

    private enum Links {
        static let about = URL(string: "https://www.daskoimladja.com/o-nama.php")!
        /// Hosted with the backend (Firebase Hosting, project dasko-i-mladja);
        /// the English page is the same policy in English.
        static var privacy: URL {
            URL(string: AppLanguage.isEnglish
                ? "https://dasko-i-mladja.web.app/privacy/en/"
                : "https://dasko-i-mladja.web.app/privacy/")!
        }
        static let shop = URL(string: "https://daskoimladja.bigcartel.com/")!
        static let instagram = URL(string: "https://www.instagram.com/daskoimladja")!
        /// The studio number, as it already lives in AppConstants.
        static let sms = URL(string: "sms:\(AppConstants.phoneNumber)")!
        static let authorEmail = "marko.stajic@gmail.com"
    }

    var body: some View {
        List {
            if isWide {
                Section {
                    Text("Ostalo")
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                .listSectionSpacing(12)
            }

            bookmarksSection
            // Both of these ship dark and are turned on per device by the
            // backend - see FeatureFlags. Notifications can later be handed
            // to everybody without another release; the radio is one person's
            // own hardware and stays where it is.
            if flags.push {
                PushNotificationSettings()
            }
            networkSection
            // The flag and nothing else. There is one of these radios and it
            // belongs to one person: a gesture anybody can perform, or an
            // address left behind in the defaults, would both hand the section
            // to someone it means nothing to.
            if flags.radio {
                radioSection
            }
            statisticsSection
            downloadsSection
            showSection
            appSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle(isWide ? Text(verbatim: "") : Text("Ostalo"))
        .navigationBarTitleDisplayMode(isWide ? .inline : .automatic)
        .onAppear { viewModel.refresh() }
        .confirmationDialog(
            "Obrisati sve preuzete epizode?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Obriši", role: .destructive) { viewModel.deleteAllDownloads() }
            Button("Odustani", role: .cancel) {}
        } message: {
            Text("Epizode ostaju dostupne za slušanje preko interneta i možeš ih ponovo preuzeti.")
        }
        .confirmationDialog(
            "Obrisati sve zabeleške?",
            isPresented: $showBookmarkDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Obriši sve", role: .destructive) { viewModel.deleteAllBookmarks() }
            Button("Odustani", role: .cancel) {}
        } message: {
            Text("Zabeleške se sinhronizuju, pa će nestati i sa ostalih tvojih uređaja. Kategorije ostaju.")
        }
        #if DEBUG
        .confirmationDialog(
            "Obrisati baš sve?",
            isPresented: $showEraseConfirmation,
            titleVisibility: .visible
        ) {
            Button("Obriši sve", role: .destructive) {
                Task { eraseReport = await viewModel.eraseEverything() }
            }
            Button("Odustani", role: .cancel) {}
        } message: {
            Text("Biće obrisane zabeleške, omiljene epizode, napredak slušanja, preuzete epizode i podešavanja, uključujući podatke u iCloudu koji se sinhronizuju sa ostalim uređajima. Obriši podatke na svim uređajima pre nego što ponovo pokreneš aplikaciju na bilo kom od njih. U suprotnom, uređaj na kom su podaci ostali može ih ponovo poslati u iCloud.")
        }
        .alert("Obrisano", isPresented: Binding(get: { eraseReport != nil },
                                               set: { if !$0 { eraseReport = nil } })) {
            // The container in memory still points at stores that were just
            // emptied under it. A restart is the honest way to see the state
            // that the next launch will actually find.
            Button("Zatvori aplikaciju") { exit(0) }
            Button("Kasnije", role: .cancel) { eraseReport = nil }
        } message: {
            Text(eraseReport ?? "")
        }
        #endif
        #if DEBUG && !targetEnvironment(macCatalyst)
        .sheet(isPresented: $isComposingLogMail) {
            MailComposeView(recipient: Links.authorEmail,
                            subject: "AlarmDM log \(Self.appVersion)",
                            body: Self.diagnosticsBody,
                            attachments: AppLog.exportURLs)
                .ignoresSafeArea()
        }
        #endif
    }

    // MARK: Sections

    private var bookmarksSection: some View {
        Section {
            NavigationLink {
                BookmarksView()
            } label: {
                HStack {
                    Label("Zabeleženo", systemImage: "bookmark")
                    Spacer()
                    Text(viewModel.bookmarksSummary)
                        .foregroundColor(.secondary)
                }
            }

            NavigationLink {
                CategorySettingsView()
            } label: {
                Label("Kategorije", systemImage: "tag")
            }

            Button(role: .destructive) {
                showBookmarkDeleteConfirmation = true
            } label: {
                Label("Obriši sve zabeleške", systemImage: "trash")
            }
            .disabled(!viewModel.hasBookmarks)
        }
    }

    private var networkSection: some View {
        Section {
            Toggle(isOn: settings.downloadsOverWiFiOnlyBinding) {
                Label("Preuzimanje samo preko Wi-Fi mreže", systemImage: "wifi")
            }
        } footer: {
            Text("Ovo podešavanje važi samo za preuzimanje epizoda. Radio uživo i epizode možeš slušati i preko mobilne mreže. Ako želiš da preuzmeš epizodu preko mobilne mreže, aplikacija će tražiti potvrdu.")
        }
    }

    /// The radio is somebody's own hardware on their own network, so this is
    /// the only place the app can learn it exists. An empty field means no
    /// radio, and then nothing about one is drawn anywhere else.
    ///
    /// Not shown until it is found - see the version row below. Once an
    /// address has been entered it stays, so nobody who uses this has to
    /// remember how they got here.
    private var radioSection: some View {
        Section {
            HStack {
                Label("Adresa", systemImage: "hifispeaker")
                Spacer(minLength: 12)
                TextField(RadioClient.defaultAddress, text: settings.radioAddressBinding)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
            }

            if RadioCaster.shared.isConfigured {
                Button {
                    checkRadio()
                } label: {
                    HStack {
                        Label("Proveri vezu", systemImage: "antenna.radiowaves.left.and.right")
                        if isCheckingRadio {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(isCheckingRadio)

                if let radioCheck {
                    Text(radioCheck)
                        .font(.footnote)
                        .foregroundColor(Color("secondaryText"))
                }
            }
        } header: {
            Text("Radio na mreži")
        } footer: {
            Text("Ako imaš FM Online Radio na istoj mreži, upiši njegovu adresu i u plejeru će se pojaviti dugme kojim mu šalješ ono što slušaš. Radio sam preuzima zvuk, pa telefon posle može da se zaključa, a istim dugmetom slušanje vraćaš na telefon. Epizoda se nastavlja odakle si stao, i dokle radio stigne upisuje se nazad. Ime fmradio.local radi na kućnoj mreži; ako ne prolazi, upiši IP adresu.")
        }
    }

    private func checkRadio() {
        isCheckingRadio = true
        radioCheck = nil
        Task { @MainActor in
            switch await RadioCaster.shared.check() {
            case .success(let status):
                let playing = status.name.isEmpty
                    ? String(localized: "ništa ne svira")
                    : status.name
                radioCheck = String(localized: "Radio se javlja. Trenutno: \(playing).")
            case .failure(let error):
                radioCheck = error.localizedDescription
            }
            isCheckingRadio = false
        }
    }

    private var statisticsSection: some View {
        Section {
            Toggle(isOn: settings.suppressesUsageStatisticsBinding) {
                Label("Ne šalji anonimnu statistiku", systemImage: "chart.bar.xaxis")
            }
        } footer: {
            Text("Aplikacija beleži koliko često koristiš pojedine funkcije - na primer, koliko puta napraviš zabelešku. Ne šalje podatke o tvom identitetu, sadržaju zabeleški ni onome što slušaš. Statistika se ne povezuje sa tobom.")
        }
    }

    private var downloadsSection: some View {
        Section("Preuzeto") {
            HStack {
                Label("Na ovom uređaju", systemImage: "arrow.down.circle")
                Spacer()
                Text(viewModel.downloadsSummary)
                    .foregroundColor(.secondary)
            }

            Button(role: .destructive) {
                showDeleteConfirmation = true
            } label: {
                Label("Obriši sve preuzete epizode", systemImage: "trash")
            }
            .disabled(!viewModel.hasDownloads)

            if let message = viewModel.deleteFailureMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundColor(.red)
            }
        }
    }

    private var showSection: some View {
        Section("Daško i Mlađa") {
            NavigationLink {
                WebPageView(url: Links.about, title: "O nama")
            } label: {
                Label("O nama", systemImage: "info.circle")
            }

            Link(destination: Links.instagram) {
                externalRow("Instagram", detail: "@daskoimladja", systemImage: "at")
            }

            Link(destination: Links.shop) {
                externalRow("Prodavnica", systemImage: "bag")
            }

            Button {
                openURL(Links.sms)
            } label: {
                externalRow("Pošalji SMS", detail: "066 442 266", systemImage: "message")
            }
        }
    }

    /// A row that leaves the app, marked as such.
    private func externalRow(_ title: LocalizedStringKey, detail: String? = nil, systemImage: String) -> some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            if let detail {
                Text(detail)
                    .foregroundColor(.secondary)
            }
            Image(systemName: "arrow.up.right")
                .font(.footnote.weight(.semibold))
                .foregroundColor(.secondary)
        }
    }

    private var appSection: some View {
        Section("Aplikacija") {
            Button {
                openURL(supportMailURL())
            } label: {
                externalRow("Kontaktiraj autora", systemImage: "envelope")
            }

            // Inside the app, like O nama; the page itself links out to mail
            // and to Aptabase, which leave for Mail and Safari.
            NavigationLink {
                WebPageView(url: Links.privacy, title: String(localized: "Politika privatnosti"))
            } label: {
                Label("Politika privatnosti", systemImage: "hand.raised")
            }

            #if !targetEnvironment(macCatalyst)
            // iOS keeps a language per app, apart from the phone's, and offers
            // the choice on the app's own page in Settings once there is more
            // than one language to choose from. A picker of our own would
            // change the app and leave CarPlay, the share sheet and every
            // system dialog behind in the other language. The Mac has the same
            // setting in System Settings, under Language & Region.
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                externalRow("Jezik", detail: AppLanguage.currentName, systemImage: "globe")
            }
            #endif

            // Seven taps on the version is where this sort of thing has lived
            // since long before this app. Nobody finds it by accident, anybody
            // who is told can find it, and the section appearing is its own
            // confirmation - so there is nothing to say here that would also
            // have to be translated.
            HStack {
                Text("Verzija")
                Spacer()
                Text(Self.appVersion)
                    .foregroundColor(.secondary)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 7) {
                withAnimation { settings.showsInstallId = true }
            }

            // Seven taps on the version hand over the install id, because the
            // phone that needs enrolling is this app from the App Store, where
            // a debug-only row would not exist. Safe to leave findable: the id
            // does nothing until it is in the list on the backend. Verbatim
            // throughout - a row nobody looks for has no business in the
            // string catalogue.
            if settings.showsInstallId {
                Button {
                    UIPasteboard.general.string = flags.installId
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "Kopiraj install id")
                        Text(verbatim: "\(String(flags.installId.prefix(8)))… · grupa \(flags.cohort ?? "?")")
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            #if DEBUG
            // The whole point of writing the log to a file: getting it off the
            // phone from wherever the thing went wrong, without a cable and
            // without a Mac. Debug builds only - a shipped app has no business
            // offering this.
            ShareLink(item: AppLog.fileURL) {
                externalRow("Izvezi log", systemImage: "square.and.arrow.up")
            }
            #endif

            #if DEBUG && !targetEnvironment(macCatalyst)
            // The same file, one step shorter: a draft addressed to me with
            // this session and the one before it already attached, so nothing
            // has to be found in Files first.
            Button {
                if MailComposeView.canSend {
                    isComposingLogMail = true
                } else {
                    // No mail account on the device. The draft would open with
                    // nowhere to go, so this falls back to the plain contact
                    // mail and leaves the log to the share sheet above.
                    openURL(supportMailURL())
                }
            } label: {
                externalRow("Pošalji log na mejl", systemImage: "envelope.badge")
            }
            #endif

            #if DEBUG
            Button(role: .destructive) {
                showEraseConfirmation = true
            } label: {
                Label("Obriši sve podatke, uključujući iCloud", systemImage: "trash.slash")
            }
            #endif
        }
    }

    // MARK: Helpers

    private static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "-"
        let build = info?["CFBundleVersion"] as? String ?? "-"
        return "\(version) (\(build))"
    }

    /// The version and the OS, plus how much log is attached - an empty file
    /// is worth noticing before reading it rather than after.
    private static var diagnosticsBody: String {
        let sizes = AppLog.exportURLs.map { url -> String in
            let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
            return "\(url.lastPathComponent): \(size)"
        }
        let attached = sizes.isEmpty ? "nema zapisa" : sizes.joined(separator: "\n")
        return "\n\n---\nAplikacija: \(appVersion)\niOS: \(UIDevice.current.systemVersion)\nLog:\n\(attached)"
    }

    /// Pre-fills the version and OS, so a bug report arrives with the two facts
    /// that are always missing from one.
    private func supportMailURL() -> URL {
        let subject = "AlarmDM \(Self.appVersion)"
        let body = "\n\n---\nAplikacija: \(Self.appVersion)\niOS: \(UIDevice.current.systemVersion)"
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = Links.authorEmail
        components.queryItems = [
            URLQueryItem(name: "subject", value: subject),
            URLQueryItem(name: "body", value: body),
        ]
        return components.url ?? URL(string: "mailto:\(Links.authorEmail)")!
    }
}

// MARK: - Log by mail

#if DEBUG && !targetEnvironment(macCatalyst)
import MessageUI

/// A mail draft with the log files attached. Debug builds only, and not on
/// Catalyst, where MFMailComposeViewController does not exist.
struct MailComposeView: UIViewControllerRepresentable {
    let recipient: String
    let subject: String
    let body: String
    let attachments: [URL]

    /// False when the device has no mail account set up, in which case the
    /// composer would appear and send nothing.
    static var canSend: Bool { MFMailComposeViewController.canSendMail() }

    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        Coordinator { dismiss() }
    }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setToRecipients([recipient])
        controller.setSubject(subject)
        controller.setMessageBody(body, isHTML: false)

        for url in attachments {
            guard let data = try? Data(contentsOf: url) else { continue }
            controller.addAttachmentData(data, mimeType: "text/plain", fileName: url.lastPathComponent)
        }
        return controller
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        private let onFinish: () -> Void

        init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }

        /// Sent, saved or cancelled - the sheet closes either way, and a
        /// failure is the mail app's to report.
        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult,
                                   error: Error?) {
            onFinish()
        }
    }
}
#endif

// MARK: - Web page

/// Used for the "O nama" text, which lives on the site and changes there.
struct WebPageView: View {
    let url: URL
    let title: String

    @State private var isLoading = true

    var body: some View {
        ZStack {
            WebView(url: url, isLoading: $isLoading)
            if isLoading {
                ProgressView()
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .ignoresSafeArea(edges: .bottom)
    }
}

/// Locked to one host. The About page carries the site's own navigation and
/// links out to Facebook, Instagram and YouTube - following those inside the
/// app would make this a web browser, which is a different app to review and a
/// higher age rating. Anything off-host opens in Safari instead.
private struct WebView: UIViewRepresentable {
    let url: URL
    @Binding var isLoading: Bool

    func makeCoordinator() -> Coordinator { Coordinator(isLoading: $isLoading, allowedHost: url.host) }

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView()
        webView.navigationDelegate = context.coordinator
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let isLoading: Binding<Bool>
        private let allowedHost: String?

        init(isLoading: Binding<Bool>, allowedHost: String?) {
            self.isLoading = isLoading
            self.allowedHost = allowedHost
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }

            let host = url.host ?? ""
            let isAllowed = allowedHost.map { host == $0 || host.hasSuffix(".\($0)") } ?? false

            if isAllowed {
                decisionHandler(.allow)
                return
            }

            // A tap on an outside link leaves the app rather than browsing inside it.
            if navigationAction.navigationType == .linkActivated {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoading.wrappedValue = false
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            isLoading.wrappedValue = false
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            isLoading.wrappedValue = false
        }
    }
}

#Preview {
    NavigationStack { SettingsView() }
}

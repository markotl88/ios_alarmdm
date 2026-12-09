//
//  RootView.swift
//  AlarmDM
//
//  The app's root: the four tabs, the mini player above them, and the
//  full screen player that slides over everything.
//

import SwiftUI

struct RootView: View {
    @ObservedObject private var push = PushNotifications.shared
    @State private var currentItem: TabBarItem = .radio
    @StateObject private var playerViewModel = PlayerViewModel(mode: nil)
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var widthClass

    /// How wide the content is allowed to get before it stops following the
    /// window. A list of episode titles set to the full width of a Mac window
    /// is a line of text with a hundred points of subject and eight hundred of
    /// nothing, and an eye has to travel all of it. Everything that scrolls
    /// keeps to this, and so does the mini player, so the two line up.
    /// How wide the detail column is allowed to get.
    ///
    /// Only the wide shell reads it, and a line of text a whole window across
    /// is not a line anybody finishes.
    static let detailWidth: CGFloat = 900

    /// The WiFi-only warning lives here rather than in each list, so the same
    /// alert answers a blocked download wherever it was started - a row, the
    /// player, either tab.
    @State private var blockedEpisode: Podcast?
    @State private var showsMeteredAlert = false

    /// The bookmark confirmation lives here too, so it shows wherever the
    /// capture came from - the player, and later the car.
    @State private var capturedBookmark: Bookmark?
    @State private var capturedFromPhone = true
    /// Set the moment the toast is touched. Typing a note takes longer than
    /// the countdown, and having it close mid-word would be worse than not
    /// offering the field at all.
    @State private var toastHeld = false

    /// Sending to the radio can be started from the player or from an
    /// episode's context menu in either list, so the one thing it has to say -
    /// that it did not work - is answered here, once, wherever it came from.
    /// Success says itself: the radio starts and the phone goes quiet.
    @ObservedObject private var radio = RadioCaster.shared

    var body: some View {
        ZStack {
            // The content column stops at nine hundred points, but the page it
            // sits on does not. Without this the window shows white margins on
            // either side of a grey list, which reads as a panel floating on
            // nothing rather than as a column of content on a page.
            Color(UIColor.systemGroupedBackground)
                .ignoresSafeArea()

            shell

            if playerViewModel.isExpanded {
                FullscreenPlayerView()
                    .environmentObject(playerViewModel)
                    .transition(.move(edge: .bottom))
                    .zIndex(10)
            }

            // Above the full screen player too. The bookmark button is right
            // there, and a confirmation you have to close the player to see is
            // not a confirmation.
            if let bookmark = capturedBookmark {
                VStack {
                    Spacer()
                    BookmarkToastView(
                        bookmark: bookmark,
                        asksForNote: capturedFromPhone,
                        onCategory: { categoryId in
                            BookmarkLibrary.shared.setCategory(categoryId, for: bookmark.id)
                            dismissToast()
                        },
                        onNote: { note in
                            BookmarkLibrary.shared.setNote(note, for: bookmark.id)
                        },
                        onInteract: { toastHeld = true },
                        onDismiss: dismissToast
                    )
                    .id(bookmark.id)
                    .padding(.bottom, toastBottomInset)
                }
                .zIndex(20)
            }
        }
        // The one answer, handed down. Every screen below asks for it
        // instead of working it out from its size class, so none of them can
        // lay itself out for a shape the shell is not in.
        .environment(\.isWideLayout, isWide)
        .background {
            // Measured behind everything rather than wrapped around it: a
            // GeometryReader in the way would change the layout it is there
            // to describe.
            GeometryReader { proxy in
                Color.clear.onChange(of: proxy.size.width, initial: true) { _, width in
                    shellWidth = width
                }
            }
        }
        .onPreferenceChange(TabBarHeight.self) { height in
            tabBarHeight = height
        }
        .animation(.easeInOut(duration: 0.3), value: playerViewModel.isExpanded)
        .environmentObject(playerViewModel)
        .sheet(item: $push.destination) { destination in
            NavigationStack {
                PodcastEpisodesView(show: destination.show)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Zatvori") { push.destination = nil }
                        }
                    }
            }
            .environmentObject(playerViewModel)
        }
        .onReceive(BookmarkLibrary.shared.didCapture) { capture in
            let bookmark = capture.bookmark
            toastHeld = false
            capturedFromPhone = capture.origin == .phone
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                capturedBookmark = bookmark
            }
            // Long enough to reach for a category, short enough not to sit on
            // top of the player. A second capture replaces the first, and the
            // id check keeps the older timer from closing the newer toast.
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                guard capturedBookmark?.id == bookmark.id, !toastHeld else { return }
                dismissToast()
            }
        }
        .onReceive(EpisodeLibrary.shared.downloadBlocked) { podcast in
            blockedEpisode = podcast
            showsMeteredAlert = true
        }
        .alert("Preuzimanje samo preko Wi-Fi mreže", isPresented: $showsMeteredAlert) {
            Button("Preuzmi svejedno") {
                if let blockedEpisode { EpisodeLibrary.shared.download(blockedEpisode, force: true) }
            }
            Button("Isključi ograničenje") {
                AppSettings.shared.downloadsOverWiFiOnly = false
                if let blockedEpisode { EpisodeLibrary.shared.download(blockedEpisode) }
            }
            Button("Otkaži", role: .cancel) { blockedEpisode = nil }
        } message: {
            Text("Trenutno koristiš mobilnu mrežu. Možeš preuzeti samo ovu epizodu ili isključiti ograničenje i za buduća preuzimanja. Ograničenje možeš ponovo uključiti u odeljku Ostalo.")
        }
        .alert("Radio", isPresented: Binding(
            get: { radio.failure != nil },
            set: { if !$0 { radio.failure = nil } }
        )) {
            Button("U redu", role: .cancel) { radio.failure = nil }
        } message: {
            Text(radio.failure ?? "")
        }
        .onAppear { playerViewModel.restorePlaybackState() }
        .onChange(of: scenePhase) { _, phase in
            // Coming back is the moment something may have arrived from
            // another device - the import often lands while the app was away,
            // and nothing else would notice until the next launch. Leaving is
            // ListeningRecorder's, which hears it whether or not this window
            // exists.
            if phase == .active {
                // The player itself first, in case the engine is holding an
                // episode the account has moved on from, and then what this
                // screen shows.
                ListeningAdopter.shared.catchUp()
                playerViewModel.catchUpIfIdle()
            }
        }
    }

    /// The window's own width, once it has been measured.
    @State private var shellWidth: CGFloat?
    /// What the tab bar reported last. The default matches the key's.
    @State private var tabBarHeight: CGFloat = 60

    /// Below this there is not enough width for a sidebar and a column of
    /// episodes to both be worth having.
    private static let sidebarNeeds: CGFloat = 700

    /// Whether to put navigation down the side.
    ///
    /// The size class alone is not the question. A folding phone reports
    /// `.regular` on its inner display in both postures, so half-folded it
    /// got the same sidebar as flat, with the episode list squeezed into what
    /// was left: titles across three lines, dates cut off. The width is what
    /// decides whether two columns fit, so the width is what is asked. Until
    /// the first measurement arrives the size class stands in, which is what
    /// the app did before and is right on everything that does not fold.
    private var isWide: Bool {
        guard widthClass == .regular else { return false }
        guard let shellWidth else { return true }
        return shellWidth >= Self.sidebarNeeds
    }

    // MARK: - The shell

    /// Two shapes for the same four screens. A phone gets the tab bar along
    /// the bottom; anything wider gets them down the side, where an iPad and a
    /// Mac both expect to find navigation - and where the empty half of a wide
    /// window turns into something useful rather than a margin.
    @ViewBuilder
    private var shell: some View {
        if isWide {
            wideShell
        } else {
            compactShell
        }
    }

    private var wideShell: some View {
        // Give navigation a physically shorter viewport while the player is
        // visible. An inset outside the split view can be lost by its nested
        // navigation stacks, leaving the last list rows behind the player.
        VStack(spacing: 0) {
            NavigationSplitView {
                sidebar
            } detail: {
                WidthAwareLayout { screen }
                    .frame(maxWidth: RootView.detailWidth)
                    .frame(maxWidth: .infinity)
            }
            .navigationSplitViewStyle(.balanced)
            .frame(maxHeight: .infinity)

            if playerViewModel.isPresented && !playerViewModel.isExpanded {
                MiniPlayerView()
                    .environmentObject(playerViewModel)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var sidebar: some View {
        List(selection: sidebarSelection) {
            ForEach(TabBarItem.ordered, id: \.self) { item in
                Label(item.title, systemImage: item.iconName)
                    .tag(item)
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Daško i Mlađa")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The sidebar wants to be able to select nothing; this app never does.
    private var sidebarSelection: Binding<TabBarItem?> {
        Binding(
            get: { currentItem },
            set: { selected in
                if let selected { currentItem = selected }
            }
        )
    }

    private var compactShell: some View {
        ZStack {
            VStack(spacing: 0) {
                WidthAwareLayout { screen }

                // rezerviši prostor za MiniPlayer + TabBar
                Spacer().frame(height: playerViewModel.isPresented && !playerViewModel.isExpanded
                               ? MiniPlayerView.height(isWide: isWide)
                               : 0)
                Spacer().frame(height: tabBarHeight)
            }

            VStack(spacing: 0) {
                Spacer()

                if playerViewModel.isPresented && !playerViewModel.isExpanded {
                    MiniPlayerView()
                        .environmentObject(playerViewModel)
                }

                if !playerViewModel.isExpanded {
                    TabBar(currentItem: $currentItem)
                }
            }
        }
    }

    @ViewBuilder
    private var screen: some View {
        switch currentItem {
        case .radio:
            NavigationStack { RadioView() }
        case .shows:
            NavigationStack { ShowView() }
        case .support:
            NavigationStack { SupportView() }
        case .settings:
            NavigationStack { SettingsView() }
        }
    }

    /// Sits just above whatever is at the bottom at that moment: the tab bar,
    /// the mini player on top of it, or nothing at all when the full screen
    /// player is covering both. On a wide window there is no tab bar to clear.
    private var toastBottomInset: CGFloat {
        guard !playerViewModel.isExpanded else { return 32 }
        let miniPlayer = playerViewModel.isPresented ? MiniPlayerView.height(isWide: isWide) : 0
        let tabBar: CGFloat = isWide ? 0 : tabBarHeight
        return tabBar + miniPlayer + 8
    }

    private func dismissToast() {
        toastHeld = false
        withAnimation(.easeInOut(duration: 0.2)) { capturedBookmark = nil }
    }
}

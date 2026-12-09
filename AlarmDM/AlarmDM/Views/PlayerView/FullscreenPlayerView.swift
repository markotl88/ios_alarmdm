//
//  FullscreenPlayerView.swift
//  AlarmDM
//
//  The player the mini bar expands into. Everything here reads the same
//  PlayerViewModel, so the two can never disagree about what is playing.
//

import SwiftUI
import AVKit

struct FullscreenPlayerView: View {
    @EnvironmentObject var playerViewModel: PlayerViewModel
    @ObservedObject private var radio = RadioCaster.shared
    @Environment(\.horizontalSizeClass) private var widthClass

    @State private var dragOffset: CGFloat = 0

    private var isWide: Bool { widthClass == .regular }

    var body: some View {
        Group {
            if isWide {
                wideBody
            } else {
                compactBody
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color("background").ignoresSafeArea())
        .offset(y: dragOffset)
        .gesture(
            DragGesture()
                .onChanged { value in
                    if value.translation.height > 0 { dragOffset = value.translation.height }
                }
                .onEnded { value in
                    if value.translation.height > 120 {
                        withAnimation { playerViewModel.isExpanded = false }
                    }
                    withAnimation { dragOffset = 0 }
                }
        )
    }

    /// The phone: one column, everything centred under the artwork.
    private var compactBody: some View {
        VStack(spacing: 0) {
            handle

            Spacer(minLength: 8)

            Image(playerViewModel.artworkName)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: 300)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .shadow(radius: 12, y: 6)
                .padding(.horizontal, 32)

            titleBlock(alignment: .center)
                .padding(.horizontal, 24)
                .padding(.top, 24)

            if playerViewModel.isLive {
                liveBlock(alignment: .center).padding(.top, 20)
            } else {
                scrubberView
                    .padding(.horizontal, 32)
                    .padding(.top, 20)
            }

            transportControls.padding(.top, 20)

            actionRow.padding(.top, 24)

            Spacer()
        }
    }

    /// A window: artwork on the left, everything you can do on the right.
    ///
    /// Stacked, the same layout leaves a small square of artwork adrift in the
    /// middle of an empty screen with a scrubber running the whole width of a
    /// Mac window under it. Side by side the artwork can be large without
    /// pushing anything off the bottom, and the controls sit in a column of
    /// readable width instead of being stretched across the glass.
    ///
    /// The two columns end on the same line and the artwork grows with the
    /// window. Held at one size, it sat in the middle of a full-screen window
    /// as a postage stamp with a field of empty around it, and the right hand
    /// column floated against nothing.
    private var wideBody: some View {
        GeometryReader { geometry in
            let side = artworkSide(for: geometry.size)

            VStack(spacing: 0) {
                handle

                Spacer(minLength: 0)

                HStack(alignment: .bottom, spacing: 44) {
                    Image(playerViewModel.artworkName)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: side, height: side)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        .shadow(radius: 16, y: 8)

                    // A column the height of the artwork, with everything in
                    // it centred both ways: on the artwork's middle line, and
                    // on its own. The artwork is a centred block, and a column
                    // of left-aligned text beside it reads as a caption that
                    // slipped; centred, the two halves are one composition.
                    VStack(alignment: .center, spacing: 28) {
                        titleBlock(alignment: .center)

                        if playerViewModel.isLive {
                            liveBlock(alignment: .center)
                        } else {
                            scrubberView
                        }

                        controlsGroup
                            .padding(.top, 8)
                    }
                    .frame(width: columnWidth(for: geometry.size, artwork: side),
                           height: side)
                }
                .padding(.horizontal, 48)

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// As large as the window can hold, within reason. The lower bound keeps
    /// it recognisable in a small window; the upper one stops a full-screen
    /// Mac from turning a 1024 pixel drawing into wall art.
    private func artworkSide(for size: CGSize) -> CGFloat {
        let byHeight = size.height - 260
        let byWidth = (size.width - 140) * 0.45
        return min(max(min(byHeight, byWidth), 240), 460)
    }

    /// Wide enough to read a title across, never wider than the artwork it
    /// stands beside - two columns of different widths read as one column and
    /// a leftover.
    private func columnWidth(for size: CGSize, artwork: CGFloat) -> CGFloat {
        let available = size.width - artwork - 44 - 96
        return max(260, min(artwork, available))
    }

    /// The transport and the row under it share a centre line, so the big
    /// button sits over the middle of the small ones rather than over the
    /// first of them. Left aligned against each other they read as two rows
    /// that happen to start in the same place.
    private var controlsGroup: some View {
        VStack(alignment: .center, spacing: 22) {
            transportControls
            actionRow
        }
    }

    private func titleBlock(alignment: TextAlignment) -> some View {
        VStack(alignment: alignment == .center ? .center : .leading, spacing: 6) {
            Text(playerViewModel.title)
                .font(isWide ? .title.weight(.bold) : .title3.weight(.bold))
                .foregroundColor(Color("primaryText"))
                .multilineTextAlignment(alignment)

            Text(playerViewModel.subtitle)
                .font(isWide ? .title3 : .subheadline)
                .foregroundColor(Color("secondaryText"))
                .multilineTextAlignment(alignment)
        }
        .frame(maxWidth: .infinity, alignment: alignment == .center ? .center : .leading)
    }

    private var handle: some View {
        HStack {
            Button {
                withAnimation { playerViewModel.isExpanded = false }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.headline)
                    .foregroundColor(Color("secondaryText"))
                    .padding(12)
            }
            .accessibilityLabel("Zatvori plejer")

            Spacer()
        }
        .padding(.top, 8)
    }

    /// The badge, and under it whatever the station says is playing. The label
    /// only appears when the stream actually announces a track - an empty line
    /// reserved "just in case" would push the layout around every time radio
    /// starts.
    ///
    /// Takes an alignment for the same reason the title block does: centred
    /// under a left aligned title, in a column beside the artwork, it read as
    /// something that had come loose.
    private func liveBlock(alignment: HorizontalAlignment) -> some View {
        let isCentred = alignment == .center

        return VStack(alignment: alignment, spacing: 10) {
            HStack(spacing: 6) {
                PulsingLiveDot(isAnimating: playerViewModel.isPlaying)
                Text("UŽIVO").font(isWide ? .subheadline.weight(.bold) : .caption.weight(.bold))
            }
            .foregroundColor(Color("primaryText"))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color("primaryLink").opacity(0.18)))

            if let track = playerViewModel.liveTrack {
                VStack(alignment: alignment, spacing: 2) {
                    Text(track.title)
                        .font(isWide ? .title3.weight(.semibold) : .subheadline.weight(.semibold))
                        .foregroundColor(Color("primaryText"))
                    if let artist = track.artist {
                        Text(artist)
                            .font(isWide ? .subheadline : .caption)
                            .foregroundColor(Color("secondaryText"))
                    }
                }
                .multilineTextAlignment(isCentred ? .center : .leading)
                .lineLimit(2)
                .padding(.horizontal, isCentred && !isWide ? 32 : 0)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: isCentred ? .center : .leading)
        .animation(.easeInOut(duration: 0.25), value: playerViewModel.liveTrack)
    }

    private var scrubberView: some View {
        ScrubberView(
            currentTime: playerViewModel.currentTime,
            duration: playerViewModel.duration,
            onSeek: { playerViewModel.seek(to: $0) }
        )
    }

    private var transportControls: some View {
        HStack(spacing: isWide ? 44 : 40) {
            // Live radio has nothing to skip through. A dimmed control still
            // invites a tap; leaving it out says what is going on.
            if !playerViewModel.isLive {
                Button {
                    playerViewModel.skipBackward()
                } label: {
                    Image(systemName: "gobackward.15").font(isWide ? .title : .title2)
                }
            }

            Button {
                playerViewModel.togglePlayPause()
            } label: {
                VStack(spacing: 6) {
                    ZStack {
                        let side: CGFloat = isWide ? 88 : 72
                        Circle().fill(Color("primaryLink")).frame(width: side, height: side)
                        if playerViewModel.isBuffering {
                            ProgressView().tint(Color(.systemBackground))
                        } else {
                            Image(systemName: playerViewModel.playButtonSymbol)
                                .font(.system(size: isWide ? 36 : 30))
                                .foregroundColor(Color(.systemBackground))
                        }
                    }
                    if playerViewModel.offersReplay {
                        Text(playerViewModel.playButtonLabel)
                            .font(.caption)
                    }
                }
            }
            .accessibilityLabel(playerViewModel.playButtonLabel)
            .help(playerViewModel.playButtonLabel)

            if !playerViewModel.isLive {
                Button {
                    playerViewModel.skipForward()
                } label: {
                    Image(systemName: "goforward.15").font(isWide ? .title : .title2)
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: playerViewModel.isLive)
        .foregroundColor(Color("primaryText"))
    }

    /// Icon-only, evenly sized: favourite, download, output - and the bookmark
    /// button will join them. Labels under every one would crowd the screen and
    /// say what the glyphs already say. Live radio has nothing to favourite or
    /// download, so only the output picker remains.
    private var actionRow: some View {
        HStack(spacing: 20) {
            if !playerViewModel.isLive {
                favouriteControl
                downloadControl
            }
            bookmarkControl
            if radio.isConfigured {
                radioControl
            }
            routeControl
        }
        .animation(.easeInOut(duration: 0.2), value: playerViewModel.isLive)
    }

    /// Present during live radio too. Half the reason for the button is
    /// catching something said on air, where there is nothing to favourite and
    /// nothing to download.
    private var bookmarkControl: some View {
        PlayerActionButton(
            label: "Zabeleži",
            action: { playerViewModel.addBookmark() }
        ) {
            Image(systemName: playerViewModel.justBookmarked ? "bookmark.fill" : "bookmark")
                .font(.title3)
                .foregroundColor(playerViewModel.justBookmarked ? Color("primaryLink") : Color("primaryText"))
                .scaleEffect(playerViewModel.justBookmarked ? 1.15 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.6),
                           value: playerViewModel.justBookmarked)
        }
    }

    private var favouriteControl: some View {
        PlayerActionButton(
            label: playerViewModel.isFavorite ? "Ukloni iz omiljenih" : "Dodaj u omiljene",
            action: { playerViewModel.toggleFavourite() }
        ) {
            Image(systemName: playerViewModel.isFavorite ? "heart.fill" : "heart")
                .font(.title3)
                .foregroundColor(playerViewModel.isFavorite ? Color("primaryLink") : Color("primaryText"))
        }
    }

    @ViewBuilder
    private var downloadControl: some View {
        if playerViewModel.isDownloading {
            // The ring carries the percentage the caption used to spell out.
            PlayerActionButton(label: "Preuzimanje u toku", action: {}) {
                ZStack {
                    Circle()
                        .trim(from: 0, to: max(playerViewModel.progress, 0.02))
                        .stroke(Color("primaryLink"), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 32, height: 32)
                    Image(systemName: "arrow.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(Color("secondaryText"))
                }
            }
            .disabled(true)
        } else if playerViewModel.showCheckmark {
            PlayerActionButton(label: "Preuzeto", action: {}) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundColor(.green)
            }
            .disabled(true)
        } else if playerViewModel.isDownloaded {
            PlayerActionButton(label: "Obriši preuzeto", action: { playerViewModel.deletePodcast() }) {
                Image(systemName: "trash")
                    .font(.title3)
                    .foregroundColor(.red)
            }
        } else {
            PlayerActionButton(label: "Preuzmi epizodu", action: { playerViewModel.downloadPodcast() }) {
                Image(systemName: "arrow.down")
                    .font(.title3)
                    .foregroundColor(Color("primaryText"))
            }
        }
    }

    /// The box on the local network, beside the output picker because it is
    /// the same gesture - send this somewhere else - even though it works the
    /// other way round. AirPlay streams from the phone and needs it to stay;
    /// the radio is handed an address and fetches the audio itself, so the
    /// phone can be locked or carried out of the building afterwards.
    ///
    /// Only drawn once an address has been entered. See AppSettings.
    ///
    /// One button, two jobs, in the order a person does them: send it there,
    /// then bring it back. It offers to bring it back only when the radio is
    /// holding what this player is showing - a handover made from a list
    /// leaves it holding something else entirely.
    private var radioControl: some View {
        let here = playerViewModel.isOnTheRadio

        return PlayerActionButton(
            label: here ? "Vrati na telefon" : "Pusti na radiju",
            action: {
                if here {
                    radio.takeBack()
                } else {
                    playerViewModel.sendToRadio()
                }
            }
        ) {
            if radio.isSending {
                ProgressView()
            } else {
                Image(systemName: here ? "hifispeaker.fill" : "hifispeaker")
                    .font(.title3)
                    .foregroundColor(here ? Color("primaryLink") : Color("primaryText"))
            }
        }
        .disabled(radio.isSending)
    }

    /// Apple's own picker: AirPods, the car stereo, an AirPlay speaker. It draws
    /// its own glyph and presents the system sheet, and it turns blue by itself
    /// when the sound is going somewhere other than the phone.
    private var routeControl: some View {
        RoutePickerView(
            tintColor: UIColor(named: "primaryText") ?? .label,
            activeTintColor: UIColor(named: "primaryLink") ?? .systemBlue
        )
        .frame(width: 30, height: 30)
        .frame(width: 52, height: 52)
        .background(Circle().fill(Color(.tertiarySystemFill)))
        .accessibilityLabel("Izlaz zvuka")
    }

}

// MARK: - Shared action button

/// One shape for every action under the transport controls, so the row reads as
/// a set rather than as three unrelated buttons.
private struct PlayerActionButton<Content: View>: View {
    let label: LocalizedStringKey
    let action: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        Button(action: action) {
            content()
                .frame(width: 52, height: 52)
                .background(Circle().fill(Color(.tertiarySystemFill)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: - Output picker

/// AVRoutePickerView has no SwiftUI equivalent. Volume stays on the hardware
/// buttons - a slider here would only duplicate them and steal room.
struct RoutePickerView: UIViewRepresentable {
    let tintColor: UIColor
    let activeTintColor: UIColor

    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = false
        view.tintColor = tintColor
        view.activeTintColor = activeTintColor
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = tintColor
        uiView.activeTintColor = activeTintColor
    }
}

// MARK: - Scrubber

/// Plain @State bound straight to the Slider, on purpose.
///
/// It used to be a computed Binding - `scrubTime ?? currentTime` to read, the
/// dragged value into `scrubTime` to write - and after one drag the slider
/// stopped following playback until the player was minimised, which is when
/// that state was destroyed. So something wrote the dragged value back after
/// the gesture handler had cleared it. With no setter of our own there is
/// nothing left to call out of order.
///
/// It lives in its own view for the second half of it: the player above
/// redraws every second as the time advances, and the less of that reaches a
/// live gesture the better. Incoming times are ignored entirely while a drag
/// is in flight rather than fighting it for the value.
struct ScrubberView: View {

    let currentTime: TimeInterval
    let duration: TimeInterval
    let onSeek: (TimeInterval) -> Void

    @State private var value: Double = 0
    @State private var isScrubbing = false

    var body: some View {
        VStack(spacing: 4) {
            Slider(value: $value, in: 0...max(duration, 1)) { editing in
                isScrubbing = editing
                if !editing { onSeek(value) }
            }
            .tint(Color("primaryLink"))
            .disabled(duration <= 0)

            HStack {
                Text(Self.format(value))
                Spacer()
                Text(Self.format(duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundColor(Color("secondaryText"))
        }
        .onAppear { value = currentTime }
        .onChange(of: currentTime) { _, new in
            guard !isScrubbing else { return }
            value = new
        }
    }

    static func format(_ time: TimeInterval) -> String {
        guard time.isFinite, time >= 0 else { return "--:--" }
        let total = Int(time)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%02d:%02d", minutes, seconds)
    }
}

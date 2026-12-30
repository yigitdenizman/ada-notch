import SwiftUI

/// Üst köşeleri ekran kenarına doğru açılan, alt köşeleri yuvarlak çentik biçimi.
struct NotchShape: Shape {
    var flare: CGFloat
    var radius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(flare, radius) }
        set { flare = newValue.first; radius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let left = r.minX + flare, right = r.maxX - flare
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: left, y: r.minY + flare), control: CGPoint(x: left, y: r.minY))
        p.addLine(to: CGPoint(x: left, y: r.maxY - radius))
        p.addQuadCurve(to: CGPoint(x: left + radius, y: r.maxY), control: CGPoint(x: left, y: r.maxY))
        p.addLine(to: CGPoint(x: right - radius, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: right, y: r.maxY - radius), control: CGPoint(x: right, y: r.maxY))
        p.addLine(to: CGPoint(x: right, y: r.minY + flare))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: right, y: r.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: Animasyon

private struct Melt: ViewModifier {
    var amount: CGFloat
    func body(content: Content) -> some View {
        content.blur(radius: 9 * amount).opacity(1 - amount).scaleEffect(1 - 0.14 * amount, anchor: .top)
    }
}

private extension AnyTransition {
    /// İçerik bulanıklıktan netleşerek gelir, çabucak eriyip gider.
    static var melt: AnyTransition {
        let melt = AnyTransition.modifier(active: Melt(amount: 1), identity: Melt(amount: 0))
        return .asymmetric(insertion: melt.animation(.smooth(duration: 0.32).delay(0.07)),
                           removal: melt.animation(.easeOut(duration: 0.13)))
    }
}

struct IslandView: View {
    @ObservedObject var island: Island
    var openMenu: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let size = island.size
        let glass = island.transparent && !reduceTransparency
        let flare: CGFloat = island.expanded ? 8 : 5
        let shape = NotchShape(flare: flare, radius: island.expanded ? 24 : island.swelling ? 13 : 11)

        ZStack(alignment: .topLeading) {
            Group {
                if island.expanded {
                    ExpandedView(island: island, music: island.music, countdown: island.countdown, tray: island.tray, openMenu: openMenu)
                        .transition(.melt)
                } else if let notice = island.notice {
                    NoticeView(notice: notice, level: island.battery.level, notch: island.notch, wing: island.wing)
                        .id(notice)
                        .transition(.melt)
                } else if island.wing > 0 {
                    CompactView(island: island, music: island.music, countdown: island.countdown, tray: island.tray)
                        .transition(.melt)
                }
            }
            .frame(maxWidth: .infinity, alignment: .top)

            // Her kaynağın kapağı tek bir görünüm: ada açılırken büyür, kaynak değişince yer değiştirir.
            if showsArtwork {
                ForEach(island.music.sources) { source in
                    SourceArtwork(source: source, place: place(of: source, in: size)) { island.music.selectNext() }
                }
                .transition(.melt)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .padding(.horizontal, flare)
        .clipShape(shape)
        // Zemin koyu olmadığında yazılar ince bir gölgeyle ayrışır.
        .shadow(color: .black.opacity(glass ? 0.45 : 0), radius: 1.5, y: 0.5)
        .background {
            if glass {
                // Kapalıyken zemin yok: içerik doğrudan menü çubuğunun üstünde durur.
                Glass(shape: shape).opacity(island.expanded ? 1 : 0)
            } else {
                shape.fill(.black).shadow(color: .black.opacity(island.expanded ? 0.35 : 0), radius: 10, y: 4)
            }
        }
        .animation(motion, value: size)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.45, bounce: 0.28), value: island.music.shownID)
        .animation(.smooth(duration: 0.3), value: island.visiblePage)
        .animation(.smooth(duration: 0.25), value: island.dropping)
        .animation(.smooth(duration: 0.3), value: island.notice)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }

    /// Açılırken hafifçe yaylanır, kapanırken sekmeden toplanır.
    private var motion: Animation {
        if reduceMotion { return .easeOut(duration: 0.15) }
        return island.expanded || island.swelling ? .spring(duration: 0.46, bounce: 0.3) : .spring(duration: 0.38, bounce: 0.12)
    }

    /// Gösterilen kaynağın kapağı büyük durur; diğerleri onun köşesine küçük küçük dizilir.
    private func place(of source: MusicController.Source, in size: CGSize) -> SourceArtwork.Place {
        let music = island.music, shown = source.id == music.shownID
        guard island.expanded else {
            let side: CGFloat = 20
            return .init(origin: CGPoint(x: (size.width - island.notch.width) / 4 - side / 2 + 1, y: (size.height - side) / 2),
                         side: side, corner: 5.5, visible: shown, badge: false)
        }
        let top = island.notch.height + 4
        if shown { return .init(origin: CGPoint(x: 16, y: top), side: 44, corner: 10, visible: true, badge: false) }
        let depth = CGFloat(music.sources.filter { $0.id != music.shownID }.firstIndex { $0.id == source.id } ?? 0)
        return .init(origin: CGPoint(x: 45 + depth * 3, y: top + 29 - depth * 3), side: 20, corner: 6, visible: depth < 3, badge: true, depth: depth)
    }

    private var showsArtwork: Bool {
        guard island.music.track != nil else { return false }
        return island.expanded ? island.visiblePage == .music : island.notice == nil && island.music.isPlaying
    }
}

// MARK: Cam

/// Açık adanın arkasını gösteren cam zemini. Koyuluk eklenmez; cam yalnızca çok açık zeminlerde kendini ayarlar.
private struct Glass: View {
    var shape: NotchShape

    var body: some View {
        Color.clear.glassEffect(.regular, in: shape)
            .overlay(shape.stroke(.white.opacity(0.16), lineWidth: 1))
    }
}

// MARK: Kapalı hâl

/// Kameranın iki yanına birer küçük içerik koyar.
private struct Wings<Left: View, Right: View>: View {
    var notch: CGSize
    var wing: CGFloat
    @ViewBuilder var left: Left
    @ViewBuilder var right: Right

    var body: some View {
        HStack(spacing: 0) {
            ZStack { left }.frame(width: wing, height: notch.height)   // boşken de yerini korur
            Color.clear.frame(width: notch.width, height: notch.height)
            ZStack { right }.frame(width: wing, height: notch.height)
        }
        .fixedSize()
    }
}

private struct CompactView: View {
    @ObservedObject var island: Island
    @ObservedObject var music: MusicController
    @ObservedObject var countdown: Countdown
    @ObservedObject var tray: Tray

    var body: some View {
        Wings(notch: island.notch, wing: island.wing) {
            if !music.isPlaying {   // çalarken bu yerde kapak durur
                Image(systemName: countdown.isPaused ? "pause.fill" : countdown.isActive ? "timer" : "tray.full.fill")
                    .foregroundStyle(countdown.isActive ? .orange : .white)
                    .contentTransition(.symbolEffect(.replace))
            }
        } right: {
            if countdown.isActive {
                RemainingText(countdown: countdown, size: 12)
            } else if music.isPlaying {
                Bars(color: music.tint).frame(width: 15, height: 12)
            } else {
                Text("\(tray.items.count)").monospacedDigit().foregroundStyle(.white)
                    .contentTransition(.numericText())
                    .accessibilityLabel("Rafta \(tray.items.count) dosya")
            }
        }
        .font(.system(size: 12, weight: .semibold))
    }
}

private struct NoticeView: View {
    var notice: Island.Notice
    var level: Int
    var notch: CGSize
    var wing: CGFloat
    @State private var bounce = 0

    var body: some View {
        Wings(notch: notch, wing: wing) {
            Image(systemName: icon)
                .symbolEffect(.bounce, value: bounce)
        } right: {
            Text(detail).monospacedDigit()
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(color)
        .onAppear { bounce += 1 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(detail)")
    }

    private var detail: String {
        switch notice {
        case .timerDone: "Bitti"
        case .sent: "Gitti"
        default: "%\(level)"
        }
    }

    private var title: String {
        switch notice {
        case .charging: "Şarj oluyor"
        case .unplugged: "Şarjdan çıktı"
        case .lowBattery: "Pil azaldı"
        case .timerDone: "Süre doldu"
        case .sent: "Dosya gönderildi"
        }
    }
    private var icon: String {
        switch notice {
        case .charging: "bolt.fill"
        case .unplugged: "powerplug.fill"
        case .lowBattery: "battery.25percent"
        case .timerDone: "bell.fill"
        case .sent: "paperplane.fill"
        }
    }
    private var color: Color {
        switch notice {
        case .charging: .green
        case .unplugged: .white
        case .lowBattery: .red
        case .timerDone: .orange
        case .sent: .blue
        }
    }
}

// MARK: Açık hâl

private struct ExpandedView: View {
    @ObservedObject var island: Island
    @ObservedObject var music: MusicController
    @ObservedObject var countdown: Countdown
    @ObservedObject var tray: Tray
    var openMenu: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                corner
                Spacer()
                Text("%\(island.battery.level)")
                    .monospacedDigit()
                    .foregroundStyle(batteryColor)
                    .accessibilityLabel("Pil yüzde \(island.battery.level)")
                IconButton(icon: "gearshape.fill", label: "Ayarlar", size: 10, action: openMenu)
                    .padding(.trailing, -6)
            }
            .font(.system(size: 11, weight: .medium))
            .frame(height: island.notch.height)

            ZStack {
                switch island.visiblePage {
                case .music: MusicPage(music: music).transition(.melt)
                case .timer: TimerPage(countdown: countdown).transition(.melt)
                case .tray:
                    if island.dropping {
                        DropTarget().transition(.melt)
                    } else {
                        TrayPage(tray: tray).transition(.melt)
                    }
                }
            }
            .frame(height: 44)
            .padding(.top, 4)
        }
        .padding(.horizontal, 16)
        .frame(width: Island.openWidth)
    }

    /// Sol üst köşe: diğer sayfalara geçiş. Sayan zamanlayıcı simge yerine süresiyle görünür.
    private var corner: some View {
        HStack(spacing: 0) {
            ForEach(island.otherPages, id: \.self) { page in
                if page == .timer, countdown.isActive {
                    Button { island.page = page } label: {
                        RemainingText(countdown: countdown, size: countdown.total >= 3600 ? 9.5 : 11)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .padding(.leading, island.otherPages.first == page ? 7 : 3)
                    .accessibilityLabel("Zamanlayıcı")
                } else {
                    IconButton(icon: icon(for: page), label: label(for: page), size: 10.5) { island.page = page }
                }
            }
        }
        .fixedSize()
        .padding(.leading, -7)
    }

    private func icon(for page: Island.Page) -> String {
        switch page {
        case .music: "music.note"
        case .timer: "timer"
        case .tray: tray.items.isEmpty ? "tray" : "tray.full.fill"
        }
    }

    private func label(for page: Island.Page) -> String {
        switch page {
        case .music: "Müzik"
        case .timer: "Zamanlayıcı"
        case .tray: "Dosya rafı"
        }
    }

    private var batteryColor: Color {
        island.battery.pluggedIn ? .green : island.battery.level <= 20 ? .red : .white.opacity(0.75)
    }
}

private struct MusicPage: View {
    @ObservedObject var music: MusicController

    private var trackID: String { (music.shownID ?? "") + (music.track?.title ?? "") }

    /// Birden fazla kaynak varken hangisinin gösterildiği belli olsun.
    private var subtitle: String {
        guard let shown = music.shown else { return "" }
        return music.sources.count > 1 ? [shown.track.artist, shown.name].filter { !$0.isEmpty }.joined(separator: " · ") : shown.track.artist
    }

    var body: some View {
        HStack(spacing: 10) {
            Color.clear.frame(width: 44, height: 44)   // kapağın yeri
            VStack(alignment: .leading, spacing: 2) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(music.track?.title ?? "")
                        .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.7))
                }
                .lineLimit(1)
                .id(trackID)
                .transition(.blurReplace)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    ProgressLine(value: music.progress(at: context.date), color: music.tint)
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(.smooth(duration: 0.35), value: trackID)
            HStack(spacing: 0) {
                StepButton(step: music.previousStep, track: ("backward.fill", "Önceki"),
                           seconds: ("gobackward.10", "10 saniye geri"), action: music.previous)
                IconButton(icon: music.isPlaying ? "pause.fill" : "play.fill",
                           label: music.isPlaying ? "Duraklat" : "Çal", size: 16, action: music.togglePlay)
                StepButton(step: music.nextStep, track: ("forward.fill", "Sonraki"),
                           seconds: ("goforward.10", "10 saniye ileri"), action: music.next)
            }
            .padding(.trailing, -6)
        }
    }
}

/// Parça değiştirir; kaynak bunu desteklemiyorsa 10 saniye atlar.
private struct StepButton: View {
    var step: MusicController.Step
    var track: (icon: String, label: String)
    var seconds: (icon: String, label: String)
    var action: () -> Void

    var body: some View {
        let kind = step == .seconds ? seconds : track
        IconButton(icon: kind.icon, label: kind.label, size: step == .seconds ? 14 : 11, box: 25, action: action)
            .disabled(step == .unavailable)
            .opacity(step == .unavailable ? 0.3 : 1)
    }
}

/// Bir kaynağın kapağı. Birden fazla kaynak varken tıklanınca sıradakine geçilir.
private struct SourceArtwork: View {
    struct Place: Equatable {
        var origin: CGPoint
        var side: CGFloat
        var corner: CGFloat
        var visible: Bool
        var badge: Bool
        var depth: CGFloat = 0
    }

    var source: MusicController.Source
    var place: Place
    var onTap: () -> Void

    var body: some View {
        Artwork(image: source.artwork, side: place.side, corner: place.corner)
            .saturation(place.badge && !source.isPlaying ? 0.15 : 1)
            .overlay(RoundedRectangle(cornerRadius: place.corner, style: .continuous)
                .strokeBorder(.white.opacity(place.badge ? 0.9 : 0), lineWidth: 1.25))
            .scaleEffect(place.side == 44 && !source.isPlaying ? 0.9 : 1)
            .animation(.spring(duration: 0.35, bounce: 0.35), value: source.isPlaying)
            .contentShape(Rectangle().inset(by: place.badge ? -4 : 0))
            .onTapGesture(perform: onTap)
            .offset(x: place.origin.x, y: place.origin.y)
            .opacity(place.visible ? 1 : 0)
            .allowsHitTesting(place.visible && place.side != 20 || place.badge)
            .zIndex(place.badge ? 2 - place.depth / 10 : 1)
            .accessibilityElement()
            .accessibilityHidden(!place.badge)
            .accessibilityLabel("\(source.track.title), \(source.name). Buna geç")
            .accessibilityAddTraits(.isButton)
    }
}

private struct ProgressLine: View {
    var value: Double
    var color: Color

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16))
                Capsule().fill(color).frame(width: g.size.width * value)
            }
        }
        .frame(height: 3)
        .animation(.linear(duration: 1), value: value)
        .accessibilityHidden(true)
    }
}

private struct TimerPage: View {
    @ObservedObject var countdown: Countdown

    var body: some View {
        HStack(spacing: 6) {
            if countdown.isActive {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let left = countdown.total > 0 ? countdown.remaining(at: context.date) / countdown.total : 0
                    Circle().stroke(.white.opacity(0.16), lineWidth: 2.5)
                        .overlay(Circle().trim(from: 0, to: left)
                            .stroke(.orange, style: .init(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90)))
                        .animation(.linear(duration: 1), value: left)
                }
                .frame(width: 18, height: 18)
                RemainingText(countdown: countdown, size: 17).padding(.leading, 4)
                Spacer()
                Pill(title: "+1 dk") { countdown.addMinute() }
                IconButton(icon: countdown.isPaused ? "play.fill" : "pause.fill",
                           label: countdown.isPaused ? "Sürdür" : "Duraklat", size: 12) { countdown.togglePause() }
                IconButton(icon: "xmark", label: "İptal", size: 11) { countdown.cancel() }
                    .padding(.trailing, -6)
            } else {
                Image(systemName: "timer").font(.system(size: 14, weight: .medium)).foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Spacer()
                ForEach([5, 10, 25, 60], id: \.self) { minutes in
                    Pill(title: minutes == 60 ? "1 sa" : "\(minutes) dk") { countdown.start(minutes: minutes) }
                }
            }
        }
        .animation(.smooth(duration: 0.3), value: countdown.isActive)
    }
}

/// Dosya sürüklenirken görünen bırakma alanı.
private struct DropTarget: View {
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "arrow.down.doc.fill")
            Text("Buraya bırak")
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.blue.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(.blue.opacity(0.7), style: .init(lineWidth: 1.2, dash: [5, 4])))
    }
}

private struct TrayPage: View {
    @ObservedObject var tray: Tray

    var body: some View {
        HStack(spacing: 8) {
            if tray.items.isEmpty {
                Text("Dosyayı çentiğe sürükle").font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
                Spacer()
                Pill(title: "AirDrop'u aç", action: tray.openAirDropWindow)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(tray.items) { item in
                            TrayThumbnail(item: item) { tray.remove(item) }
                                .transition(.scale(scale: 0.5).combined(with: .opacity))
                        }
                        if let only = tray.items.first, tray.items.count == 1 {
                            Text(only.url.lastPathComponent)
                                .font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white)
                                .lineLimit(2).truncationMode(.middle)
                                .frame(maxWidth: 110, alignment: .leading)
                        }
                    }
                }
                Pill(title: "AirDrop", color: .blue, action: tray.sendWithAirDrop)
                IconButton(icon: "xmark", label: "Rafı boşalt", size: 10, action: tray.clear)
                    .padding(.leading, -4).padding(.trailing, -6)
            }
        }
        .animation(.spring(duration: 0.35, bounce: 0.25), value: tray.items.map(\.id))
    }
}

/// Raftaki dosya: başka bir pencereye sürüklenebilir, üstüne gelince kaldırma düğmesi çıkar.
private struct TrayThumbnail: View {
    var item: Tray.Item
    var remove: () -> Void
    @State private var hovering = false

    var body: some View {
        Image(nsImage: item.thumbnail).resizable().scaledToFill()
            .frame(width: 40, height: 40)
            .background(.white.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 0.75))
            .overlay(alignment: .topTrailing) {
                if hovering {
                    Button(action: remove) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13)).symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .black.opacity(0.75))
                    }
                    .buttonStyle(PressStyle())
                    .padding(1)
                    .accessibilityLabel("Raftan kaldır")
                }
            }
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onDrag { NSItemProvider(object: item.url as NSURL) }
            .accessibilityLabel(item.url.lastPathComponent)
    }
}

// MARK: Parçalar

private struct RemainingText: View {
    @ObservedObject var countdown: Countdown
    var size: CGFloat

    var body: some View {
        TimelineView(.periodic(from: countdown.endDate ?? .now, by: 1)) { context in
            let left = countdown.remaining(at: context.date)
            Text(Countdown.format(left))
                .font(.system(size: size, weight: .semibold)).monospacedDigit()
                .foregroundStyle(.orange)
                .contentTransition(.numericText(countsDown: true))
                .animation(.smooth(duration: 0.3), value: Int(left.rounded(.up)))
        }
    }
}

private struct Artwork: View {
    var image: NSImage?
    var side: CGFloat
    var corner: CGFloat

    var body: some View {
        ZStack {
            Color(white: 0.16)
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
                    .id(ObjectIdentifier(image))
                    .transition(.blurReplace)
            } else {
                Image(systemName: "music.note").font(.system(size: side * 0.45)).foregroundStyle(.white.opacity(0.7))
            }
        }
        .animation(.smooth(duration: 0.35), value: image)
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Basınca içe çöken düğme.
private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.82 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.5), value: configuration.isPressed)
    }
}

private struct IconButton: View {
    var icon: String
    var label: String
    var size: CGFloat
    var box: CGFloat?
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white.opacity(hovering ? 1 : 0.75))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: box ?? size + 14, height: box ?? size + 14)
                .background(Circle().fill(.white.opacity(hovering ? 0.14 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityLabel(label)
    }
}

private struct Pill: View {
    var title: String
    var color: Color?
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10).frame(height: 24)
                .background(Capsule().fill(color.map { $0.opacity(hovering ? 1 : 0.85) } ?? .white.opacity(hovering ? 0.26 : 0.13)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Çalan müziği gösteren çubuklar. Core Animation ile döner, uygulamanın işlemcisini yormaz.
private struct Bars: NSViewRepresentable {
    var color: Color

    func makeNSView(context: Context) -> BarsView { BarsView() }
    func updateNSView(_ view: BarsView, context: Context) { view.color = NSColor(color) }

    final class BarsView: NSView {
        private var bars: [CALayer] = []
        var color = NSColor.white { didSet { bars.forEach { $0.backgroundColor = color.cgColor } } }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            bars = (0..<4).map { _ in
                let bar = CALayer()
                bar.cornerRadius = 1.25
                bar.backgroundColor = color.cgColor
                layer?.addSublayer(bar)
                return bar
            }
        }
        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            let width: CGFloat = 2.5
            let gap = (bounds.width - width * CGFloat(bars.count)) / CGFloat(bars.count - 1)
            for (i, bar) in bars.enumerated() {
                bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height * 0.6)
                bar.position = CGPoint(x: width / 2 + CGFloat(i) * (width + gap), y: bounds.midY)
            }
            animate()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            animate()
        }

        private func animate() {
            guard window != nil, bounds.height > 0,
                  !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
            let patterns: [[CGFloat]] = [[0.3, 0.9, 0.5, 1, 0.3], [0.8, 0.4, 1, 0.5, 0.8], [0.5, 1, 0.3, 0.8, 0.5], [0.9, 0.5, 0.7, 0.3, 0.9]]
            for (i, bar) in bars.enumerated() {
                let animation = CAKeyframeAnimation(keyPath: "bounds.size.height")
                animation.values = patterns[i].map { $0 * bounds.height }
                animation.duration = 1.0 + Double(i) * 0.13
                animation.repeatCount = .infinity
                animation.calculationMode = .cubic
                animation.isRemovedOnCompletion = false
                bar.add(animation, forKey: "bars")
            }
        }
    }
}

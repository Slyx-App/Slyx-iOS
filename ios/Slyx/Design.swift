// Copyright (C) 2026 YAi. All rights reserved.
import SwiftUI
import AVKit

let spectrum = LinearGradient(colors: [Color(red: 0.1, green: 0.84, blue: 0.94), Color(red: 0.17, green: 0.47, blue: 1), Color(red: 0.47, green: 0.19, blue: 0.94)], startPoint: .topLeading, endPoint: .bottomTrailing)

struct CanvasBackground: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.colorScheme) private var scheme
    var welcome = false

    var body: some View {
        let night = scheme == .dark
        let neon = store.theme == "neon"
        let base = night && neon ? Color(red: 0.058, green: 0.06, blue: 0.165) : store.palette.bg
        let top = neon ? Color(red: 0.29, green: 0.18, blue: 0.62) : store.palette.accent
        return ZStack {
            base
            RadialGradient(colors: [top.opacity(night ? 0.79 : 0.16),.clear], center: .topTrailing, startRadius: 0, endRadius: 660)
            RadialGradient(colors: [.cyan.opacity(welcome ? 0.51 : 0.12), .clear], center: UnitPoint(x: 0,y: 0.69), startRadius: 0,endRadius: welcome ? 330 : 450)
            RadialGradient(colors: [.pink.opacity(welcome ? 0.41 : 0.09),.clear],center: UnitPoint(x: 0.93,y: 0.72),startRadius: 0,endRadius: welcome ? 260 : 420)
            if welcome {
                RadialGradient(colors: [.blue.opacity(0.47),.clear],center: .bottomLeading,startRadius: 0,endRadius: 247)
            }
        }.ignoresSafeArea()
    }
}

struct GlassSurface: View {
    var radius: CGFloat
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark = scheme == .dark
        let colors = dark ? [Color.white.opacity(0.18),Color.white.opacity(0.065)] : [Color.white.opacity(0.93),Color.white.opacity(0.55)]
        let shape = RoundedRectangle(cornerRadius: radius,style: .continuous)
        return shape.fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.46), .white.opacity(0.08),.white.opacity(0.21)], startPoint: .topLeading, endPoint: .bottomTrailing),lineWidth: 1.15))
            .shadow(color: .black.opacity(dark ? 0.35 : 0.10), radius: 5,y: 4)
    }
}

extension View {
    func glass(_ radius: CGFloat = 18) -> some View {
        background(GlassSurface(radius: radius))
    }
}

struct Brand: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(spacing: 2) {
            if let path = Bundle.main.path(forResource: "slyx-icon-192", ofType: "png"),
               let image = UIImage(contentsOfFile: path) {
                Image(uiImage: image).resizable().frame(width: 94,height: 94).blendMode(scheme == .dark ? .screen : .normal)
            }
            VStack(spacing: 0) {
                HStack(spacing: 0) { Text("Sly"); Text("X").foregroundStyle(spectrum) }.font(.system(size: 48,weight: .bold,design: .rounded)).italic().scaleEffect(x: 1.18,y: 0.92)
                Text("PLAYER").font(Onest.captionB).tracking(9)
            }
        }.accessibilityElement(children: .ignore).accessibilityLabel("SlyX Player")
    }
}

struct LookSelector: View {
    @EnvironmentObject var store: AppStore
    var body: some View {
        HStack(spacing: 12) {
            choice("classic")
            choice("vizo")
        }
    }

    private func choice(_ name: String) -> some View {
        Button {
            store.pickLook(name)
        } label: {
            VStack(alignment: .leading) {
                VStack(alignment: .leading, spacing: 5) {
                    if name == "classic" {
                        ForEach(0..<3, id: \.self) { i in
                            Capsule().fill(.white.opacity(0.85)).frame(width: CGFloat(72 - i*12),height: 5)
                        }
                    }
                    ForEach(0..<(name == "classic" ? 1 : 2), id: \.self) { _ in
                        HStack(spacing: 3) {
                            ForEach(0..<4, id: \.self) { i in
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(name == "classic" ? (i == 0 ? Color.blue : Color.mint) : (i == 0 ? Color.cyan : Color.indigo.opacity(0.4)))
                                    .frame(height: name == "classic" ? 15 : 23)
                            }
                        }
                    }
                }.padding(8).background(Color.black.opacity(0.56), in: RoundedRectangle(cornerRadius: 12))
                HStack(spacing: 5) { if store.shell == name { Circle().fill(.cyan).frame(width: 8,height: 8) }; Text(store.t(name == "vizo" ? "look_vizo" : name)).font(Onest.captionB) }
            }
            .padding(8).frame(maxWidth: 148).glass().shadow(color: store.shell == name ? .cyan.opacity(0.42) : .clear, radius: 10)
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(store.shell == name ? Color.cyan : Color.clear, lineWidth: 2))
            .overlay(alignment: .topTrailing) {
                if name == "vizo" {
                    Text(store.t("look_best")).font(Onest.caption2B).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 9).padding(.vertical, 4).background(spectrum, in: Capsule()).offset(x: 6, y: -9)
                        .accessibilityIdentifier("look-best")
                }
            }
        }.buttonStyle(.plain).accessibilityIdentifier("look-" + name)
            .accessibilityAddTraits(store.shell == name ? .isSelected : [])
    }
}

struct StationIcon: View {
    let channel: ChannelItem
    var body: some View {
        AsyncImage(url: URL(string: channel.logo)) { image in
            image.resizable().scaledToFit()
        } placeholder: {
            Text(String(channel.name.prefix(1)).uppercased()).font(Onest.subheadlineB)
        }
        .frame(width: 44, height: 44)
        .background(LinearGradient(colors: [Color(red: 0.16, green: 0.33, blue: 0.47), Color(red: 0.12, green: 0.21, blue: 0.36)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .foregroundStyle(.white)
        .accessibilityHidden(true)
    }
}

struct SectionHeader: View {
    @EnvironmentObject var store: AppStore
    let name: String
    @State private var look = false
    var body: some View {
        HStack(spacing: 9) {
            if name != "home" { Text(store.t(name)).font(Onest.titleB).lineLimit(1).minimumScaleFactor(0.65) }
            Spacer()
            if name == "home" && store.activeSource != nil {
                Button { Task { await store.refreshActive() } } label: { GlassIcon(symbol: "arrow.clockwise", size: 40).rotationEffect(.degrees(store.loading ? 180 : 0)) }
                    .disabled(store.loading).accessibilityLabel(store.t("vizo_sync")).accessibilityIdentifier("home-refresh")
                Button { look = true } label: { GlassIcon(symbol: "paintpalette", size: 40) }
                    .accessibilityLabel(store.t("shell_appearance")).accessibilityIdentifier("home-theme")
            }
            NavigationLink { SourcesView() } label: { Image(systemName: "plus.square.on.square").frame(width: 40,height: 40).glass(22) }
                .accessibilityLabel(store.t("sources")).accessibilityIdentifier("add-" + name)
            NavigationLink { SearchView() } label: { Image(systemName: "magnifyingglass").frame(width: 40,height: 40).glass(22) }
                .accessibilityLabel(store.t("search")).accessibilityIdentifier("search-" + name)
            Button { store.showSettings = true } label: {
                ProfileAvatar(profile: store.currentProfile, size: 40)
            }.accessibilityLabel(store.t("settings")).accessibilityIdentifier(name == "live" ? "open-live-settings" : name + "-settings")
        }.foregroundStyle(store.palette.text)
        .sheet(isPresented: $look) { LookSheet() }
    }
}

struct ProgrammeSummary: View {
    @EnvironmentObject var store: AppStore
    let channel: ChannelItem
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            if let p = store.currentProgramme(channel.id) {
                VStack(alignment: .leading, spacing: 5) {
                Text(p.title).font(Onest.caption).lineLimit(1).foregroundStyle(store.palette.secondary)
                ProgressView(value: min(1,max(0,(context.date.timeIntervalSince1970 - p.start) / max(1,p.stop - p.start))))
                    .tint(.cyan).accessibilityLabel(p.title)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct OnAirPreview: View {
    @EnvironmentObject var store: AppStore
    let channel: ChannelItem
    var playPreview: (() -> Void)? = nil
    var body: some View {
        Button { if let playPreview { playPreview() } else { store.openChannel(channel) } } label: {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [.black, .teal.opacity(0.26), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                // Пока открыт плеер, превью под ним отпускает видео: один поток не рисуется в двух местах.
                if store.playing == nil && store.canPreview(channel) {
                    PlayerLayerSurface(player: store.previewPlayer, gravity: .resizeAspect) { _ in }
                        .allowsHitTesting(false)
                        .task(id: channel.id) { store.startPreview(channel) }
                        .onDisappear { store.pausePreview() }
                }
                LinearGradient(colors: [.black.opacity(0.52), .clear, .black.opacity(0.82)], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading) {
                    Text("● " + store.t("onAir").uppercased()).font(Onest.caption2B).foregroundStyle(.red)
                    Spacer()
                    HStack {
                        StationIcon(channel: channel)
                        Text(channel.name).font(Onest.calloutB)
                        Spacer()
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                    }
                }.padding(12)
            }.frame(height: 190).foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius: 18))
        }.accessibilityIdentifier("channel-preview")
    }
}

struct PosterCard: View {
    let label: String
    let art: String

    var body: some View {
        let hue = Double(label.utf8.reduce(0) { ($0 * 31 + Int($1)) % 360 }) / 360
        ZStack {
            LinearGradient(colors: [Color(hue: hue,saturation: 0.6,brightness: 0.92), Color(hue: hue,saturation: 0.75,brightness: 0.25)], startPoint: .top, endPoint: .bottom)
            Circle().fill(.white.opacity(0.26)).frame(width: 55,height: 55).offset(x: 37,y: -16)
            if let url = URL(string: art), !art.isEmpty {
                AsyncImage(url: url) { image in image.resizable().scaledToFit() } placeholder: { ProgressView() }
            } else {
                Text(String(label.prefix(2))).font(Onest.title2B).foregroundStyle(.white)
            }
        }.frame(width: 158,height: 95).clipShape(RoundedRectangle(cornerRadius: 15))
    }
}

struct HomeHero: View {
    @EnvironmentObject var store: AppStore
    let channels: [ChannelItem]
    @State private var selected = 0

    var body: some View {
        TabView(selection: $selected) {
            ForEach(channels.indices, id: \.self) { i in
                slide(channels[i]).tag(i).accessibilityHidden(i != selected)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(height: 425)
        .onChange(of: channels.count) { count in if selected >= count { selected = 0 } }
    }

    private func featuredProgramme(_ channel: ChannelItem) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            let show = store.currentProgramme(channel.id)
            VStack(alignment: .leading, spacing: 8) {
                Text(store.groupName(channel.group)).foregroundStyle(.mint).font(Onest.captionB)
                Text(show?.title ?? channel.name).font(Onest.size(33, .heavy, like: .largeTitle))
                    .lineLimit(2).minimumScaleFactor(0.8)
                if let show {
                    HStack {
                        Text(channel.name).lineLimit(1)
                        Text(Date(timeIntervalSince1970: show.start),style: .time)
                        Text("–")
                        Text(Date(timeIntervalSince1970: show.stop),style: .time)
                    }.font(Onest.captionB).foregroundStyle(.white.opacity(0.78))
                    if !show.detail.isEmpty {
                        Text(show.detail).font(Onest.subheadline).lineLimit(3).foregroundStyle(.white.opacity(0.9))
                    }
                }
            }
        }
    }

    private func slide(_ channel: ChannelItem) -> some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [Color(red: 0.77,green: 0.30,blue: 0.34),Color(red: 0.29,green: 0.15,blue: 0.26),store.palette.bg], startPoint: .top, endPoint: .bottom)
            Path { p in
                p.move(to: CGPoint(x: 0,y: 311))
                p.addLine(to: CGPoint(x: 1400,y: -105))
                p.addLine(to: CGPoint(x: 1400,y: 425))
                p.addLine(to: CGPoint(x: 0,y: 425))
            }.fill(.black.opacity(0.19))
            Circle().fill(.white.opacity(0.22)).frame(width: 151,height: 151)
                .frame(maxWidth: .infinity,maxHeight: .infinity,alignment: .topTrailing).padding(32).padding(.top,43)
            if let url = URL(string: channel.logo), !channel.logo.isEmpty {
                AsyncImage(url: url) { image in image.resizable().scaledToFit() } placeholder: { Color.clear }
                    .frame(height: 130).frame(maxWidth: .infinity,maxHeight: .infinity,alignment: .topTrailing).padding(42).padding(.top,43)
            }
            VStack(alignment: .leading,spacing: 12) {
                featuredProgramme(channel)
                HStack(spacing: 10) {
                    Button { store.openChannel(channel) } label: {
                        Label(store.t("watchNow"),systemImage: "play.fill").font(Onest.headline)
                            .padding(.horizontal,22).frame(height: 46).background(spectrum,in: Capsule())
                    }.accessibilityIdentifier("home-banner")
                    Button { store.toggleFavorite(channel) } label: {
                        Image(systemName: channel.favorite ? "heart.fill" : "heart").frame(width: 46,height: 46).glass(24)
                    }.accessibilityLabel(store.t("favorites")).accessibilityIdentifier("home-favorite").accessibilityAddTraits(channel.favorite ? .isSelected : [])
                    HStack(spacing: 5) {
                        ForEach(channels.indices,id: \.self) { i in
                            Capsule().fill(i == selected ? Color.cyan : Color.white.opacity(0.38))
                                .frame(width: i == selected ? 18 : 5,height: 5)
                        }
                    }.accessibilityHidden(true)
                }.buttonStyle(.plain)
            }.foregroundStyle(.white).padding(18)
        }.clipped()
    }
}

struct GlassChip: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Onest.captionB).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal,12).frame(minHeight: 40).glass(21)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Аватар профиля: цвет и значок те же, что на Android.
struct ProfileAvatar: View {
    static let pairs: [(Int, Int)] = [(0x2EE6D0, 0x0B6E8F), (0x5AA9FF, 0x2446C8), (0xD38BFF, 0x6A2BD9), (0xFF9A76, 0xD63A5E), (0xFFD166, 0xE07A1F), (0x7BE88E, 0x1B8A5A)]
    static let glyphs: [String?] = [nil, "bolt.fill", "star.fill", "heart.fill", "face.smiling", "soccerball", "moon.fill", "film", "tv", "music.note"]
    let profile: Profile?
    var size: CGFloat = 40
    var color: Int? = nil
    var letter: String? = nil

    private static func paint(_ hex: Int) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    var body: some View {
        let code = profile?.guest == true ? 104 : (color ?? profile?.color ?? 0)
        let pair = Self.pairs.indices.contains(code % 100) ? Self.pairs[code % 100] : Self.pairs[0]
        let glyph = Self.glyphs.indices.contains(code / 100) ? Self.glyphs[code / 100] : nil
        ZStack {
            Circle().fill(LinearGradient(colors: [Self.paint(pair.0), Self.paint(pair.1)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().fill(RadialGradient(colors: [.white.opacity(0.5), .clear], center: UnitPoint(x: 0.32, y: 0.18), startRadius: 0, endRadius: size * 0.5))
            if let glyph { Image(systemName: glyph).font(.system(size: size * 0.44)) }
            else { Text(String((letter ?? profile?.name ?? "S").trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()).font(.custom("Onest-Bold", fixedSize: size * 0.42)) }
        }
        .foregroundStyle(.white).frame(width: size, height: size)
        .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 1))
        .accessibilityHidden(true)
    }
}

/// Шесть цветов оформления.
struct ThemeSwatches: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 12) {
            ForEach(["neon", "globus", "ruby", "violet", "ocean", "gold"], id: \.self) { name in swatch(name) }
        }
    }

    private func swatch(_ name: String) -> some View {
        let color = Theme.palette(name: name, dark: true).accent
        let paint = name == "neon" ? spectrum : LinearGradient(colors: [color.opacity(0.55), color], startPoint: .leading, endPoint: .trailing)
        let active = store.theme == name
        return Button { store.theme = name; store.persistSettings() } label: {
            VStack(spacing: 6) {
                Capsule().fill(paint).frame(height: 27)
                    .overlay { if active { Image(systemName: "checkmark").font(Onest.captionB).foregroundStyle(.white) } }
                Text(store.t(name)).font(Onest.captionB).foregroundStyle(store.palette.text)
            }.padding(7).background(active ? Color.white.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain).accessibilityIdentifier("theme-" + name)
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}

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
                Text("PLAYER").font(.caption.bold()).tracking(9)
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
            store.shell = name
            store.persistSettings()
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
                HStack(spacing: 5) { if store.shell == name { Circle().fill(.cyan).frame(width: 8,height: 8) }; Text(store.t(name)).font(.caption.bold()) }
            }
            .padding(8).frame(maxWidth: 148).glass().shadow(color: store.shell == name ? .cyan.opacity(0.42) : .clear, radius: 10)
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(store.shell == name ? Color.cyan : Color.clear, lineWidth: 2))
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
            Text(String(channel.name.prefix(2)).uppercased()).font(.caption2.bold())
        }
        .frame(width: 44, height: 44)
        .background(.cyan.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
    }
}

struct SectionHeader: View {
    @EnvironmentObject var store: AppStore
    let name: String
    var body: some View {
        HStack(spacing: 9) {
            if name != "home" { Text(store.t(name)).font(.title.bold()).lineLimit(1).minimumScaleFactor(0.65) }
            Spacer()
            NavigationLink { SourcesView() } label: { Image(systemName: "plus.square.on.square").frame(width: 40,height: 40).glass(22) }
                .accessibilityLabel(store.t("sources")).accessibilityIdentifier("add-" + name)
            NavigationLink { SearchView() } label: { Image(systemName: "magnifyingglass").frame(width: 40,height: 40).glass(22) }
                .accessibilityLabel(store.t("search")).accessibilityIdentifier("search-" + name)
            Button { store.showSettings = true } label: {
                Text(String(store.currentProfile?.name.prefix(1) ?? "S")).bold().foregroundStyle(.white)
                    .frame(width: 40,height: 40).background(Color.teal.gradient, in: Circle())
            }.accessibilityLabel(store.t("settings")).accessibilityIdentifier(name == "live" ? "open-live-settings" : name + "-settings")
        }.foregroundStyle(store.palette.text)
    }
}

struct ProgrammeSummary: View {
    @EnvironmentObject var store: AppStore
    let channel: ChannelItem
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            if let p = store.currentProgramme(channel.id) {
                Text(p.title).font(.caption).lineLimit(1).foregroundStyle(store.palette.secondary)
                ProgressView(value: min(1,max(0,(context.date.timeIntervalSince1970 - p.start) / max(1,p.stop - p.start))))
                    .tint(.cyan).accessibilityLabel(p.title)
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
                if store.canPreview(channel) {
                    PlayerLayerSurface(player: store.previewPlayer, fill: false) { _ in }
                        .allowsHitTesting(false)
                        .task(id: channel.id) { store.startPreview(channel) }
                        .onDisappear { store.pausePreview() }
                }
                LinearGradient(colors: [.black.opacity(0.52), .clear, .black.opacity(0.82)], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading) {
                    Text("● " + store.t("onAir").uppercased()).font(.caption2.bold()).foregroundStyle(.red)
                    Spacer()
                    HStack {
                        StationIcon(channel: channel)
                        Text(channel.name).font(.callout.bold())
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
                Text(String(label.prefix(2))).font(.title2.bold()).foregroundStyle(.white)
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
                Text(store.groupName(channel.group)).foregroundStyle(.mint).font(.caption.bold())
                Text(show?.title ?? channel.name).font(.system(.largeTitle, design: .rounded).weight(.heavy))
                    .lineLimit(2).minimumScaleFactor(0.8)
                if let show {
                    HStack {
                        Text(channel.name).lineLimit(1)
                        Text(Date(timeIntervalSince1970: show.start),style: .time)
                        Text("–")
                        Text(Date(timeIntervalSince1970: show.stop),style: .time)
                    }.font(.caption.bold()).foregroundStyle(.white.opacity(0.78))
                    if !show.detail.isEmpty {
                        Text(show.detail).font(.subheadline).lineLimit(3).foregroundStyle(.white.opacity(0.9))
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
                        Label(store.t("watchNow"),systemImage: "play.fill").font(.headline)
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
        configuration.label.font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal,12).frame(minHeight: 40).glass(21)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

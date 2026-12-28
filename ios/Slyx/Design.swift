// Copyright (C) 2026 YAi. All rights reserved.
import SwiftUI
import AVKit

let spectrum = LinearGradient(colors: [Color(red: 0.1, green: 0.84, blue: 0.94), Color(red: 0.17, green: 0.47, blue: 1), Color(red: 0.47, green: 0.19, blue: 0.94)], startPoint: .topLeading, endPoint: .bottomTrailing)

struct CanvasBackground: View {
    @EnvironmentObject var store: AppStore
    var body: some View {
        ZStack {
            store.palette.bg
            RadialGradient(colors: [Color(red: 0.32, green: 0.20, blue: 0.76).opacity(0.61), .clear], center: .topTrailing, startRadius: 10, endRadius: 470)
            RadialGradient(colors: [.cyan.opacity(0.33), .clear], center: .bottomLeading, startRadius: 0, endRadius: 320)
            RadialGradient(colors: [.pink.opacity(0.22), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 300)
        }.ignoresSafeArea()
    }
}

extension View {
    func glass(_ radius: CGFloat = 18) -> some View {
        background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: radius))
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(.white.opacity(0.20)))
            .shadow(color: .black.opacity(0.16), radius: 5, y: 3)
    }
}

struct Brand: View {
    var body: some View {
        HStack(spacing: 10) {
            if let path = Bundle.main.path(forResource: "slyx-icon-192", ofType: "png"),
               let image = UIImage(contentsOfFile: path) {
                Image(uiImage: image).resizable().frame(width: 84,height: 84).clipShape(RoundedRectangle(cornerRadius: 22))
            }
            VStack(spacing: 0) {
                Text("SlyX").font(.system(size: 48,weight: .heavy,design: .rounded)).italic().tracking(2)
                Text("PLAYER").font(.caption.bold()).tracking(7)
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
                Text(store.t(name)).font(.caption.bold())
            }
            .padding(8).frame(maxWidth: 148).glass()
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
            Text(store.t(name)).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.65)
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
    var body: some View {
        Button { store.openChannel(channel) } label: {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [.black, .teal.opacity(0.26), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                if store.canPreview(channel) {
                    PlayerLayerSurface(player: store.previewPlayer, fill: false) { _ in }
                        .allowsHitTesting(false)
                        .task(id: channel.id) { store.startPreview(channel) }
                        .onDisappear { store.pausePreview() }
                }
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
    let channel: ChannelItem
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [Color(red: 0.72,green: 0.29,blue: 0.35),store.palette.bg], startPoint: .top, endPoint: .bottom)
            Circle().fill(.orange.opacity(0.32)).frame(width: 134,height: 134)
                .frame(maxWidth: .infinity,maxHeight: .infinity,alignment: .topTrailing).padding(25)
            if let url = URL(string: channel.logo), !channel.logo.isEmpty {
                AsyncImage(url: url) { image in image.resizable().scaledToFit() } placeholder: { Color.clear }
                    .frame(height: 130).frame(maxWidth: .infinity,maxHeight: .infinity,alignment: .topTrailing).padding()
            }
            VStack(alignment: .leading,spacing: 12) {
                Text(store.groupName(channel.group)).foregroundStyle(.mint).font(.caption.bold())
                Text(channel.name).font(.largeTitle.bold()).lineLimit(2)
                ProgrammeSummary(channel: channel)
                Label(store.t("watchNow"),systemImage: "play.fill").font(.headline)
                    .padding(.horizontal,24).padding(.vertical,13).background(spectrum,in: Capsule())
            }.foregroundStyle(.white).padding(18)
        }.frame(height: 340).clipShape(RoundedRectangle(cornerRadius: 22))
    }
}

struct GlassChip: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal,12).frame(minHeight: 40).glass(21)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

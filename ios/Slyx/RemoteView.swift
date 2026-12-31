// Copyright (C) 2026 YAi. All rights reserved.
import SwiftUI

struct RemoteView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var remote = TVRemote()
    @State private var code = ""
    @State private var input = ""
    private let controls = [(4,"arrow.uturn.left","prev"),(3,"house.fill","home"),(82,"line.3.horizontal","menu"),
                            (25,"speaker.minus.fill","volDown"),(26,"power","power"),(24,"speaker.plus.fill","volUp"),
                            (167,"minus.rectangle","previousChannel"),(85,"playpause.fill","play"),(166,"plus.rectangle","nextChannel")]

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if remote.phase == .ready {
                    Text(remote.host).font(Onest.headline).privacySensitive()
                    pad
                    HStack {
                        TextField(store.t("textInput"), text: $input).padding(13).glass(15)
                        Button { remote.type(input); input = "" } label: { Image(systemName: "paperplane.fill") }
                            .accessibilityLabel(store.t("send")).disabled(input.isEmpty)
                    }
                } else if remote.phase == .enterCode {
                    SecureField(store.t("tvCode"), text: $code)
                        .textInputAutocapitalization(.characters).padding(13).glass(15)
                    Button(store.t("check")) { remote.confirm(code); code = "" }.disabled(code.count != 6)
                } else if remote.phase == .connecting {
                    ProgressView()
                } else {
                    Text(store.t("networkHint")).foregroundStyle(store.palette.secondary)
                    Button { remote.search() } label: { Label(store.t("search"), systemImage: "wifi").padding(.horizontal, 20).frame(minHeight: 44).glass(22).foregroundStyle(store.palette.text) }
                        .accessibilityIdentifier("remote-discover")
                    ForEach(remote.devices.keys.sorted(), id: \.self) { name in
                        Button(name) { remote.host = remote.devices[name] ?? ""; remote.connect() }
                    }
                    TextField(store.t("deviceAddress"), text: $remote.host)
                        .padding(13).glass(15).autocorrectionDisabled().textInputAutocapitalization(.never)
                        .accessibilityIdentifier("remote-host")
                    Button(store.t("connect")) { remote.connect() }.buttonStyle(.borderedProminent)
                        .disabled(remote.host.isEmpty).accessibilityIdentifier("remote-connect")
                    if remote.phase == .failed {
                        Text(store.t("remoteFail")).foregroundStyle(.orange)
                        Button(store.t("repair")) { remote.connect(force: true) }
                    }
                }
                if remote.phase != .idle && remote.phase != .failed {
                    Button(store.t("disconnect")) { remote.disconnect(); code = ""; input = "" }
                }
            }.frame(maxWidth: 420).padding().frame(maxWidth: .infinity)
        }
        .background(CanvasBackground())
        .navigationTitle(store.t("remote"))
        .onDisappear { remote.stop() }
    }

    private var pad: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(store.palette.card)
                VStack {
                    key(19,"chevron.up","up")
                    HStack {
                        key(21,"chevron.left","left")
                        Button("OK") { remote.key(23) }.font(Onest.title2B).frame(width: 80,height: 80)
                            .background(store.palette.live, in: Circle()).foregroundStyle(.black)
                        key(22,"chevron.right","right")
                    }
                    key(20,"chevron.down","down")
                }
            }.frame(width: 204,height: 204)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                ForEach(controls.indices, id: \.self) { i in
                    let entry = controls[i]
                    key(entry.0,entry.1,entry.2).frame(maxWidth: .infinity, minHeight: 64)
                        .background(store.palette.card, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    private func key(_ n: Int, _ icon: String, _ label: String) -> some View {
        Button { remote.key(n) } label: {
            Image(systemName: icon).font(Onest.title2).frame(width: 48, height: 48).foregroundStyle(store.palette.text)
        }.accessibilityLabel(store.t(label)).accessibilityIdentifier("remote-\(n)").hoverEffect()
    }
}

// Copyright (C) 2026 YAi. All rights reserved.
import SwiftUI
import UserNotifications

struct StationSchedule: View {
    @EnvironmentObject var store: AppStore
    let channel: ChannelItem
    var playPreview: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var archive = false
    @State private var reminders = Set<String>()
    @State private var notice = false

    var body: some View {
        let now = Date().timeIntervalSince1970
        let entries = (store.guideIndex[channel.id] ?? []).filter { !archive || $0.stop < now }.sorted { $0.start < $1.start }
        VStack {
            if store.shell == "vizo", let playPreview { OnAirPreview(channel: channel, playPreview: playPreview) }
            Picker(store.t("guide"), selection: $archive) {
                Text(store.t(store.shell == "vizo" ? "live" : "guide")).tag(false)
                if channel.catchup { Text(store.t("archive")).tag(true) }
            }.pickerStyle(.segmented).padding(.horizontal).accessibilityIdentifier("station-mode")
            if entries.isEmpty { Text(store.t("empty")).padding() }
            ScrollViewReader { proxy in
                List(entries) { event in
                    HStack {
                        Button {
                            dismiss()
                            Task {
                                try? await Task.sleep(nanoseconds: 420_000_000)
                                store.openChannel(channel, programme: event.stop <= now ? event : nil)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(event.title).font(.headline)
                                Text(Date(timeIntervalSince1970: event.start).formatted(date: .abbreviated, time: .shortened) + " – " + Date(timeIntervalSince1970: event.stop).formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(store.palette.secondary)
                                if !event.detail.isEmpty { Text(event.detail).font(.caption).lineLimit(4) }
                            }
                        }.buttonStyle(.plain).disabled(event.start > now || (event.stop <= now && !channel.catchup))
                        Spacer()
                        if event.start > now {
                            Button { schedule(event) } label: {
                                Image(systemName: reminders.contains(event.id) ? "bell.fill" : "bell")
                            }.buttonStyle(.borderless).accessibilityLabel(store.t("remind"))
                        }
                    }.id(event.id)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }.listStyle(.plain).scrollContentBackground(.hidden)
                    .onAppear { if let current = store.currentProgramme(channel.id) { proxy.scrollTo(current.id, anchor: .center) } }
            }
        }
        .background { if store.shell == "vizo" { store.palette.bg.ignoresSafeArea() } else { CanvasBackground() } }
        .navigationTitle(channel.name).navigationBarTitleDisplayMode(.inline)
        .toolbar { Button(store.t("cancel")) { dismiss() }.accessibilityIdentifier("schedule-close") }
        .alert(store.t("remind"), isPresented: $notice) { Button("OK") {} } message: { Text(store.t("notificationError")) }
        .task {
            let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
            reminders = Set(requests.map(\.identifier))
        }
    }

    private func schedule(_ event: ProgrammeItem) {
        let center = UNUserNotificationCenter.current()
        if reminders.remove(event.id) != nil {
            center.removePendingNotificationRequests(withIdentifiers: [event.id])
            return
        }
        Task {
            do {
                guard try await center.requestAuthorization(options: [.alert, .sound]) else { notice = true; return }
                let message = UNMutableNotificationContent()
                message.title = channel.name
                message.body = event.title
                message.sound = .default
                let seconds = event.start - Date().timeIntervalSince1970
                guard seconds > 1 else { return }
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
                try await center.add(UNNotificationRequest(identifier: event.id, content: message, trigger: trigger))
                reminders.insert(event.id)
            } catch { notice = true }
        }
    }
}

struct CoverageView: View {
    @EnvironmentObject var store: AppStore
    @State private var missing: [ChannelItem] = []
    @State private var count = 0
    @State private var total = 0
    @State private var editing: SourceRecord?
    @State private var query = ""

    var body: some View {
        List {
            Text(store.t("events") + " · " + String(count))
            Section(store.t("guideGaps") + " · " + String(missing.count) + "/" + String(total)) {
                ForEach(missing.filter { query.isEmpty || $0.name.matchesQuery(query) }) { item in
                    VStack(alignment: .leading) {
                        NavigationLink(item.name) { StationSchedule(channel: item) }
                        if let source = store.sourcesForCurrent().first(where: { item.id.hasPrefix($0.id + "|") }) {
                            Button(store.t("guideSuggestions")) { editing = source }.buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
        .searchable(text: $query)
        .navigationTitle(store.t("guideCoverage"))
        .sheet(item: $editing, onDismiss: { store.clearVerification() }) { source in SourceEditor(source: source) { editing = nil } }
        .task(id: store.loading) {
            guard !store.loading else { return }
            let channels = store.visibleChannels()
            let index = store.guideIndex
            let summary = await Task.detached {
                let now = Date().timeIntervalSince1970
                let gaps = channels.filter { ch in
                    !(index[ch.id] ?? []).contains { $0.start <= now && now < $0.stop }
                }
                return (gaps, channels.reduce(0) { $0 + (index[$1.id]?.count ?? 0) })
            }.value
            missing = summary.0
            count = summary.1
            total = channels.count
        }
    }
}

struct WeekPlan: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.locale) private var locale
    @State private var date = Date()
    @State private var day = Calendar.current.component(.weekday,from: Date()) - 1
    private var names: [String] {
        var calendar = Calendar.current
        calendar.locale = locale
        return calendar.weekdaySymbols
    }

    var body: some View {
        let calendar = Calendar.current
        let key = day * 1440 + calendar.component(.hour,from: date) * 60 + calendar.component(.minute,from: date)
        List {
            Picker(store.t("guideWeek"),selection: $day) {
                ForEach(0..<7,id: \.self) { i in Text(names[i]).tag(i) }
            }
            DatePicker(store.t("guideNewTime"),selection: $date,displayedComponents: .hourAndMinute)
            Button(store.t("add")) { store.weekSlots.append(key); store.weekSlots.sort() }
                .disabled(store.weekSlots.contains(key))
            ForEach(store.weekSlots,id: \.self) { slot in
                HStack {
                    Text(names[slot / 1440])
                    Spacer()
                    Text(String(format: "%02d:%02d",(slot % 1440) / 60,slot % 60)).monospacedDigit()
                }
            }.onDelete { store.weekSlots.remove(atOffsets: $0) }
            Text(store.t("refreshForeground")).font(.footnote)
        }.navigationTitle(store.t("guideWeek"))
    }
}

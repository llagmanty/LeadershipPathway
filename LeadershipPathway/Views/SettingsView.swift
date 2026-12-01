import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: ProgressStore
    @EnvironmentObject private var group: GroupStore
    @EnvironmentObject private var sync: ProgressSync

    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.light
    @AppStorage(MemoryVersion.storageKey) private var memoryVersion = MemoryVersion.esv
    @AppStorage("reminderEnabled") private var reminderEnabled = false
    @AppStorage(ProgressSync.enabledKey) private var iCloudSync = true
    @AppStorage("reminderTime") private var reminderTime = SettingsView.defaultReminderTime
    @State private var confirmingReset = false
    @State private var notificationsDenied = false
    @AppStorage(FollowAlong.enabledKey) private var followAlong = false
    @State private var speechDenied = false

    /// "iPhone" or "iPad", so the wording fits the device it's on.
    private let device = UIDevice.current.model

    private static var defaultReminderTime: Double {
        let date = Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: Date()) ?? Date()
        return date.timeIntervalSinceReferenceDate
    }

    private var reminderDate: Binding<Date> {
        Binding(
            get: { Date(timeIntervalSinceReferenceDate: reminderTime) },
            set: { reminderTime = $0.timeIntervalSinceReferenceDate }
        )
    }

    private var memoryVersionConnected: Bool {
        switch memoryVersion {
        case .esv: ESVService.shared.hasKey
        case .nbla: APIBibleService.shared.hasKey
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        if let week = Course.bundled.currentWeek() {
                            LabeledContent("This week", value: "Week \(week.week), due \(week.dueDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))")
                        }
                        ScheduleBadge(status: store.scheduleStatus)
                    } header: {
                        Text("Schedule")
                    } footer: {
                        Text("Each week's readings are due on its Wednesday, following the \(Course.bundled.church) Leadership Group plan. Weeks with a Christmas break are already allowed for.")
                    }

                    Section {
                        Toggle("Daily reminder", isOn: $reminderEnabled)
                        if reminderEnabled {
                            DatePicker("Time", selection: reminderDate, displayedComponents: .hourAndMinute)
                        }
                    } header: {
                        Text("Reminders")
                    } footer: {
                        if notificationsDenied {
                            Text("Notifications are turned off for this app. Enable them in the Settings app to receive reminders.")
                                .foregroundStyle(M3.error)
                        }
                    }

                    Section {
                        Toggle(isOn: $iCloudSync) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("iCloud sync")
                                if iCloudSync {
                                    Text(sync.statusText)
                                        .font(.footnote)
                                        .foregroundStyle(M3.onSurfaceVariant)
                                }
                            }
                        }
                    } header: {
                        Text("Your progress")
                    } footer: {
                        Text(sync.statusDetail ?? "Readings, notes and memory work are saved to your iCloud account, so they carry over to a new iPhone or iPad signed in with the same Apple Account.")
                    }

                    Section {
                        Button("Reset all progress", role: .destructive) {
                            confirmingReset = true
                        }
                    } footer: {
                        Text("Clears every checked passage, note and memory score, on all your devices.")
                    }

                    Section {
                        Picker("Appearance", selection: $appearance) {
                            ForEach(AppAppearance.allCases) { option in
                                Text(option.title).tag(option)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    } header: {
                        Text("Appearance")
                    } footer: {
                        Text(appearance == .system
                             ? "Follows your \(device)'s light or dark setting."
                             : "Always \(appearance.title.lowercased()), whatever your \(device) is set to.")
                    }

                    Section {
                        Picker("Bible version", selection: $memoryVersion) {
                            ForEach(MemoryVersion.allCases) { version in
                                Text(version.abbreviation).tag(version)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        LabeledContent(memoryVersion.name,
                                       value: memoryVersionConnected ? "Connected" : "No API key")
                    } header: {
                        Text("Memory work")
                    } footer: {
                        Text(memoryVersion == .esv
                             ? "Memory verses in the ESV, with Crossway's audio recording. Daily readings are always in the ESV."
                             : "Memory verses in the Nueva Biblia de las Américas, from API.Bible, read aloud by your \(device)'s Spanish voice. Daily readings stay in the ESV.")
                    }

                    Section {
                        Toggle("Highlight words as they're read", isOn: $followAlong)
                    } header: {
                        Text("Listening")
                    } footer: {
                        if speechDenied {
                            Text("Speech Recognition is turned off for this app. Allow it in the Settings app to follow along.")
                                .foregroundStyle(M3.error)
                        } else {
                            Text("While the ESV audio plays, each word lights up and the text scrolls along with it. Speech recognition on your \(device) matches the recording to the text; the audio never leaves your device.")
                        }
                    }

                    Section {
                        LabeledContent("Course", value: Course.bundled.church)
                        if let first = Course.bundled.weeks.first, let last = Course.bundled.weeks.last {
                            LabeledContent("Dates", value: "\(first.dueDate.formatted(date: .abbreviated, time: .omitted)) – \(last.dueDate.formatted(date: .abbreviated, time: .omitted))")
                        }
                        LabeledContent("Meetings", value: Course.bundled.meetingTime)
                        LabeledContent("ESV verse text", value: ESVService.shared.hasKey ? "Connected" : "No API key")
                    } header: {
                        Text("Reading & memory plan")
                    } footer: {
                        Text("Bible links open the ESV in the Bible app. " + ESVService.copyrightNotice)
                    }

                    Section("About") {
                        LabeledContent("Plan", value: store.plan.subtitle)
                        LabeledContent("Weeks", value: "\(store.plan.weeks.count)")
                        LabeledContent("Reading days", value: "\(store.totalDays)")
                        LabeledContent("Passages", value: "\(store.plan.totalPassages)")
                    }
                }
                .m3Rows()
            }
            .m3ListBackground()
            .readableWidth()
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog("Reset all progress?", isPresented: $confirmingReset, titleVisibility: .visible) {
                Button("Reset", role: .destructive) { store.resetProgress() }
            } message: {
                Text("This clears your progress on every device signed in to your iCloud account, and can't be undone.")
            }
            .onChange(of: reminderEnabled) { _, _ in updateReminder() }
            .onChange(of: followAlong) { _, on in
                guard on else { return }
                Task {
                    let allowed = await FollowAlong.requestPermission()
                    speechDenied = !allowed
                    if !allowed { followAlong = false }
                }
            }
            .onChange(of: iCloudSync) { _, _ in Task { await sync.sync() } }
            .onChange(of: reminderTime) { _, _ in updateReminder() }
            .onChange(of: store.nextDay?.id) { _, _ in
                if reminderEnabled { updateReminder() }
            }
        }
    }

    @MainActor
    private func updateReminder() {
        guard reminderEnabled else {
            ReminderScheduler.cancel()
            return
        }
        Task {
            let granted = await ReminderScheduler.requestAuthorization()
            notificationsDenied = !granted
            if granted {
                let next = store.nextDay.map { "\($0.title) — \($0.reading)" }
                ReminderScheduler.schedule(at: reminderDate.wrappedValue, nextReading: next)
            } else {
                reminderEnabled = false
            }
        }
    }
}

#Preview {
    let store = ProgressStore.preview
    SettingsView()
        .environmentObject(store)
        .environmentObject(GroupStore.shared)
        .environmentObject(ProgressSync(store: store))
}

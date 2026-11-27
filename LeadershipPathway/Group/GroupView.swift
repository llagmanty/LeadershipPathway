import SwiftUI

/// The Group tab: start a group, or see how the men in your group are doing.
struct GroupView: View {
    @EnvironmentObject private var store: ProgressStore
    @EnvironmentObject private var group: GroupStore

    @State private var creating = false
    @State private var editingPrompt = false
    @State private var nudging: GroupMember?
    @State private var confirmingLeave = false

    var body: some View {
        NavigationStack {
            Group {
                if group.isInGroup {
                    groupList
                } else {
                    intro
                }
            }
            .navigationTitle(group.group?.name ?? "Group")
            .sheet(isPresented: $creating) { CreateGroupSheet() }
            .sheet(isPresented: $editingPrompt) { PromptEditor(week: currentWeek) }
            .sheet(item: $nudging) { member in NudgeSheet(member: member) }
        }
    }

    // MARK: - No group yet

    private var intro: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "person.3.sequence.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(Color.accentColor)
                    .padding(.top, 32)
                Text("Read together")
                    .font(.title2.bold())
                Text("Start a group for the men you're reading with. Everyone sees who has read today and how far each man has got, and you can share reflections for your meetings.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Button {
                    creating = true
                } label: {
                    Label("Start a group", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                VStack(alignment: .leading, spacing: 8) {
                    Label("Joining a group?", systemImage: "link")
                        .font(.headline)
                    Text("Open the invite link your group leader sent you. It brings you straight into the group.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .card()

                if let message = group.errorMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - In a group

    private var currentWeek: Int {
        group.groupWeek(totalWeeks: store.plan.weeks.count) ?? store.nextDay?.week ?? 1
    }

    private var groupList: some View {
        List {
            if let message = group.errorMessage {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
            }

            ForEach(group.nudgesForMe) { nudge in
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("\(nudge.fromName) sent you a nudge", systemImage: "hand.wave.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                        Text(nudge.message)
                        Button("Dismiss") { Task { await group.dismiss(nudge) } }
                            .font(.subheadline)
                    }
                }
            }

            promptSection
            membersSection
            reflectionsSection
            aboutSection
        }
        .refreshable { await group.refresh() }
        .overlay {
            if group.isRefreshing && group.group == nil { ProgressView() }
        }
        .toolbar {
            if let url = group.shareURL {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: url,
                              subject: Text("Join our reading group"),
                              message: Text("Join \(group.group?.name ?? "our group") on Leadership Pathway: ")) {
                        Label("Invite", systemImage: "person.badge.plus")
                    }
                }
            }
        }
        .confirmationDialog(group.isLeader ? "Delete this group?" : "Leave this group?",
                            isPresented: $confirmingLeave, titleVisibility: .visible) {
            Button(group.isLeader ? "Delete group" : "Leave group", role: .destructive) {
                Task { await group.leaveGroup() }
            }
        } message: {
            Text(group.isLeader
                 ? "The group is removed for every member. Each man keeps his own reading progress."
                 : "Your progress stays on your phone, and your shared reflections are removed from the group.")
        }
    }

    private var promptSection: some View {
        Section {
            if let prompt = group.prompts[currentWeek] {
                Text(prompt.text)
                    .font(.body)
            } else {
                Text(group.isLeader ? "Add a question for this week's meeting." : "No question for this week yet.")
                    .foregroundStyle(.secondary)
            }
            if group.isLeader {
                Button(group.prompts[currentWeek] == nil ? "Add question" : "Edit question") { editingPrompt = true }
            }
        } header: {
            Text("Week \(currentWeek) discussion")
        }
    }

    private var membersSection: some View {
        Section {
            ForEach(group.members) { member in
                MemberRow(member: member, isMe: member.id == group.myID,
                          isLeader: member.id == group.group?.leaderID,
                          status: group.status(of: member, totalDays: store.totalDays),
                          totalDays: store.totalDays)
                    .swipeActions(edge: .trailing) {
                        if group.isLeader, member.id != group.myID {
                            Button { nudging = member } label: { Label("Nudge", systemImage: "hand.wave.fill") }
                                .tint(.orange)
                        }
                    }
                    .contextMenu {
                        if group.isLeader, member.id != group.myID {
                            Button { nudging = member } label: { Label("Nudge \(member.name)", systemImage: "hand.wave.fill") }
                        }
                    }
            }
        } header: {
            Text("Members (\(group.members.count))")
        } footer: {
            if group.isLeader, group.members.count > 1 {
                Text("Swipe left on a man to send him a nudge.")
            } else if group.members.count <= 1 {
                Text("Tap Invite to send the group link to the men you're reading with.")
            }
        }
    }

    private var reflectionsSection: some View {
        Section {
            if group.reflections.isEmpty {
                Text("When a man shares a reflection from a reading day, it shows up here.")
                    .foregroundStyle(.secondary)
            }
            ForEach(group.reflections.prefix(30)) { reflection in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(reflection.authorName).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(dayTitle(reflection.dayKey)).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(reflection.text)
                        .font(.subheadline)
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text("Shared reflections")
        }
    }

    private var aboutSection: some View {
        Section {
            if group.isLeader {
                DatePicker("Group start date", selection: Binding(
                    get: { group.group?.startDate ?? Date() },
                    set: { date in Task { await group.setStartDate(date) } }
                ), displayedComponents: .date)
            } else if let start = group.group?.startDate {
                LabeledContent("Group start date", value: start.formatted(date: .abbreviated, time: .omitted))
            }
            if let leader = group.group?.leaderName, !leader.isEmpty {
                LabeledContent("Leader", value: leader)
            }
            Button(group.isLeader ? "Delete group" : "Leave group", role: .destructive) { confirmingLeave = true }
        } header: {
            Text("Group")
        } footer: {
            Text("Everyone's on-track status follows the group start date: 5 reading days a week.")
        }
    }

    private func dayTitle(_ key: String) -> String {
        store.plan.allDays.first { $0.id.key == key }?.title ?? key
    }
}

/// One man's line in the members list.
struct MemberRow: View {
    let member: GroupMember
    let isMe: Bool
    let isLeader: Bool
    let status: ScheduleStatus
    let totalDays: Int

    private var readToday: Bool {
        member.lastReadAt.map { Calendar.current.isDateInToday($0) } ?? false
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(readToday ? Color.green.opacity(0.18) : Color(.tertiarySystemFill))
                Image(systemName: readToday ? "checkmark" : "book.closed")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(readToday ? Color.green : Color.secondary)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(member.name).font(.body.weight(.semibold))
                    if isMe { Text("You").font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color(.tertiarySystemFill), in: Capsule()) }
                    if isLeader { Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow)
                        .accessibilityLabel("Leader") }
                }
                Text(lastReadText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ScheduleBadge(status: status)
                    .font(.caption)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(member.completedDays)/\(totalDays)")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                if member.currentStreak > 0 {
                    Label("\(member.currentStreak)", systemImage: "flame.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var lastReadText: String {
        guard let last = member.lastReadAt else { return "Hasn't started yet" }
        if readToday { return "Read today" }
        if Calendar.current.isDateInYesterday(last) { return "Last read yesterday" }
        return "Last read \(last.formatted(.relative(presentation: .named)))"
    }
}

/// Starts a new group with this man as leader.
struct CreateGroupSheet: View {
    @EnvironmentObject private var store: ProgressStore
    @EnvironmentObject private var group: GroupStore
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var yourName = ""
    @State private var startDate = Date()
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Group") {
                    TextField("Group name, e.g. Tuesday Men's Group", text: $name)
                    DatePicker("Start date", selection: $startDate, displayedComponents: .date)
                }
                Section {
                    TextField("Your name", text: $yourName)
                        .textContentType(.givenName)
                } header: {
                    Text("You")
                } footer: {
                    Text("This is how the other men will see you. You'll be the group leader.")
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Start a group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if working {
                        ProgressView()
                    } else {
                        Button("Create") { create() }
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty
                                      || yourName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .onAppear { if yourName.isEmpty { yourName = group.myName } }
        }
        .interactiveDismissDisabled(working)
    }

    private func create() {
        working = true
        error = nil
        Task {
            do {
                try await group.createGroup(name: name.trimmingCharacters(in: .whitespaces),
                                            yourName: yourName.trimmingCharacters(in: .whitespaces),
                                            startDate: startDate, progress: store)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            working = false
        }
    }
}

/// Asks a man who just joined what the group should call him.
struct NameSheet: View {
    @EnvironmentObject private var store: ProgressStore
    @EnvironmentObject private var group: GroupStore
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Your name", text: $name)
                        .textContentType(.givenName)
                } footer: {
                    Text("This is how the other men in \(group.group?.name ?? "the group") will see you.")
                }
            }
            .navigationTitle("You're in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { Task { await group.setName(name, progress: store) } }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

/// The leader writes the discussion question for a week.
struct PromptEditor: View {
    @EnvironmentObject private var store: ProgressStore
    @EnvironmentObject private var group: GroupStore
    @Environment(\.dismiss) private var dismiss
    let week: Int
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What should the men think about before you meet?", text: $text, axis: .vertical)
                        .lineLimit(4...10)
                } footer: {
                    if let summary = store.plan.week(week)?.summary { Text("This week: \(summary)") }
                }
            }
            .navigationTitle("Week \(week) question")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await group.setPrompt(text, week: week); dismiss() }
                    }
                }
            }
            .onAppear { text = group.prompts[week]?.text ?? "" }
        }
    }
}

/// The leader sends one man a gentle reminder.
struct NudgeSheet: View {
    @EnvironmentObject private var store: ProgressStore
    @EnvironmentObject private var group: GroupStore
    @Environment(\.dismiss) private var dismiss
    let member: GroupMember
    @State private var message = ""
    @State private var sending = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Message", text: $message, axis: .vertical)
                        .lineLimit(3...8)
                } footer: {
                    Text("\(member.name) gets this as a notification the next time his phone checks in with the group.")
                }
            }
            .navigationTitle("Nudge \(member.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        sending = true
                        Task {
                            if await group.sendNudge(to: member, message: message) { dismiss() }
                            sending = false
                        }
                    }
                    .disabled(sending || message.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { message = defaultMessage }
        }
    }

    private var defaultMessage: String {
        let next = member.nextDayKey.flatMap { key in store.plan.allDays.first { $0.id.key == key } }
        if let next {
            return "Hey \(member.name), just checking in. Your next reading is \(next.title): \(next.reading). Keep going, brother."
        }
        return "Hey \(member.name), just checking in on your reading this week. Keep going, brother."
    }
}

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
                    .foregroundStyle(M3.primary)
                    .padding(.top, 32)
                Text("Read together")
                    .font(.title2.bold())
                Text("Start a group for the men you're reading with. Everyone sees who has read today and how far each man has got, and you can share reflections for your meetings.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(M3.onSurfaceVariant)
                Button {
                    creating = true
                } label: {
                    Label("Start a group", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.m3Filled)
                .controlSize(.large)

                VStack(alignment: .leading, spacing: 8) {
                    Label("Joining a group?", systemImage: "link")
                        .font(.headline)
                    Text("Open the invite link your group leader sent you. It brings you straight into the group.")
                        .font(.subheadline)
                        .foregroundStyle(M3.onSurfaceVariant)
                }
                .card()

                if let message = group.errorMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(M3.error)
                        .multilineTextAlignment(.center)
                }
            }
            .padding()
        }
        .background(M3.surface)
        .tabBarEdgeBlur()
        .readableWidth(560)
    }

    // MARK: - In a group

    private var currentWeek: Int {
        group.courseWeek ?? store.nextDay?.week ?? 1
    }

    private var groupList: some View {
        List {
            Group {
                if let message = group.errorMessage {
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(M3.streak.color)
                    }
                }

                ForEach(group.nudgesForMe) { nudge in
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("\(nudge.fromName) sent you a nudge", systemImage: "hand.wave.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(M3.primary)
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
            .m3Rows()
        }
        .m3ListBackground()
        .readableWidth()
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
                    .foregroundStyle(M3.onSurfaceVariant)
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
                          status: group.status(of: member, plan: store.plan),
                          totalDays: store.totalDays)
                    .swipeActions(edge: .trailing) {
                        if group.isLeader, member.id != group.myID {
                            Button { nudging = member } label: { Label("Nudge", systemImage: "hand.wave.fill") }
                                .tint(M3.streak.color)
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
                    .foregroundStyle(M3.onSurfaceVariant)
            }
            ForEach(group.reflections.prefix(30)) { reflection in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(reflection.authorName).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(dayTitle(reflection.dayKey)).font(.caption).foregroundStyle(M3.onSurfaceVariant)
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
            if let leader = group.group?.leaderName, !leader.isEmpty {
                LabeledContent("Leader", value: leader)
            }
            Button(group.isLeader ? "Delete group" : "Leave group", role: .destructive) { confirmingLeave = true }
        } header: {
            Text("Group")
        } footer: {
            Text("On track means each week's readings are done by its Wednesday due date, following the \(Course.bundled.church) plan.")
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
                Circle().fill(readToday ? M3.success.color.opacity(0.18) : M3.surfaceContainerHighest)
                Image(systemName: readToday ? "checkmark" : "book.closed")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(readToday ? M3.success.color : M3.onSurfaceVariant)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(member.name).font(.body.weight(.semibold))
                    if isMe { Text("You").font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(M3.surfaceContainerHighest, in: Capsule()) }
                    if isLeader { Image(systemName: "star.fill").font(.caption).foregroundStyle(M3.tertiary)
                        .accessibilityLabel("Leader") }
                }
                Text(lastReadText)
                    .font(.caption)
                    .foregroundStyle(M3.onSurfaceVariant)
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
                        .foregroundStyle(M3.streak.color)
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
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section("Group") {
                        TextField("Group name, e.g. Leadership Group", text: $name)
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
                        Section { Text(error).foregroundStyle(M3.error) }
                    }
                }
                .m3Rows()
            }
            .m3ListBackground()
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
                                            progress: store)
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
                Group {
                    Section {
                        TextField("Your name", text: $name)
                            .textContentType(.givenName)
                    } footer: {
                        Text("This is how the other men in \(group.group?.name ?? "the group") will see you.")
                    }
                }
                .m3Rows()
            }
            .m3ListBackground()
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
                Group {
                    Section {
                        TextField("What should the men think about before you meet?", text: $text, axis: .vertical)
                            .lineLimit(4...10)
                    } footer: {
                        if let summary = store.plan.week(week)?.summary { Text("This week: \(summary)") }
                    }
                }
                .m3Rows()
            }
            .m3ListBackground()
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
                Group {
                    Section {
                        TextField("Message", text: $message, axis: .vertical)
                            .lineLimit(3...8)
                    } footer: {
                        Text("\(member.name) gets this as a notification the next time his phone checks in with the group.")
                    }
                }
                .m3Rows()
            }
            .m3ListBackground()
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

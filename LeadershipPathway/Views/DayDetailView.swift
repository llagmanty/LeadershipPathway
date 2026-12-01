import SwiftUI

struct DayDetailView: View {
    @EnvironmentObject private var store: ProgressStore
    @EnvironmentObject private var group: GroupStore
    let day: ReadingDay

    @State private var noteText = ""
    @FocusState private var noteFocused: Bool
    @State private var shareSync: Task<Void, Never>?

    var body: some View {
        Form {
            Group {
                Section {
                    ForEach(day.passages.indices, id: \.self) { index in
                        PassageRow(day: day, index: index)
                    }
                } header: {
                    Text("Readings")
                } footer: {
                    if let date = store.completionDate(of: day) {
                        Text("Completed \(date.formatted(date: .abbreviated, time: .shortened))")
                    }
                }

                Section {
                    TextField("What stood out to you? How will you apply it?", text: $noteText, axis: .vertical)
                        .lineLimit(4...12)
                        .focused($noteFocused)
                    if group.isInGroup {
                        Toggle("Share with group", isOn: Binding(
                            get: { group.isShared(day.id.key) },
                            set: { share in
                                Task {
                                    if share {
                                        await group.shareReflection(dayKey: day.id.key, text: noteText)
                                    } else {
                                        await group.unshareReflection(dayKey: day.id.key)
                                    }
                                }
                            }
                        ))
                        .disabled(noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !group.isShared(day.id.key))
                    }
                } header: {
                    Text("Notes & reflections")
                } footer: {
                    if group.isInGroup {
                        Text(group.isShared(day.id.key)
                             ? "The men in your group can read this note. Edits are shared too."
                             : "Only you can see this note unless you share it.")
                    }
                }

                let others = group.reflections(for: day.id.key).filter { $0.authorID != group.myID }
                if !others.isEmpty {
                    Section("From your group") {
                        ForEach(others) { reflection in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(reflection.authorName).font(.subheadline.weight(.semibold))
                                Text(reflection.text).font(.subheadline)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                if store.completedPassageCount(day) > 0 {
                    Section {
                        Button("Mark day as unread", role: .destructive) {
                            withAnimation(.snappy) { store.setDay(day, complete: false) }
                        }
                    } footer: {
                        Text("Passages are checked off from their reading screen, once read or heard to the end.")
                    }
                }

                if let courseWeek = Course.bundled.currentWeek() {
                    MemoryWorkSection(week: courseWeek)
                }

                if let week = store.plan.week(day.week) {
                    Section("This week") {
                        Text(week.summary)
                            .foregroundStyle(M3.onSurfaceVariant)
                    }
                }
            }
            .m3Rows()
        }
        .m3ListBackground()
        .readableWidth()
        .navigationTitle(day.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { noteFocused = false }
            }
        }
        .onAppear { noteText = store.note(for: day) }
        .onChange(of: noteText) { _, newValue in
            store.setNote(newValue, for: day)
            // Keep a shared reflection up to date as the man edits it.
            guard group.isShared(day.id.key) else { return }
            shareSync?.cancel()
            shareSync = Task {
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled else { return }
                await group.shareReflection(dayKey: day.id.key, text: newValue)
            }
        }
    }
}

#Preview {
    NavigationStack {
        DayDetailView(day: ReadingPlan.bundled.allDays[0])
    }
    .environmentObject(ProgressStore.preview)
    .environmentObject(GroupStore.shared)
}

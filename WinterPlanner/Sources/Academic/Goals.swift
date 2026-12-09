import SwiftUI

struct LevelBadge: View {
  @EnvironmentObject var store: Store
  @EnvironmentObject var nav: Navigation
  @LocalState private var gain = ""
  @LocalState private var noticeID = 0
  var body: some View {
    let xp = Achievement(store.data)
    Button {
      nav.page = .goals
    } label: {
      HStack(spacing: 5) {
        Image(systemName: "leaf")
        Text("Level \(xp.level)")
        ProgressView(value: Double(xp.within), total: Double(xp.needed)).frame(width: 44)
        Text(gain.isEmpty ? "\(xp.within)/\(xp.needed) XP" : gain).monospacedDigit()
      }
    }.buttonStyle(.plain).foregroundStyle(Ink.green).help("Open goals and experience breakdown")
      .onChange(of: xp.total) { old, new in
        noticeID += 1
        gain = new > old ? "+\(new-old) XP" : ""
      }
      .task(id: noticeID) {
        guard !gain.isEmpty else { return }
        do {
          try await Task.sleep(for: .seconds(4))
          gain = ""
        } catch {}
      }
  }
}
struct GoalsView: View {
  @EnvironmentObject var store: Store
  @EnvironmentObject var nav: Navigation
  var body: some View {
    let xp = Achievement(store.data)
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack {
          sectionTitle("Goals")
          Spacer()
          addButton("Goal") { nav.sheet = .goal(Goal()) }
        }
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Text("Level \(xp.level)").font(.title2.weight(.medium))
            Spacer()
            Text("\(xp.total) XP total").monospacedDigit()
          }
          ProgressView(value: Double(xp.within), total: Double(xp.needed))
          Text("\(xp.needed-xp.within) XP to level \(xp.level+1)").foregroundStyle(.secondary)
          DisclosureGroup("Experience breakdown") {
            VStack(alignment: .leading, spacing: 5) {
              LabeledContent("Focus · 1 XP per 5 recorded minutes", value: "\(xp.focus) XP")
              LabeledContent(
                "Completed events and checklist items · 10 XP each", value: "\(xp.tasks) XP")
              LabeledContent(
                "New chapters · catalog XP per chapter for linked textbooks, 25 XP otherwise",
                value: "\(xp.chapters) XP")
              ForEach(
                store.data.projects.filter {
                  $0.kind == .study && $0.tracksChapters != false && $0.chapterXP > 0
                }
              ) { p in
                LabeledContent(
                  "    " + p.title + (p.book == nil ? " · 25 XP each" : " · locked catalog XP"),
                  value: "\(p.chapterXP) XP"
                ).font(.caption).foregroundStyle(.secondary)
              }
              LabeledContent(
                "Active textbook targets reached · 50 XP each", value: "\(xp.milestones) XP")
            }.padding(6)
          }
        }.padding(14).background(Ink.green.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
        if (store.data.goals ?? []).isEmpty {
          ContentUnavailableView(
            "Create your first goal", systemImage: "target",
            description: Text("Track hours for a project or check off specific outcomes."))
        }
        ForEach(store.data.goals ?? []) { g in
          VStack(alignment: .leading, spacing: 8) {
            HStack {
              Text(g.title).font(.headline)
              Spacer()
              Button("Edit") { nav.sheet = .goal(g) }
            }
            if let due = g.due {
              Text("Through " + due.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(
                .secondary)
            }
            TimelineView(.periodic(from: .now, by: 60)) { t in
              let p = g.progress(store.data, now: t.date)
              let pct = p.target > 0 ? min(1, p.current / p.target) : 0
              VStack(alignment: .leading) {
                ProgressView(value: pct)
                HStack {
                  Text(
                    g.metric == .focus
                      ? "\(p.current.formatted(.number.precision(.fractionLength(1)))) / \(g.hours.formatted()) h"
                      : "\(Int(p.current)) / \(Int(p.target)) items")
                  Spacer()
                  Text(pct, format: .percent.precision(.fractionLength(0)))
                }.foregroundStyle(.secondary)
              }
            }
            if g.metric == .checklist {
              ForEach(store.data.entries.filter { g.steps.contains($0.id) }) { e in
                Toggle(
                  e.title,
                  isOn: Binding(
                    get: { e.status == .completed },
                    set: { on in
                      var item = e
                      if on {
                        item.beforeCompletion = e.status
                        item.status = .completed
                      } else {
                        item.status =
                          item.beforeCompletion ?? (item.start == nil ? .unscheduled : .tentative)
                        item.beforeCompletion = nil
                      }
                      _ = store.save(item)
                    })
                ).toggleStyle(.checkbox)
              }
            }
          }.padding(14).background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).stroke(Ink.rule, lineWidth: 0.5) }
        }
      }.padding(20)
    }
  }
}
struct GoalEditor: View {
  @EnvironmentObject var store: Store
  @Environment(\.dismiss) var dismiss
  @LocalState var goal: Goal
  @LocalState private var added: [Entry] = []
  @LocalState private var draft = ""
  @LocalState private var error = ""
  @LocalState private var deleting = false
  @LocalState private var finding = false
  // A study project created from "Find textbook"; saved together with the goal.
  @LocalState private var newBook: Project?
  @LocalState private var bookNote = ""
  var body: some View {
    VStack(alignment: .leading) {
      sectionTitle("Goal details").padding(.horizontal)
      Form {
        TextField("Title", text: $goal.title)
        menu("Measure", $goal.metric)
        if goal.metric == .focus {
          TextField("Target hours", value: $goal.hours, format: .number)
          Picker("Count focus for", selection: $goal.projectID) {
            Text("All projects").tag(nil as UUID?)
            if let n = newBook { Text(n.title + " (new)").tag(Optional(n.id)) }
            ForEach(store.data.projects) { p in Text(p.title).tag(Optional(p.id)) }
          }
          HStack {
            Button("Find textbook…") { finding = true }
            Text(bookNote).font(.caption).foregroundStyle(.secondary)
          }
          DatePicker("Start counting", selection: $goal.start, displayedComponents: .date)
        } else {
          TextField("New checklist item", text: $draft)
          Button("Add item") {
            var e = Entry()
            e.title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            e.status = .unscheduled
            e.projectID = goal.projectID
            added.append(e)
            goal.steps.insert(e.id)
            draft = ""
          }.disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          ForEach(added + store.data.entries) { e in
            Toggle(
              e.title,
              isOn: Binding(
                get: { goal.steps.contains(e.id) },
                set: { v in if v { goal.steps.insert(e.id) } else { goal.steps.remove(e.id) } })
            ).toggleStyle(.checkbox)
          }
        }
        Toggle(
          "Set a target date",
          isOn: Binding(
            get: { goal.due != nil }, set: { goal.due = $0 ? max(goal.start, Date()) : nil }))
        if goal.due != nil {
          DatePicker(
            "Target date", selection: Binding(get: { goal.due ?? Date() }, set: { goal.due = $0 }),
            displayedComponents: .date)
        }
      }.formStyle(.grouped)
      if !error.isEmpty { Text(error).foregroundStyle(.red).padding(.horizontal) }
      HStack {
        if (store.data.goals ?? []).contains(where: { $0.id == goal.id }) {
          Button("Delete goal", role: .destructive) { deleting = true }
        }
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Save") {
          let ok = store.change { a in
            if goal.metric == .checklist {
              guard !goal.steps.isEmpty else {
                throw PlannerError("Add or select a checklist item.")
              }
              a.entries += added.filter { goal.steps.contains($0.id) }
            } else {
              goal.steps.removeAll()
            }
            if let n = newBook, goal.projectID == n.id, !a.projects.contains(where: { $0.id == n.id }) {
              a.projects.append(n)
            }
            var goals = a.goals ?? []
            if let i = goals.firstIndex(where: { $0.id == goal.id }) {
              goals[i] = goal
            } else {
              goals.append(goal)
            }
            a.goals = goals
          }
          if ok {
            dismiss()
          } else {
            error = store.message ?? "Save failed"
            store.message = nil
          }
        }.keyboardShortcut(.defaultAction)
      }.padding(.horizontal)
    }.padding(.vertical).frame(width: 490, height: 490)
      .sheet(isPresented: $finding) {
        TextbookPicker(catalog: Catalog.bundled) { choice in pick(choice) }
      }
      .confirmationDialog(
        "Delete this goal? Linked events and time records will be kept.", isPresented: $deleting
      ) {
        Button("Delete goal", role: .destructive) {
          if store.change({ $0.goals?.removeAll { $0.id == goal.id } }) { dismiss() }
        }
      }
  }
  // Links the goal to the study project for the chosen book, creating it if needed.
  private func pick(_ choice: TextbookChoice) -> String? {
    if let existing = store.data.projects.first(where: { $0.book?.id == choice.book.id }) {
      goal.projectID = existing.id
      newBook = nil
      bookNote = "Linked to “\(existing.title)”. Edit its chapter range in Projects."
    } else {
      var p = Project()
      do {
        try p.apply(choice, catalog: Catalog.bundled)
      } catch {
        return error.localizedDescription
      }
      newBook = p
      goal.projectID = p.id
      bookNote = "New study project · chapters \(p.baseline + 1)–\(p.target) · \(p.goalXP) XP"
    }
    if goal.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      goal.title = choice.book.title
    }
    return nil
  }
}

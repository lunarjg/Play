import SwiftUI

struct ProjectsView: View {
  @EnvironmentObject var store: Store
  @EnvironmentObject var nav: Navigation
  @LocalState var kind = ProjectKind.study
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        sectionTitle(kind == .study ? "Study tracker" : "Research tracker")
        Spacer()
        Picker("Project type", selection: $kind) {
          ForEach(ProjectKind.allCases) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).labelsHidden().frame(width: 155)
        addButton("Project") {
          var p = Project()
          p.kind = kind
          nav.sheet = .project(p)
        }
      }.padding([.horizontal, .top], 20)
      let projects = store.data.projects.filter { $0.kind == kind }
      ScrollView {
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 300), spacing: 14)], alignment: .leading,
          spacing: 14
        ) {
          ForEach(projects) { p in
            Button {
              nav.sheet = .project(p)
            } label: {
              VStack(alignment: .leading, spacing: 10) {
                HStack {
                  Image(systemName: kind == .study ? "book" : "function").foregroundStyle(Ink.green)
                  Spacer()
                  Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }
                Text(p.title).font(.system(size: 20, weight: .medium, design: .serif))
                if !p.goal.isEmpty { Text(p.goal).lineLimit(3).foregroundStyle(.secondary) }
                if kind == .study && p.tracksChapters != false {
                  ProgressView(value: p.fraction)
                  if let b = p.book {
                    Text(p.chapterName(p.currentChapter)).font(.caption).lineLimit(1)
                    Text("\(b.author)  ·  goal \(p.baseline + 1)–\(p.target)  ·  \(p.goalXP) XP")
                      .font(.caption).foregroundStyle(.secondary)
                  } else {
                    Text("Chapter \(p.currentChapter)  ·  target \(p.target)").font(.caption)
                  }
                } else if kind == .research {
                  Text(p.stage + "  ·  " + p.paper).font(.caption)
                }
                Divider()
                let logged = duration(
                  store.data.logs.filter { $0.projectID == p.id }.map(\.seconds).reduce(0, +))
                Text("\(p.weekly,format:.number) h weekly goal  ·  \(logged) logged").font(.caption)
              }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).stroke(Ink.rule, lineWidth: 0.6) }
            }.buttonStyle(.plain)
          }
        }.padding(.horizontal, 20)
        if projects.isEmpty {
          ContentUnavailableView(
            "No projects yet", systemImage: "books.vertical",
            description: Text("Create a project to connect goals, events and study time."))
        }
      }
    }
  }
}
struct ProjectEditor: View {
  @EnvironmentObject var store: Store
  @Environment(\.dismiss) var dismiss
  @LocalState var p: Project
  @LocalState var error = ""
  @LocalState private var finding = false
  @LocalState private var unlinking = false
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      sectionTitle(p.kind == .study ? "Study project" : "Research project").padding()
      Form {
        TextField("Title", text: $p.title)
        TextField("Goal", text: $p.goal, axis: .vertical)
        TextField("Weekly target (hours)", value: $p.weekly, format: .number)
        Toggle(
          "Weekly target starts on a date",
          isOn: Binding(get: { p.weeklyFrom != nil }, set: { p.weeklyFrom = $0 ? Date() : nil }))
        if p.weeklyFrom != nil {
          DatePicker(
            "From", selection: Binding(get: { p.weeklyFrom ?? Date() }, set: { p.weeklyFrom = $0 }),
            displayedComponents: .date)
        }
        TextField("Estimated total (hours)", value: $p.estimate, format: .number)
        LabeledContent(
          "Logged time",
          value: duration(
            store.data.logs.filter { $0.projectID == p.id }.reduce(0) { $0 + $1.seconds }))
        Toggle(
          "Target date", isOn: Binding(get: { p.due != nil }, set: { p.due = $0 ? Date() : nil }))
        if p.due != nil {
          DatePicker(
            "Finish by", selection: Binding(get: { p.due ?? Date() }, set: { p.due = $0 }),
            displayedComponents: .date)
        }
        if p.kind == .study {
          Toggle(
            "Track chapters",
            isOn: Binding(get: { p.tracksChapters != false }, set: { p.tracksChapters = $0 }))
          textbook
          if p.tracksChapters != false {
            if p.book == nil {
              TextField("Total chapters", value: $p.chapters, format: .number)
            } else {
              LabeledContent("Total chapters", value: String(p.chapters))
            }
            TextField("Previously completed through", value: $p.baseline, format: .number)
            TextField("Target chapter", value: $p.target, format: .number)
            LabeledContent("Current chapter", value: p.chapterName(p.currentChapter))
            if p.book != nil {
              linkedChapters
            } else {
              LazyVGrid(columns: [GridItem(.adaptive(minimum: 65))]) {
                ForEach(1...min(1000, max(1, p.chapters)), id: \.self) { n in
                  Toggle(
                    "Ch. \(n)",
                    isOn: Binding(
                      get: { p.done.contains(n) },
                      set: { on in if on { p.done.insert(n) } else { p.done.remove(n) } })
                  ).toggleStyle(.checkbox)
                }
              }
            }
          }
        } else {
          TextField("Current progress", text: $p.progress, axis: .vertical)
          TextField("Weekly goal", text: $p.weeklyGoal, axis: .vertical)
          TextField("Open problems", text: $p.questions, axis: .vertical)
          TextField("Ideas", text: $p.ideas, axis: .vertical)
          TextField("Research status", text: $p.stage)
          TextField("Manuscript / submission status", text: $p.paper)
        }
        TextField("Notes", text: $p.notes, axis: .vertical).lineLimit(2...8)
      }.formStyle(.grouped)
      HStack {
        Text(error).foregroundStyle(.red)
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Save") {
          let ok = store.change { a in
            if let i = a.projects.firstIndex(where: { $0.id == p.id }) {
              a.projects[i] = p
            } else {
              a.projects.append(p)
            }
          }
          if ok {
            dismiss()
          } else {
            error = store.message ?? "Save failed"
            store.message = nil
          }
        }.keyboardShortcut(.defaultAction)
      }.padding()
    }.frame(width: 535, height: 560)
      .sheet(isPresented: $finding) {
        TextbookPicker(catalog: Catalog.bundled, current: p) { choice in
          do {
            try p.apply(choice, catalog: Catalog.bundled)
            return nil
          } catch {
            return error.localizedDescription
          }
        }
      }
      .confirmationDialog(
        "Unlink this textbook? Chapter titles are removed and completed chapters count 25 XP each.",
        isPresented: $unlinking
      ) {
        Button("Unlink textbook", role: .destructive) { p.book = nil }
      }
  }
  @ViewBuilder private var textbook: some View {
    LabeledContent("Textbook") {
      if let b = p.book {
        VStack(alignment: .trailing) {
          Text(b.title)
          Text("\(b.author) · \(b.chapters.count) chapters · \(b.totalXP) XP")
            .font(.caption).foregroundStyle(.secondary)
        }
      } else {
        Text("Not linked · 25 XP per chapter").foregroundStyle(.secondary)
      }
    }
    HStack {
      Button(p.book == nil ? "Find textbook…" : "Change range or textbook…") { finding = true }
      if p.book != nil {
        Button("Unlink") { unlinking = true }
      }
    }
  }
  private var linkedChapters: some View {
    ForEach(1...min(1000, max(1, p.chapters)), id: \.self) { n in
      Toggle(
        isOn: Binding(
          get: { p.done.contains(n) },
          set: { on in if on { p.done.insert(n) } else { p.done.remove(n) } })
      ) {
        HStack {
          Text(p.chapterName(n)).lineLimit(1)
          Spacer()
          Text(n > p.baseline ? "\(p.xp(chapter: n)) XP" : "earlier")
            .monospacedDigit().foregroundStyle(.secondary)
        }
      }.toggleStyle(.checkbox)
    }
  }
}

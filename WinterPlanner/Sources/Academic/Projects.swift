import SwiftUI

struct ProjectsView: View {
  @Environment(\.plannerAccent) private var accent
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
          nav.present(.newProject(p))
        }
      }.padding([.horizontal, .top], 20)
      SlidingPages(selection: kind, order: ProjectKind.allCases) { selected in
        projectGrid(selected)
      }
    }
  }

  private func projectGrid(_ kind: ProjectKind) -> some View {
    let projects = store.data.projects.filter { $0.kind == kind }
    return ScrollView {
      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 300), spacing: 14)], alignment: .leading,
        spacing: 14
      ) {
        ForEach(projects) { p in
          Button {
            nav.present(.project(p))
          } label: {
            VStack(alignment: .leading, spacing: 10) {
              HStack {
                Image(systemName: kind == .study ? "book" : "function").foregroundStyle(accent)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
              }
              Text(p.title).font(.system(size: 20, weight: .medium, design: .serif))
              if !p.goal.isEmpty { Text(p.goal).lineLimit(3).foregroundStyle(.secondary) }
              if kind == .study && p.tracksChapters != false {
                ProgressView(value: p.fraction).progressViewStyle(PlannerProgress())
                if let b = p.book {
                  Text(p.chapterName(p.currentChapter)).font(.caption).lineLimit(1)
                  Text("\(b.author)  ·  goal \(p.baseline + 1)–\(p.target)")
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
          }.buttonStyle(.plain).cardHover()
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
struct ProjectEditor: View {
  @EnvironmentObject var store: Store
  let dismiss: () -> Void
  @LocalState var p: Project
  let original: Project?
  @LocalState var error = ""
  @LocalState private var finding = false
  @LocalState private var unlinking = false
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      sectionTitle(p.kind == .study ? "Study project" : "Research project").padding()
      Form {
        TextField("Title", text: $p.title)
        TextField("Goal", text: $p.goal, axis: .vertical)
        if p.kind == .study {
          Stepper("하루 공부 목표 · " + ((p.dailyMinutes ?? 0) == 0 ? "미설정" : "\(p.dailyMinutes ?? 0)분"),
            value: Binding(get: { p.dailyMinutes ?? 0 }, set: { p.dailyMinutes = $0 == 0 ? nil : $0 }),
            in: 0...1440, step: 5)
          Text("예상 총 시간과 최근 14일의 기록으로 통계에서 완독 예상일을 계산합니다.").font(.caption)
        }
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
        Toggle("Android와 프로젝트 노트 공유", isOn: Binding(
          get: { p.mobileNotesID != nil },
          set: { p.mobileNotesID = $0 ? UUID() : nil }))
        Text("목표·메모와 연구 세부 내용이 동기화 폴더에 저장됩니다. 공유를 꺼도 기존 사본과 백업은 남습니다.")
          .font(.caption).foregroundStyle(.secondary)
      }.formStyle(.grouped)
      HStack {
        Text(error).foregroundStyle(.red)
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Save") {
          let ok = store.saveProject(p, replacing: original)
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
        "Unlink this textbook? Chapter titles are removed.",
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
          Text("\(b.author) · \(b.chapters.count) chapters")
            .font(.caption).foregroundStyle(.secondary)
        }
      } else {
        Text("Not linked").foregroundStyle(.secondary)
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
          if n <= p.baseline { Text("earlier").foregroundStyle(.secondary) }
        }
      }.toggleStyle(.checkbox)
    }
  }
}

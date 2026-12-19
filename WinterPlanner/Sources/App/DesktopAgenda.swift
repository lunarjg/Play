import AppKit
import SwiftUI

// A separate, non-activating window, independent of WidgetKit and shared containers.
private struct DesktopAgenda: View {
  @ObservedObject var store: Store
  let select: (String, UUID?) -> Void
  let close: () -> Void

  var body: some View {
    TimelineView(.everyMinute) { clock in
      let month = PlannerMonth(clock.date)
      let agenda = WidgetAgenda.make(store.data.entries, on: clock.date)
      VStack(spacing: 9) {
        HStack {
          Button { select("today", nil) } label: {
            Label("Winter Planner", systemImage: "snowflake").font(.headline)
          }
          Spacer()
          Text(clock.date, format: .dateTime.month().day().weekday()).font(.caption)
          Button(action: close) { Image(systemName: "xmark.circle.fill") }
            .accessibilityLabel("닫기")
        }.foregroundStyle(Ink.green)
        Divider()
        HStack(alignment: .top, spacing: 14) {
          VStack(spacing: 4) {
            HStack(spacing: 0) {
              ForEach(["일","월","화","수","목","금","토"], id: \.self) { label in
                Text(label).foregroundStyle(.secondary).frame(width: 21)
              }
            }
            ForEach(0..<6, id: \.self) { row in
              HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { column in
                  let day = month.cells[row * 7 + column]
                  Text(day == 0 ? "" : String(day))
                    .foregroundStyle(day == month.today ? Color.white : Color.primary)
                    .frame(width: 21, height: 17)
                    .background {
                      if day == month.today { Circle().fill(Color(hex: "246A5A")) }
                    }
                }
              }
            }
          }.font(.system(size: 11, weight: .medium, design: .rounded))
          Divider()
          VStack(alignment: .leading, spacing: 7) {
            group("오늘 일정", "today", agenda.events)
            Divider()
            group("할 일", "reminders", agenda.tasks)
          }.frame(maxWidth: .infinity, alignment: .leading)
        }
      }.buttonStyle(.plain).padding(14).frame(width: 390, height: 210)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }
  }

  private func group(_ title: String, _ destination: String, _ rows: [WidgetAgenda.Row]) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Button(title + " ↗") { select(destination, nil) }
        .font(.caption.bold()).foregroundStyle(Ink.green)
      if rows.isEmpty { Text("없음").foregroundStyle(.secondary) }
      ForEach(Array(rows.prefix(2))) { row in
        Button { select("item", row.id) } label: {
          HStack(spacing: 5) {
            if let time = row.time {
              Text(time, style: .time).foregroundStyle(.secondary).monospacedDigit()
            }
            Text(row.title).lineLimit(1)
          }
        }
      }
    }.font(.caption)
  }
}

@MainActor extension DesktopApp {
  @objc func toggleAgenda() {
    if agendaPanel?.isVisible == true {
      agendaPanel?.orderOut(nil)
      if !probe { UserDefaults.standard.set(false, forKey: "showDesktopAgenda") }
      return
    }
    if agendaPanel == nil {
      let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 390, height: 210),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      panel.title = "Winter Planner · Today"
      panel.hidesOnDeactivate = false
      panel.isFloatingPanel = false
      panel.level = .normal
      panel.isOpaque = false
      panel.backgroundColor = .clear
      panel.isMovableByWindowBackground = true
      panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
      panel.contentView = NSHostingView(rootView: DesktopAgenda(
        store: store,
        select: { [weak self] in self?.showDestination($0, itemID: $1) },
        close: { [weak self] in self?.toggleAgenda() }))
      if let screen = window.screen ?? NSScreen.main {
        panel.setFrameTopLeftPoint(NSPoint(x: screen.visibleFrame.maxX - 410, y: screen.visibleFrame.maxY - 20))
      }
      if !probe { panel.setFrameAutosaveName("WinterPlanner.Agenda") }
      agendaPanel = panel
    }
    agendaPanel?.orderFrontRegardless()
    if !probe { UserDefaults.standard.set(true, forKey: "showDesktopAgenda") }
  }
}

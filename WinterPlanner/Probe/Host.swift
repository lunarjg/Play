import SwiftUI

@main
struct ProbeApp: App {
  var body: some Scene {
    WindowGroup {
      VStack(spacing: 12) {
        Text("Winter Planner Test").font(.title)
        Text("바탕화면 → 위젯 편집에서 Winter Planner Test를 검색하세요.")
        Text("소형 위젯에 체크 표시와 날짜가 나타나면 기본 위젯이 작동합니다.")
      }.padding(32)
    }
  }
}

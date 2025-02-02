import SwiftUI

struct UpdateView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vaHealthManager: VAHealthKitManager
    @State private var selectedTab = 0
    
    var body: some View {
        NavigationView {
            TabView(selection: $selectedTab) {
                // 개요 탭
                OverviewView(vaHealthManager: vaHealthManager)
                    .tabItem {
                        Label("개요", systemImage: "person.fill")
                    }
                    .tag(0)
                
                // 변화 추이 탭
                TrendsView(vaHealthManager: vaHealthManager)
                    .tabItem {
                        Label("변화 추이", systemImage: "chart.xyaxis.line")
                    }
                    .tag(1)
            }
            .navigationTitle(selectedTab == 0 ? "상태 개요" : "변화 추이")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("닫기") {
                        dismiss()
                    }
                }
            }
        }
    }
}

#Preview {
    UpdateView(vaHealthManager: VAHealthKitManager())
} 
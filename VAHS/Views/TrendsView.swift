import SwiftUI
import Charts

struct TrendsView: View {
    @ObservedObject var vaHealthManager: VAHealthKitManager
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("변화 추이")
                    .font(.title)
                    .padding(.horizontal)
                
                // 차트 추가 예정
            }
        }
    }
}

#Preview {
    TrendsView(vaHealthManager: VAHealthKitManager())
}
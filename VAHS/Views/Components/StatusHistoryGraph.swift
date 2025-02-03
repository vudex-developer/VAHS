import SwiftUI

struct StatusHistoryGraph: View {
    let values: [Double]
    let label: String
    let color: Color
    
    var body: some View {
        VStack(alignment: .leading) {
            Text(label)
                .font(.caption)
                .foregroundColor(.gray)
            
            // 그래프 구현 예정
            Rectangle()
                .fill(color.opacity(0.3))
                .frame(height: 100)
                .overlay(
                    Text("그래프가 추가될 영역")
                        .foregroundColor(.gray)
                )
        }
    }
} 
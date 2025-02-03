import SwiftUI

struct StatusAnalysisView: View {
    let status: VAHSCharacterStatus
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Status Analysis")
                .font(.headline)
                .padding(.bottom, 4)
            
            VStack(alignment: .leading, spacing: 8) {
                AnalysisRow(title: "Energy Level", 
                           description: energyAnalysis)
                AnalysisRow(title: "Sleep Quality", 
                           description: sleepAnalysis)
                AnalysisRow(title: "Stress Level", 
                           description: stressAnalysis)
            }
        }
        .padding()
        .background(Color.black.opacity(0.1))
        .cornerRadius(10)
    }
    
    private var energyAnalysis: String {
        if status.energy > 80 {
            return "에너지가 매우 높습니다. 활동하기 좋은 상태입니다."
        } else if status.energy > 50 {
            return "에너지가 적절한 상태입니다."
        } else {
            return "에너지가 낮습니다. 휴식이 필요할 수 있습니다."
        }
    }
    
    private var sleepAnalysis: String {
        if status.sleep >= 7 {
            return "충분한 수면을 취했습니다."
        } else if status.sleep >= 6 {
            return "수면이 약간 부족할 수 있습니다."
        } else {
            return "수면이 부족합니다. 더 많은 수면이 필요합니다."
        }
    }
    
    private var stressAnalysis: String {
        if status.stress > 70 {
            return "스트레스가 높습니다. 휴식이 필요합니다."
        } else if status.stress > 40 {
            return "적정 수준의 스트레스 상태입니다."
        } else {
            return "스트레스가 낮은 상태입니다."
        }
    }
}

struct AnalysisRow: View {
    let title: String
    let description: String
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline)
                .foregroundColor(.gray)
            Text(description)
                .font(.body)
        }
    }
} 
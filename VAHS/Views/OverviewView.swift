import SwiftUI
import HealthKit

// MARK: - OverviewView
struct OverviewView: View {
    @ObservedObject var vaHealthManager: VAHealthKitManager
    
    private var characterStatus: VAHSCharacterStatus {
        if let data = vaHealthManager.overviewData {
            return VAHSCharacterStatus.calculateStatus(from: data)
        } else {
            return VAHSCharacterStatus(
                mood: VAHSCharacterStatus.Mood.normal,
                energy: 50,
                health: 50,
                stamina: 50,
                stress: 50,
                sleep: 0
            )
        }
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // 캐릭터 이미지 섹션
                CharacterImageView(characterStatus: characterStatus)
                    .frame(height: 200)
                
                // 상태 그래프 섹션
                StatusGraphView(characterStatus: characterStatus)
                    .frame(height: 200)
                    .padding(.horizontal)
                
                // 개요 정보 섹션
                StatusOverviewSection(characterStatus: characterStatus)
                    .padding(.horizontal)
            }
            .padding(.vertical)
        }
        .navigationTitle("개요")
    }
}

// MARK: - StatusOverviewSection
private struct StatusOverviewSection: View {
    let characterStatus: VAHSCharacterStatus
    
    var body: some View {
        VStack(spacing: 15) {
            StatusRow(title: "기분", value: characterStatus.mood.description)
            StatusRow(title: "에너지", value: "\(Int(characterStatus.energy))%")
            StatusRow(title: "건강", value: "\(Int(characterStatus.health))%")
            StatusRow(title: "체력", value: "\(Int(characterStatus.stamina))%")
            StatusRow(title: "스트레스", value: "\(Int(characterStatus.stress))%")
            StatusRow(title: "수면", value: "\(Int(characterStatus.sleep))시간")
        }
        .padding()
        .background(Color(.systemBackground))
        .cornerRadius(10)
        .shadow(radius: 2)
    }
}

// MARK: - StatusRow
private struct StatusRow: View {
    let title: String
    let value: String
    
    var body: some View {
        HStack {
            Text(title)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .bold()
        }
    }
}

// MARK: - StatusGraphView
private struct StatusGraphView: View {
    let characterStatus: VAHSCharacterStatus
    
    var body: some View {
        VStack {
            HStack(alignment: .bottom, spacing: 20) {
                StatusBar(title: "에너지", value: characterStatus.energy, color: .blue)
                StatusBar(title: "건강", value: characterStatus.health, color: .green)
                StatusBar(title: "체력", value: characterStatus.stamina, color: .orange)
                StatusBar(title: "스트레스", value: characterStatus.stress, color: .red)
            }
        }
        .padding()
        .background(Color(.systemBackground))
        .cornerRadius(10)
        .shadow(radius: 2)
    }
}

private struct StatusBar: View {
    let title: String
    let value: Double
    let color: Color
    
    var body: some View {
        VStack {
            GeometryReader { geometry in
                Rectangle()
                    .fill(color)
                    .frame(height: geometry.size.height * CGFloat(value / 100))
                    .animation(.spring(), value: value)
            }
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
}

// MARK: - CharacterImageView
private struct CharacterImageView: View {
    let characterStatus: VAHSCharacterStatus
    
    var body: some View {
        VStack {
            Image(systemName: moodImage)
                .resizable()
                .scaledToFit()
                .foregroundColor(moodColor)
                .padding()
        }
        .frame(maxWidth: .infinity)
        .background(Color(.systemBackground))
        .cornerRadius(10)
        .shadow(radius: 2)
    }
    
    private var moodImage: String {
        switch characterStatus.mood {
        case .normal:
            return "face.neutral"
        case .stressed:
            return "face.worried"
        case .tired:
            return "face.dashed"
        case .energetic:
            return "face.smiling"
        case .relaxed:
            return "face.smiling.relaxed"
        }
    }
    
    private var moodColor: Color {
        switch characterStatus.mood {
        case .normal:
            return .blue
        case .stressed:
            return .red
        case .tired:
            return .orange
        case .energetic:
            return .green
        case .relaxed:
            return .mint
        }
    }
}

extension VAHSCharacterStatus.Mood: CustomStringConvertible {
    var description: String {
        switch self {
        case .normal:
            return "보통"
        case .stressed:
            return "스트레스"
        case .tired:
            return "피곤함"
        case .energetic:
            return "활기참"
        case .relaxed:
            return "편안함"
        }
    }
}

extension VAHSCharacterStatus {
    enum Mood {
        case normal
        case stressed
        case tired
        case energetic
        case relaxed
    }
} 
import SwiftUI

// CharacterStatus를 사용하는 View
struct CharacterStateView: View {
    let status: VAHSCharacterStatus
    
    var body: some View {
        VStack(spacing: 20) {
            // 캐릭터 이미지
            Image("Sleepy")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 200, height: 200)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .frame(maxWidth: .infinity)
            
            // 상태 게이지들
            VStack(spacing: 15) {
                StatusGaugeView(
                    label: "Energy",
                    value: Double(status.energy),
                    color: .yellow.opacity(0.7)
                )
                
                StatusGaugeView(
                    label: "Sleep",
                    value: Double(status.sleep),
                    color: .purple.opacity(0.7)
                )
                
                StatusGaugeView(
                    label: "Stamina",
                    value: Double(status.stamina),
                    color: .blue.opacity(0.7)
                )
                
                StatusGaugeView(
                    label: "Stress",
                    value: Double(status.stress),
                    color: .red.opacity(0.7)
                )
            }
            .padding(.horizontal, 25)
        }
    }
}

// 게이지 컴포넌트
struct StatusGaugeView: View {
    let label: String
    let value: Double
    let color: Color
    
    var body: some View {
        VStack(alignment: .leading) {
            Text(label)
                .font(.caption)
                .foregroundColor(.gray)
            
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(color.opacity(0.3))
                    
                    Rectangle()
                        .fill(color)
                        .frame(width: min(CGFloat(value) / 100 * geometry.size.width, geometry.size.width))
                }
            }
            .frame(height: 8)
            .clipShape(RoundedRectangle(cornerRadius: 4))
        }
    }
}

#Preview {
    CharacterStateView(
        status: VAHSCharacterStatus(
            mood: VAHSCharacterStatus.Mood.stressed,  // 명시적으로 Mood 타입 지정
            energy: 52.58,
            health: 100.0,
            stamina: 11.99,
            stress: 80.0,
            sleep: 50.0
        )
    )
}

// MARK: - Character Status
struct CharacterStatusData {
    let mood: Mood
    let energy: Double
    let health: Double
    let stamina: Double
    let stress: Double
    let sleep: Double
}

// MARK: - Status Type
enum Mood {
    case Sleepy
    case Tired
    case Energetic
    case Stressed
    case Relaxed
} 

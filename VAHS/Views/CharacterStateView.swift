import SwiftUI
import AVKit

// CharacterStatus를 사용하는 View
struct CharacterStateView: View {
    let status: VAHSCharacterStatus
    @ObservedObject var vaHealthManager: VAHealthKitManager
    @State private var selectedTab = 0  // 0: 개요, 1: 변화추이
    @State private var isEditingSleep = false
    @State private var sleepHours: Double
    
    init(status: VAHSCharacterStatus, vaHealthManager: VAHealthKitManager) {
        self.status = status
        self.vaHealthManager = vaHealthManager
        _sleepHours = State(initialValue: status.sleep)
    }
    
    var body: some View {
        VStack {
            // 메인 캐릭터와 상태 표시 영역
            VStack {
                // 상단 버튼들
                HStack {
                    Button {
                        print("프로필 버튼 클릭")
                    } label: {
                        Image("Profile_luke")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 40, height: 40)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Color.white, lineWidth: 2))
                    }
                    
                    Spacer()
                    
                    Button("Update") {
                        Task {
                            await vaHealthManager.loadHealthData()
                        }
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(Color.blue.opacity(0.7))
                    .cornerRadius(8)
                }
                .padding()
                
                Spacer()
                
                // 감정 상태 텍스트
                Text(moodToText(status.mood))
                    .font(.title)
                    .foregroundColor(.white)
                
                Spacer()
                
                // 상태 게이지들
                VStack(spacing: 15) {
                    StatusGaugeView(
                        label: "Energy",
                        value: Double(status.energy),
                        color: .yellow.opacity(0.7)
                    )
                    
                    Button {
                        isEditingSleep = true
                    } label: {
                        StatusGaugeView(
                            label: "Sleep",
                            value: Double(status.sleep),
                            color: .purple.opacity(0.7)
                        )
                    }
                    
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
                .padding(.bottom, 50)
                .background(Color.black.opacity(0.3))
                .cornerRadius(15)
                .padding()
            }
        }
        .sheet(isPresented: $isEditingSleep) {
            SleepInputView(vaHealthManager: vaHealthManager)
        }
    }
    
    private func moodToText(_ mood: VAHSCharacterStatus.CharacterMood) -> String {
        switch mood {
        case .sleepy:
            return "Zzz..."
        case .tired:
            return "Tired..."
        case .energetic:
            return "YEAH!"
        case .stressed:
            return "Argh!"
        case .relaxed:
            return "Chill~"
        case .normal:
            return "Good!"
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
            mood: .stressed,
            energy: 52.58,
            health: 100.0,
            stamina: 11.99,
            stress: 80.0,
            sleep: 50.0
        ),
        vaHealthManager: VAHealthKitManager()
    )
} 

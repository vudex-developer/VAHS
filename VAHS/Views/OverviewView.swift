import SwiftUI
import HealthKit

// MARK: - OverviewView
struct OverviewView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vaHealthManager: VAHealthKitManager
    @State private var isShowingSleepInput = false
    @State private var isShowingCharacterState = false  // 상세 화면 이동을 위한 상태 추가
    
    // 디자인 상수 추가
    private enum Layout {
        // 기본 여백
        static let horizontalPadding: CGFloat = 16
        static let verticalPadding: CGFloat = 10
        
        // 컴포넌트 크기
        static let profileImageSize: CGFloat = 32
        static let statusGaugeHeight: CGFloat = 6
        static let cornerRadius: CGFloat = 12
        
        // 간격
        static let gaugeSpacing: CGFloat = 8
        static let maxGaugeWidth: CGFloat = 260  // 게이지 최대 너비 제한
    }
    
    init(vaHealthManager: VAHealthKitManager) {
        self.vaHealthManager = vaHealthManager
        
        // 네비게이션 바 스타일 설정
        let appearance = UINavigationBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.backgroundColor = .systemBackground
        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().compactAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 15) {
                // 기존 데이터 카드들
                DataCard(title: "Heart Rate", value: vaHealthManager.overviewData?.heartRate ?? 0, unit: "BPM")
                DataCard(title: "HRV", value: vaHealthManager.overviewData?.hrv ?? 0, unit: "ms")
                
                // 새로운 데이터 카드들
                if let restingHR = vaHealthManager.overviewData?.restingHeartRate {
                    DataCard(title: "Resting HR", value: restingHR, unit: "BPM")
                }
                
                if let oxygen = vaHealthManager.overviewData?.oxygenSaturation {
                    DataCard(title: "Oxygen", value: oxygen * 100, unit: "%")  // 퍼센트로 변환
                }
                
                // 기타 데이터 카드들
                DataCard(title: "Steps", value: Double(vaHealthManager.overviewData?.steps ?? 0), unit: "steps")
                DataCard(title: "Energy", value: vaHealthManager.overviewData?.activeEnergy ?? 0, unit: "kcal")
            }
            .padding()
        }
        .navigationTitle("Overview")
        .sheet(isPresented: $isShowingSleepInput) {
            SleepInputView(vaHealthManager: vaHealthManager)
        }
        .sheet(isPresented: $isShowingCharacterState) {
            CharacterStateView(vaHealthManager: vaHealthManager)
        }
    }
}

struct DataCard: View {
    let title: String
    let value: Double
    let unit: String
    
    var body: some View {
        HStack {
            Text(title)
                .font(.headline)
            Spacer()
            Text("\(String(format: "%.1f", value)) \(unit)")
                .font(.body)
                .foregroundColor(.blue)
        }
        .padding()
        .background(Color.gray.opacity(0.1))
        .cornerRadius(10)
    }
}

// MARK: - Helper Functions
private extension OverviewView {
    func imageNameForMood(_ mood: VAHSCharacterStatus.CharacterMood) -> String {
        switch mood {
        case .normal: return "Relaxed_New"
        case .stressed: return "Anxiety_New"
        case .tired: return "Tired_New"
        case .energetic: return "Active_New"
        case .relaxed: return "Happy_New"
        case .sleepy: return "Sleep_New"
        }
    }
    
    func moodToText(_ mood: VAHSCharacterStatus.CharacterMood) -> String {
        switch mood {
        case .sleepy: return "Zzz..."
        case .tired: return "Tired..."
        case .energetic: return "YEAH!"
        case .stressed: return "Argh!"
        case .relaxed: return "Chill~"
        case .normal: return "Good!"
        }
    }
}

#Preview {
    OverviewView(vaHealthManager: VAHealthKitManager())
} 



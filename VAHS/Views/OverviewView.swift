import SwiftUI
import HealthKit

// MARK: - OverviewView
struct OverviewView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vaHealthManager: VAHealthKitManager
    @State private var isShowingSleepInput = false
    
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
        GeometryReader { geometry in
            ZStack {
                // 배경 이미지를 전체 화면으로 확장
                Image(imageNameForMood(vaHealthManager.characterStatus.mood))
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .edgesIgnoringSafeArea(.all)  // 전체 화면 채우기
                
                // 배경 이미지 위에 그라데이션 오버레이 추가
                LinearGradient(
                    gradient: Gradient(colors: [.clear, .black.opacity(0.7)]),
                    startPoint: .top,
                    endPoint: .bottom
                )
                .edgesIgnoringSafeArea(.all)
                
                // 메인 컨텐츠
                VStack(spacing: 0) {
                    Spacer().frame(height: 25)
                    
                    // 상태바 영역
                    HStack {
                        Image("Profile_luke")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 40, height: 40)
                            .clipShape(Circle())
                        
                        Spacer() // 왼쪽 여백
                        
                        // 중앙의 시간 표시 영역
                        HStack(spacing: 4) {
                            Text("\(String(format: "%.1f", vaHealthManager.characterStatus.sleep))시간")
                                .font(.system(size: UIFont.labelFontSize * 0.8)) // 20% 축소
                                .foregroundColor(.white)
                            
                            Button {
                                isShowingSleepInput = true
                            } label: {
                                Image(systemName: "pencil.circle.fill")
                                    .font(.system(size: UIFont.labelFontSize * 0.8)) // 20% 축소
                                    .foregroundColor(.blue)
                            }
                        }
                        
                        Spacer() // 오른쪽 여백
                        
                        // Update 버튼
                        Button("Update") {
                            Task {
                                await vaHealthManager.loadHealthData()
                            }
                        }
                        .foregroundColor(.white)
                        .font(.system(size: UIFont.labelFontSize * 0.8)) // 20% 축소
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.blue)
                        .cornerRadius(8)
                    }
                    .padding()
                    
                    Spacer()  // 나머지 컨텐츠를 아래로 밀어냄
                    
                    // 상태 정보
                    VStack {
                        Text(moodToText(vaHealthManager.characterStatus.mood))
                            .font(.title)
                            .foregroundColor(.white)
                            .padding(.vertical)
                        
                        VStack(spacing: 15) {
                            StatusGaugeView(
                                label: "Energy",
                                value: Double(vaHealthManager.characterStatus.energy),
                                color: .yellow.opacity(0.7)
                            )
                            
                            StatusGaugeView(
                                label: "Sleep",
                                value: Double(vaHealthManager.characterStatus.sleep),
                                color: .purple.opacity(0.7)
                            )
                            
                            StatusGaugeView(
                                label: "Stamina",
                                value: Double(vaHealthManager.characterStatus.stamina),
                                color: .blue.opacity(0.7)
                            )
                            
                            StatusGaugeView(
                                label: "Stress",
                                value: Double(vaHealthManager.characterStatus.stress),
                                color: .red.opacity(0.7)
                            )
                        }
                        .padding(.horizontal, 25)
                        .padding(.bottom, 65)
                        .cornerRadius(15)
                        .padding()
                    }
                    .padding(.bottom, geometry.safeAreaInsets.bottom)
                }
            }
        }
        .ignoresSafeArea()
        .sheet(isPresented: $isShowingSleepInput) {
            SleepInputView(vaHealthManager: vaHealthManager)
        }
    }
    
    // 상태별 이미지 파일명 반환
    private func imageNameForMood(_ mood: VAHSCharacterStatus.CharacterMood) -> String {
        switch mood {
        case .normal: return "Relaxed_New"
        case .stressed: return "Anxiety_New"
        case .tired: return "Tired_New"
        case .energetic: return "Active_New"
        case .relaxed: return "Happy_New"
        case .sleepy: return "Sleep_New"
        }
    }
    
    private func moodToText(_ mood: VAHSCharacterStatus.CharacterMood) -> String {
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

struct DataRow: View {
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

// MARK: - StatusOverviewSection
private struct StatusOverviewSection: View {
    let characterStatus: VAHSCharacterStatus
    @ObservedObject var vaHealthManager: VAHealthKitManager
    @State private var sleepHours: Double
    @State private var isEditingSleep: Bool = false
    
    init(characterStatus: VAHSCharacterStatus, vaHealthManager: VAHealthKitManager) {
        self.characterStatus = characterStatus
        self.vaHealthManager = vaHealthManager
        _sleepHours = State(initialValue: Double(characterStatus.sleep))
    }
    
    var body: some View {
        VStack(spacing: 15) {
            StatusRow(title: "기분", value: characterStatus.mood.description)
            StatusRow(title: "에너지", value: "\(Int(characterStatus.energy))%")
            StatusRow(title: "건강", value: "\(Int(characterStatus.health))%")
            StatusRow(title: "체력", value: "\(Int(characterStatus.stamina))%")
            StatusRow(title: "스트레스", value: "\(Int(characterStatus.stress))%")
            
            HStack {
                Text("수면")
                    .foregroundColor(.secondary)
                Spacer()
                if isEditingSleep {
                    HStack {
                        Slider(value: $sleepHours, in: 0...24, step: 0.5)
                            .frame(width: 100)
                        Text(String(format: "%.1f시간", sleepHours))
                        Button(action: {
                            Task {
                                await vaHealthManager.updateSleepHours(sleepHours)
                            }
                            isEditingSleep = false
                        }) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                        }
                    }
                } else {
                    HStack {
                        Text(String(format: "%.1f시간", characterStatus.sleep))
                        Button(action: { isEditingSleep = true }) {
                            Image(systemName: "pencil.circle")
                                .foregroundColor(.blue)
                        }
                    }
                }
            }
        }
        .padding()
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

// CharacterImageView는 메인 캐릭터 표시용으로만 사용
private struct CharacterImageView: View {
    let mood: VAHSCharacterStatus.CharacterMood
    
    var body: some View {
        Image(characterImage(for: mood))
            .resizable()
            .aspectRatio(contentMode: .fit)
    }
    
    private func characterImage(for mood: VAHSCharacterStatus.CharacterMood) -> String {
        switch mood {
        case .normal:
            return "Relaxed_New"
        case .energetic:
            return "Active_New"
        case .tired:
            return "Tired_New"
        case .stressed:
            return "Anxiety_New"
        case .relaxed:
            return "Happy_New"
        case .sleepy:
            return "Sleep_New"
        }
    }
}

// 게이지 형태의 상태 표시를 위한 컴포넌트 (배경 제거)
struct StatusGauge: View {
    let title: String
    let value: Double
    let color: Color
    
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                    .foregroundColor(.white)  // 텍스트 색상을 흰색으로 변경
                    .font(.footnote)
                Spacer()
                Text("\(Int(value))%")
                    .bold()
                    .foregroundColor(.white)  // 텍스트 색상을 흰색으로 변경
                    .font(.footnote)
            }
            
            GeometryReader { geometry in
                Rectangle()
                    .frame(width: (CGFloat(value) / 100.0) * geometry.size.width)
                    .frame(height: 4)
                    .foregroundColor(color)
                    .cornerRadius(2)
            }
            .frame(height: 4)
        }
    }
}

// MARK: - SleepRow
private struct SleepRow: View {
    @Binding var sleepHours: Double
    @Binding var isEditing: Bool
    let currentSleep: Double
    let onSave: (Double) -> Void
    
    var body: some View {
        HStack {
            Text("수면")
                .foregroundColor(.secondary)
            Spacer()
            if isEditing {
                HStack {
                    Slider(value: $sleepHours, in: 0...24, step: 0.5)
                        .frame(width: 100)
                    Text(String(format: "%.1f시간", sleepHours))
                    Button(action: {
                        onSave(sleepHours)
                        isEditing = false
                    }) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                    }
                }
            } else {
                HStack {
                    Text(String(format: "%.1f시간", currentSleep))
                    Button(action: { isEditing = true }) {
                        Image(systemName: "pencil.circle")
                            .foregroundColor(.blue)
                    }
                }
            }
        }
    }
}

#Preview {
    OverviewView(vaHealthManager: VAHealthKitManager())
} 


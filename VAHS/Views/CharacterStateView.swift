import SwiftUI
import AVKit

// CharacterStatus를 사용하는 View
struct CharacterStateView: View {
    @ObservedObject var vaHealthManager: VAHealthKitManager
    @State private var sleepHours: Double = 0.0  // 초기값을 0으로 변경
    @State private var isUpdatingSleep = false  // 업데이트 상태 추적
    
    // 초기화 시 현재 수면 시간 가져오기
    init(vaHealthManager: VAHealthKitManager) {
        self.vaHealthManager = vaHealthManager
        // 현재 저장된 수면 시간이 있으면 사용, 없으면 0으로 시작
        let initialSleep = vaHealthManager.characterStatus.sleep
        _sleepHours = State(initialValue: initialSleep > 0 ? initialSleep : 0.0)
    }
    
    // 수면 시간 업데이트 함수
    private func updateSleepTime(newValue: Double) {
        // 이미 업데이트 중이면 무시
        guard !isUpdatingSleep else { return }
        
        // 업데이트 상태 설정
        isUpdatingSleep = true
        
        // 유효한 범위로 제한 (0-12시간)
        let validHours = min(max(newValue, 0), 12)
        sleepHours = validHours
        
        // 비동기 업데이트 실행
        Task {
            await vaHealthManager.updateSleepHoursOnly(validHours)
            // 업데이트 완료 후 상태 해제
            isUpdatingSleep = false
        }
    }
    
    // 수면 시간 컨트롤 뷰
    private var sleepTimeControl: some View {
        HStack(spacing: 12) {
            // 달 아이콘
            Image(systemName: "moon.fill")
                .foregroundColor(.blue)
                .font(.system(size: 16))
            
            // 수면 시간 표시
            Text(String(format: "%.1f", sleepHours) + "시간")
                .foregroundColor(.white)
                .font(.system(size: 16))
                .frame(width: 70, alignment: .center)
            
            // 마이너스 버튼
            Button {
                updateSleepTime(newValue: sleepHours - 0.5)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.white.opacity(0.2)))
            }
            .disabled(sleepHours <= 0 || isUpdatingSleep)
            
            // 플러스 버튼
            Button {
                updateSleepTime(newValue: sleepHours + 0.5)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.white.opacity(0.2)))
            }
            .disabled(sleepHours >= 12 || isUpdatingSleep)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.3))
        .cornerRadius(20)
    }
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // 배경 이미지 (캐릭터와 버블 효과가 포함된 전체 배경)
                Image(characterBackgroundName)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: UIScreen.main.bounds.width, height: UIScreen.main.bounds.height)  // 화면 전체 크기로 설정
                    .ignoresSafeArea()  // 안전 영역 무시
                
                // UI 요소들
                VStack(spacing: 0) {
                    // 상단 여백 추가 (노치 영역 비우기)
                    Spacer()
                        .frame(height: 50)  // 노치 영역 높이에 맞게 조정
                    
                    // 상단 컨트롤 영역 (노치 아래로 이동)
                    HStack {
                        // 프로필 이미지
                        Image("Profile_luke")
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 40, height: 40)
                            .clipShape(Circle())
                            .background(
                                Circle()
                                    .fill(Color.white.opacity(0.3))
                                    .frame(width: 44, height: 44)
                            )
                        
                        Spacer()
                        
                        // 수면 시간 컨트롤 사용
                        sleepTimeControl
                        
                        Spacer()
                        
                        // Update 버튼
                        Button("Update") {
                            Task {
                                try? await vaHealthManager.refreshLatestData()
                            }
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.blue.opacity(0.7))
                        .cornerRadius(20)
                    }
                    .padding(.horizontal)
                    
                    // 앱 타이틀을 상태 텍스트로 변경
                    Text(moodToText(vaHealthManager.characterStatus.mood))
                        .font(.system(size: 40, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.top, 10)
                    
                    Spacer()
                    
                    // 하단 상태 정보 영역 (스크린샷과 동일하게 배치)
                    VStack(spacing: 12) {
                        StatusBar(label: "Energy", value: vaHealthManager.characterStatus.energy, color: .blue)
                        StatusBar(label: "Health", value: vaHealthManager.characterStatus.health, color: .green)
                        StatusBar(label: "Stamina", value: vaHealthManager.characterStatus.stamina, color: .orange)
                        StatusBar(label: "Stress", value: vaHealthManager.characterStatus.stress, color: .red)
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 120)  // 탭바를 위한 충분한 여백 확보
                }
            }
        }
        .edgesIgnoringSafeArea(.all)
    }
    
    // 캐릭터 상태에 따른 배경 이미지 이름 반환
    private var characterBackgroundName: String {
        switch vaHealthManager.characterStatus.mood {
        case .normal: return "Happy_New"
        case .stressed: return "Anxiety_New"
        case .tired: return "Tired_New"
        case .energetic: return "Active_New"
        case .relaxed: return "Relaxed_New"
        case .sleepy: return "Sleep_New"
        }
    }
    
    // 캐릭터 상태에 따른 텍스트 반환
    private func moodToText(_ mood: VAHSCharacterStatus.CharacterMood) -> String {
        switch mood {
        case .normal: return "Good!"
        case .stressed: return "Argh!"
        case .tired: return "Tired..."
        case .energetic: return "YEAH!"
        case .relaxed: return "Chill~"
        case .sleepy: return "Zzz..."
        }
    }
}

// 상태 바 컴포넌트
struct StatusBar: View {
    let label: String
    let value: Double
    let color: Color
    
    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.white)
                .frame(width: 70, alignment: .leading)
            
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.white.opacity(0.3))
                    .frame(height: 8)
                    .cornerRadius(4)
                
                Rectangle()
                    .fill(color)
                    .frame(width: CGFloat(value) / 100 * UIScreen.main.bounds.width * 0.6, height: 8)
                    .cornerRadius(4)
            }
            
            Text("\(Int(value))%")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.white)
                .frame(width: 50, alignment: .trailing)
        }
    }
}

#Preview {
    CharacterStateView(
        vaHealthManager: VAHealthKitManager()
    )
} 

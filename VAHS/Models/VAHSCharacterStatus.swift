import Foundation

public struct VAHSCharacterStatus {
    // MARK: - Types
    public enum CharacterMood: String {
        case normal = "Happy"      // 이미지 이름과 매칭
        case stressed = "Anxiety"
        case tired = "Tired"
        case energetic = "Active"
        case relaxed = "Relaxed"
        case sleepy = "Sleepy"
        
        var imageName: String { rawValue + ".png" }
    }
    
    // MARK: - Constants
    private enum HealthMetrics {
        static let targetActiveEnergy: Double = 500.0
        static let targetHRV: Double = 50.0
        static let targetSteps: Double = 10000.0
        static let targetSleep: Double = 8.0  // 목표 수면 시간을 8시간으로 설정
        
        static let stressThreshold: Double = 70.0
        static let lowEnergyThreshold: Double = 30.0
        static let highEnergyThreshold: Double = 70.0
        static let relaxedStressThreshold: Double = 30.0
        static let sleepyThreshold: Double = 5.0  // 5시간 이하일 때 졸린 상태로 판단
    }
    
    // MARK: - Properties
    public let mood: CharacterMood
    public let energy: Double
    public let health: Double
    public let stamina: Double
    public let stress: Double
    public let sleep: Double
    
    // MARK: - Initialization
    public init(mood: CharacterMood, energy: Double, health: Double, stamina: Double, stress: Double, sleep: Double) {
        self.mood = mood
        self.energy = energy
        self.health = health
        self.stamina = stamina
        self.stress = stress
        self.sleep = sleep
    }
    
    // MARK: - Public Methods
    public static func calculateStatus(from healthData: HealthData) -> VAHSCharacterStatus? {
        guard validateHealthData(healthData) else {
            print("❌ 건강 데이터 유효성 검사 실패")
            return nil
        }
        
        let energy = calculateEnergy(from: healthData)
        let health = calculateHealth(from: healthData)
        let stamina = calculateStamina(from: healthData)
        let stress = calculateStress(from: healthData)
        let sleep = healthData.sleep ?? 0
        let mood = determineMood(energy: energy, stress: stress, sleep: sleep)
        
        print("\n===== 상태 계산 결과 =====")
        print("수면: \(sleep)시간")
        print("에너지: \(energy)%")
        print("건강: \(health)%")
        print("체력: \(stamina)%")
        print("스트레스: \(stress)%")
        print("상태: \(mood.description)")
        
        return VAHSCharacterStatus(
            mood: mood,
            energy: energy,
            health: health,
            stamina: stamina,
            stress: stress,
            sleep: sleep
        )
    }
    
    // MARK: - Private Methods
    private static func validateHealthData(_ data: HealthData) -> Bool {
        let requiredData = [
            data.activeEnergy != nil,
            data.hrv != nil,
            data.steps != nil
        ]
        
        return requiredData.allSatisfy { $0 }
    }
    
    private static func normalizeValue(_ value: Double, target: Double) -> Double {
        return min(max((value / target) * 100, 0), 100)
    }
    
    private static func calculateEnergy(from data: HealthData) -> Double {
        let activeEnergy = data.activeEnergy ?? 0
        return normalizeValue(activeEnergy, target: HealthMetrics.targetActiveEnergy)
    }
    
    private static func calculateHealth(from data: HealthData) -> Double {
        let hrv = data.hrv ?? 0
        return normalizeValue(hrv, target: HealthMetrics.targetHRV)
    }
    
    private static func calculateStamina(from data: HealthData) -> Double {
        let steps = Double(data.steps ?? 0)
        return normalizeValue(steps, target: HealthMetrics.targetSteps)
    }
    
    private static func calculateStress(from data: HealthData) -> Double {
        let hrv = data.hrv ?? 0
        let normalizedHRV = normalizeValue(hrv, target: HealthMetrics.targetHRV)
        return max(0, min(100, 100 - normalizedHRV))
    }
    
    private static func determineMood(energy: Double, stress: Double, sleep: Double) -> CharacterMood {
        print("\n===== 상태 결정 로직 =====")
        print("에너지: \(energy)")
        print("스트레스: \(stress)")
        print("수면: \(sleep)")
        
        // 수면 부족 상태 (6시간 이하)일 때
        if sleep <= 6.0 {
            // 에너지가 40% 이하면 피곤한 상태
            if energy <= 40.0 {
                print("수면 부족(\(sleep)시간)과 낮은 에너지(\(energy)%)로 피곤한 상태")
                return .tired
            } else {
                print("수면은 부족(\(sleep)시간)하지만 에너지(\(energy)%)가 있어 졸린 상태")
                return .sleepy
            }
        }
        
        // 나머지 상태 판단
        if stress >= HealthMetrics.stressThreshold {
            print("스트레스가 높아 불안 상태")
            return .stressed
        }
        
        if energy <= HealthMetrics.lowEnergyThreshold {
            print("에너지가 낮아 피곤한 상태")
            return .tired
        }
        
        if energy >= HealthMetrics.highEnergyThreshold {
            print("에너지가 높아 활동적인 상태")
            return .energetic
        }
        
        if stress <= HealthMetrics.relaxedStressThreshold {
            print("스트레스가 낮아 편안한 상태")
            return .relaxed
        }
        
        print("기본 상태: 행복")
        return .normal
    }
}

// MARK: - CharacterMood Description
extension VAHSCharacterStatus.CharacterMood: CustomStringConvertible {
    public var description: String {
        switch self {
        case .normal:
            return "행복"
        case .stressed:
            return "불안"
        case .tired:
            return "피곤함"
        case .energetic:
            return "활동적"
        case .relaxed:
            return "편안함"
        case .sleepy:
            return "졸림"
        }
    }
}
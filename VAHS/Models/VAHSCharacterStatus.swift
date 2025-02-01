import Foundation
import HealthKit

public struct VAHSCharacterStatus {
    public enum Mood {
        case normal
        case stressed
        case tired
        case energetic
        case relaxed
    }
    
    public let mood: Mood
    public let energy: Double
    public let health: Double
    public let stamina: Double
    public let stress: Double
    public let sleep: Double
    
    public static func calculateStatus(from healthData: HealthData) -> VAHSCharacterStatus {
        // 건강 데이터를 기반으로 상태 계산
        let energy = calculateEnergy(from: healthData)
        let health = calculateHealth(from: healthData)
        let stamina = calculateStamina(from: healthData)
        let stress = calculateStress(from: healthData)
        let sleep = healthData.sleepMinutes ?? 0
        let mood = determineMood(energy: energy, stress: stress, sleep: sleep)
        
        return VAHSCharacterStatus(
            mood: mood,
            energy: energy,
            health: health,
            stamina: stamina,
            stress: stress,
            sleep: sleep
        )
    }
    
    public init(mood: Mood, energy: Double, health: Double, stamina: Double, stress: Double, sleep: Double) {
        self.mood = mood
        self.energy = energy
        self.health = health
        self.stamina = stamina
        self.stress = stress
        self.sleep = sleep
    }
    
    private static func calculateEnergy(from data: HealthData) -> Double {
        // 활동 에너지와 심박수를 기반으로 에너지 레벨 계산
        let activeEnergy = data.activeEnergy ?? 0
        return min(max((activeEnergy / 500) * 100, 0), 100) // 500kcal를 기준으로 정규화
    }
    
    private static func calculateHealth(from data: HealthData) -> Double {
        // 심박수와 HRV를 기반으로 건강 상태 계산
        let hrv = data.hrv ?? 0
        return min(max((hrv / 100) * 100, 0), 100) // HRV 100ms를 기준으로 정규화
    }
    
    private static func calculateStamina(from data: HealthData) -> Double {
        // 걸음 수와 이동 거리를 기반으로 체력 계산
        let steps = Double(data.steps ?? 0)
        return min(max((steps / 10000) * 100, 0), 100) // 10000걸음을 기준으로 정규화
    }
    
    private static func calculateStress(from data: HealthData) -> Double {
        // 심박수와 HRV를 기반으로 스트레스 레벨 계산
        let hrv = data.hrv ?? 0
        return min(max(100 - (hrv / 100) * 100, 0), 100) // HRV가 높을수록 스트레스가 낮음
    }
    
    private static func determineMood(energy: Double, stress: Double, sleep: Double) -> Mood {
        if stress > 70 { return .stressed }
        if energy < 30 { return .tired }
        if energy > 70 { return .energetic }
        if stress < 30 && sleep > 70 { return .relaxed }
        return .normal
    }
} 
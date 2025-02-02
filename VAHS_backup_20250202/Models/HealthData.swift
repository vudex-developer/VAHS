import Foundation
import HealthKit

public struct HealthData: Identifiable {
    public let id = UUID()
    public let date: Date
    public var heartRate: Double?
    public var hrv: Double?
    public var steps: Int?
    public var distance: Double?
    public var activeEnergy: Double?
    public var activeMinutes: Int?
    public var sleepMinutes: Double?
    public var sleep: Double?
    public var sleepDate: Date?
    
    // 추가 데이터
    public var sleepAnalysis: [SleepSession]?
    public var restingHeartRate: Double?
    public var oxygenSaturation: Double?
    public var workouts: [WorkoutSession]?
    
    public init(
        date: Date,
        heartRate: Double? = nil,
        hrv: Double? = nil,
        steps: Int? = nil,
        distance: Double? = nil,
        activeEnergy: Double? = nil,
        activeMinutes: Int? = nil,
        sleepMinutes: Double? = nil,
        sleep: Double? = nil,
        sleepDate: Date? = nil
    ) {
        self.date = date
        self.heartRate = heartRate
        self.hrv = hrv
        self.steps = steps
        self.distance = distance
        self.activeEnergy = activeEnergy
        self.activeMinutes = activeMinutes
        self.sleepMinutes = sleepMinutes
        self.sleep = sleep
        self.sleepDate = sleepDate
    }
}

public struct SleepSession {
    public let startDate: Date
    public let endDate: Date
    public let isAsleep: Bool
    
    public init(startDate: Date, endDate: Date, isAsleep: Bool) {
        self.startDate = startDate
        self.endDate = endDate
        self.isAsleep = isAsleep
    }
}

public struct WorkoutSession {
    public let type: HKWorkoutActivityType
    public let duration: TimeInterval
    public let energyBurned: Double?
    public let distance: Double?
    
    public init(type: HKWorkoutActivityType, duration: TimeInterval, energyBurned: Double?, distance: Double?) {
        self.type = type
        self.duration = duration
        self.energyBurned = energyBurned
        self.distance = distance
    }
} 
import Foundation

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
    
    public init(
        date: Date,
        heartRate: Double? = nil,
        hrv: Double? = nil,
        steps: Int? = nil,
        distance: Double? = nil,
        activeEnergy: Double? = nil,
        activeMinutes: Int? = nil,
        sleepMinutes: Double? = nil
    ) {
        self.date = date
        self.heartRate = heartRate
        self.hrv = hrv
        self.steps = steps
        self.distance = distance
        self.activeEnergy = activeEnergy
        self.activeMinutes = activeMinutes
        self.sleepMinutes = sleepMinutes
    }
} 
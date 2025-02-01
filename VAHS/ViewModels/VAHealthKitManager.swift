import SwiftUI
import HealthKit
import Foundation

@MainActor
class VAHealthKitManager: ObservableObject {
    @Published var healthData: [HealthData] = []  // 그래프용 시계열 데이터
    @Published var overviewData: HealthData?      // 개요용 최신 데이터
    @Published var dataByDate: [Date: HealthData] = [:]
    @Published var graphData: [String: [(date: Date, value: Double)]] = [:]
    @Published var isLoading = false
    @Published var error: Error?
    
    private let healthStore = HKHealthStore()
    
    private let healthDataTypes: Set<HKQuantityType> = [
        .quantityType(forIdentifier: .heartRate)!,
        .quantityType(forIdentifier: .heartRateVariabilitySDNN)!,
        .quantityType(forIdentifier: .stepCount)!,
        .quantityType(forIdentifier: .distanceWalkingRunning)!,
        .quantityType(forIdentifier: .activeEnergyBurned)!
    ]
    
    private let heartRateType = HKQuantityType.quantityType(forIdentifier: .heartRate)!
    
    // 권한 상태를 추적하기 위한 프로퍼티 추가
    private var isAuthorized = false
    
    func requestAuthorization() async throws {
        print("\n===== 건강 데이터 권한 상태 확인 시작 =====")
        
        let typesToRead: Set<HKQuantityType> = [
            .quantityType(forIdentifier: .heartRate)!,
            .quantityType(forIdentifier: .heartRateVariabilitySDNN)!,
            .quantityType(forIdentifier: .stepCount)!,
            .quantityType(forIdentifier: .distanceWalkingRunning)!,
            .quantityType(forIdentifier: .activeEnergyBurned)!
        ]
        
        // 권한 요청 먼저 실행
        try await healthStore.requestAuthorization(toShare: [], read: typesToRead)
        
        // 권한 상태 확인
        var allAuthorized = true
        for type in typesToRead {
            let status = healthStore.authorizationStatus(for: type)
            print("\(type.identifier) 현재 권한 상태: \(status.rawValue)")
            
            if status.rawValue == 0 { // notDetermined
                allAuthorized = false
                print("⚠️ \(type.identifier) 권한이 결정되지 않음")
            } else if status.rawValue == 2 { // sharingDenied
                allAuthorized = false
                print("⚠️ \(type.identifier) 권한이 거부됨")
            } else {
                print("✅ \(type.identifier) 권한 승인됨")
            }
        }
        
        if !allAuthorized {
            throw HealthError.authorizationDenied
        }
        
        print("\n===== 건강 데이터 권한 확인 완료 =====\n")
        isAuthorized = true
    }
    
    // 개요용 최신 데이터 가져오기
    private func fetchLatestData() async throws {
        let calendar = Calendar.current
        let now = Date()
        let todayStart = calendar.startOfDay(for: now)
        
        print("===== 데이터 조회 시작: \(now) =====")
        
        let queryTypes: [(type: HKQuantityType, unit: HKUnit, identifier: String, option: HKStatisticsOptions)] = [
            (HKQuantityType.quantityType(forIdentifier: .heartRate)!, 
             HKUnit.count().unitDivided(by: .minute()), 
             "심박수",
             .discreteAverage),
            (HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN)!, 
             HKUnit.secondUnit(with: .milli), 
             "심박변이도",
             .discreteAverage),
            (HKQuantityType.quantityType(forIdentifier: .stepCount)!, 
             HKUnit.count(), 
             "걸음수",
             .cumulativeSum),
            (HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning)!, 
             HKUnit.meter(), 
             "거리",
             .cumulativeSum),
            (HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned)!, 
             HKUnit.kilocalorie(), 
             "칼로리",
             .cumulativeSum)
        ]
        
        var todayData = HealthData(date: todayStart)
        
        for (type, unit, name, option) in queryTypes {
            print("\(name) 데이터 조회 시작")
            
            let predicate = HKQuery.predicateForSamples(
                withStart: todayStart,
                end: now,
                options: .strictEndDate
            )
            
            let value = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Double, Error>) in
                let query = HKStatisticsQuery(
                    quantityType: type,
                    quantitySamplePredicate: predicate,
                    options: option
                ) { _, result, error in
                    if let error = error {
                        print("\(name) 쿼리 에러: \(error.localizedDescription)")
                        continuation.resume(throwing: error)
                        return
                    }
                    
                    var value: Double = 0
                    if option == .discreteAverage {
                        value = result?.averageQuantity()?.doubleValue(for: unit) ?? 0
                    } else {
                        value = result?.sumQuantity()?.doubleValue(for: unit) ?? 0
                    }
                    
                    print("\(name) 데이터: \(value)")
                    continuation.resume(returning: value)
                }
                
                healthStore.execute(query)
            }
            
            // 데이터 할당
            switch type.identifier {
            case HKQuantityTypeIdentifier.heartRate.rawValue:
                todayData.heartRate = value
            case HKQuantityTypeIdentifier.heartRateVariabilitySDNN.rawValue:
                todayData.hrv = value
            case HKQuantityTypeIdentifier.stepCount.rawValue:
                todayData.steps = Int(value)
            case HKQuantityTypeIdentifier.distanceWalkingRunning.rawValue:
                todayData.distance = value
            case HKQuantityTypeIdentifier.activeEnergyBurned.rawValue:
                todayData.activeEnergy = value
            default:
                break
            }
        }
        
        await MainActor.run {
            self.overviewData = todayData  // healthData 대신 overviewData에 저장
            
            print("===== 최종 데이터 =====")
            print("심박수: \(todayData.heartRate ?? 0)")
            print("심박변이도: \(todayData.hrv ?? 0)")
            print("걸음수: \(todayData.steps ?? 0)")
            print("거리: \(todayData.distance ?? 0)")
            print("칼로리: \(todayData.activeEnergy ?? 0)")
        }
    }
    
    private func checkAvailableData() async {
        print("===== HealthKit 데이터 확인 =====")
        let types = [
            ("심박수", HKQuantityType.quantityType(forIdentifier: .heartRate)!),
            ("심박변이도", HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN)!),
            ("걸음수", HKQuantityType.quantityType(forIdentifier: .stepCount)!),
            ("거리", HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning)!),
            ("칼로리", HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned)!)
        ]
        
        for (name, type) in types {
            let status = healthStore.authorizationStatus(for: type)
            print("\(name) - 권한 상태: \(status.rawValue)")
        }
    }
    
    func fetchHealthData(startDate: Date, endDate: Date) async throws {
        isLoading = true
        defer { isLoading = false }
        
        if !isAuthorized {
            try await requestAuthorization()
            isAuthorized = true
        }
        
        // 개요 데이터 조회
        try await fetchLatestData()
        
        // 그래프 데이터 조회
        let calendar = Calendar.current
        let interval = DateComponents(minute: 30)
        var newHealthData: [HealthData] = []
        
        // 심박수 데이터 수집
        let heartRateData = try await fetchHealthDataForGraph(
            type: heartRateType,
            unit: HKUnit.count().unitDivided(by: .minute()),
            startDate: startDate,
            endDate: endDate,
            interval: interval,
            options: .discreteAverage
        )
        
        // 초기 데이터 생성
        for (date, value) in heartRateData {
            var healthData = HealthData(date: date)
            healthData.heartRate = value
            newHealthData.append(healthData)
        }
        
        // HRV 데이터 수집
        let hrvType = HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN)!
        let hrvData = try await fetchHealthDataForGraph(
            type: hrvType,
            unit: HKUnit.secondUnit(with: .milli),
            startDate: startDate,
            endDate: endDate,
            interval: interval,
            options: .discreteAverage
        )
        
        // 걸음 수 데이터 수집
        let stepsType = HKQuantityType.quantityType(forIdentifier: .stepCount)!
        let stepsData = try await fetchHealthDataForGraph(
            type: stepsType,
            unit: HKUnit.count(),
            startDate: startDate,
            endDate: endDate,
            interval: interval,
            options: .cumulativeSum
        )
        
        // 거리 데이터 수집
        let distanceType = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning)!
        let distanceData = try await fetchHealthDataForGraph(
            type: distanceType,
            unit: HKUnit.meter(),
            startDate: startDate,
            endDate: endDate,
            interval: interval,
            options: .cumulativeSum
        )
        
        // 칼로리 데이터 수집
        let caloriesType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned)!
        let caloriesData = try await fetchHealthDataForGraph(
            type: caloriesType,
            unit: HKUnit.kilocalorie(),
            startDate: startDate,
            endDate: endDate,
            interval: interval,
            options: .cumulativeSum
        )
        
        // 모든 데이터 통합
        for (date, value) in hrvData {
            if let index = newHealthData.firstIndex(where: { calendar.isDate($0.date, equalTo: date, toGranularity: .minute) }) {
                newHealthData[index].hrv = value
            } else {
                var healthData = HealthData(date: date)
                healthData.hrv = value
                newHealthData.append(healthData)
            }
        }
        
        for (date, value) in stepsData {
            if let index = newHealthData.firstIndex(where: { calendar.isDate($0.date, equalTo: date, toGranularity: .minute) }) {
                newHealthData[index].steps = Int(value)
            } else {
                var healthData = HealthData(date: date)
                healthData.steps = Int(value)
                newHealthData.append(healthData)
            }
        }
        
        for (date, value) in distanceData {
            if let index = newHealthData.firstIndex(where: { calendar.isDate($0.date, equalTo: date, toGranularity: .minute) }) {
                newHealthData[index].distance = value
            } else {
                var healthData = HealthData(date: date)
                healthData.distance = value
                newHealthData.append(healthData)
            }
        }
        
        for (date, value) in caloriesData {
            if let index = newHealthData.firstIndex(where: { calendar.isDate($0.date, equalTo: date, toGranularity: .minute) }) {
                newHealthData[index].activeEnergy = value
            } else {
                var healthData = HealthData(date: date)
                healthData.activeEnergy = value
                newHealthData.append(healthData)
            }
        }
        
        await MainActor.run {
            self.healthData = newHealthData.sorted(by: { $0.date < $1.date })
            print("수집된 데이터 개수: \(self.healthData.count)")
            
            // 데이터 로깅
            for data in self.healthData {
                print("날짜: \(data.date)")
                print("  심박수: \(data.heartRate ?? 0)")
                print("  HRV: \(data.hrv ?? 0)")
                print("  걸음수: \(data.steps ?? 0)")
                print("  거리: \(data.distance ?? 0)")
                print("  칼로리: \(data.activeEnergy ?? 0)")
            }
        }
    }
    
    @MainActor
    private func finalizeHealthData() {
        let sortedData = self.dataByDate.sorted { $0.key < $1.key }
        self.healthData = sortedData.map { $0.value }
        print("최종 데이터 업데이트 완료: \(self.healthData.count) 개의 데이터")
        
        // 데이터 로깅
        for data in self.healthData {
            print("날짜: \(data.date)")
            print("  - 심박수: \(data.heartRate ?? 0)")
            print("  - HRV: \(data.hrv ?? 0)")
            print("  - 걸음 수: \(data.steps ?? 0)")
            print("  - 거리: \(data.distance ?? 0)")
            print("  - 활동 칼로리: \(data.activeEnergy ?? 0)")
        }
    }
    
    @MainActor
    private func updateHealthData(date: Date, updateBlock: @escaping (inout HealthData) -> Void) async {
        if var existingData = self.dataByDate[date] {
            updateBlock(&existingData)
            self.dataByDate[date] = existingData
        } else {
            var newData = HealthData(
                date: date,
                heartRate: 0,
                hrv: 0,
                steps: 0,
                distance: 0,
                activeEnergy: 0,
                activeMinutes: 0
            )
            updateBlock(&newData)
            self.dataByDate[date] = newData
        }
        
        let sortedData = self.dataByDate.sorted { $0.key < $1.key }
        self.healthData = sortedData.map { $0.value }
    }
    
    private func updateHealthData(_ newData: HealthData) {
        Task { @MainActor in
            print("===== 데이터 업데이트 시작 =====")
            if let index = healthData.firstIndex(where: { Calendar.current.isDate($0.date, inSameDayAs: newData.date) }) {
                print("기존 데이터 업데이트")
                healthData[index] = newData
            } else {
                print("새 데이터 추가")
                healthData.append(newData)
            }
            healthData.sort(by: { $0.date > $1.date })
            
            // 데이터 확인 로그
            if let latest = healthData.first {
                print("최신 데이터:")
                print("시간: \(latest.date)")
                print("심박수: \(latest.heartRate ?? 0)")
                print("심박변이도: \(latest.hrv ?? 0)")
                print("걸음수: \(latest.steps ?? 0)")
                print("거리: \(latest.distance ?? 0)")
                print("칼로리: \(latest.activeEnergy ?? 0)")
            }
            print("전체 데이터 수: \(healthData.count)")
            print("===== 데이터 업데이트 완료 =====")
        }
    }
    
    @MainActor
    func refreshLatestData() async throws {
        isLoading = true
        defer { isLoading = false }
        
        let calendar = Calendar.current
        let now = Date()
        let todayStart = calendar.startOfDay(for: now)
        
        let predicate = HKQuery.predicateForSamples(
            withStart: todayStart,
            end: now,
            options: .strictEndDate
        )
        
        // 각 데이터 조회
        let heartRate = try await queryHealthData(
            type: .heartRate,
            unit: HKUnit.count().unitDivided(by: .minute()),
            predicate: predicate,
            options: .discreteAverage
        )
        
        let hrv = try await queryHealthData(
            type: .heartRateVariabilitySDNN,
            unit: HKUnit.secondUnit(with: .milli),
            predicate: predicate,
            options: .discreteAverage
        )
        
        let steps = try await queryHealthData(
            type: .stepCount,
            unit: HKUnit.count(),
            predicate: predicate,
            options: .cumulativeSum
        )
        
        let distance = try await queryHealthData(
            type: .distanceWalkingRunning,
            unit: HKUnit.meter(),
            predicate: predicate,
            options: .cumulativeSum
        )
        
        let calories = try await queryHealthData(
            type: .activeEnergyBurned,
            unit: HKUnit.kilocalorie(),
            predicate: predicate,
            options: .cumulativeSum
        )
        
        // 데이터 저장
        healthData = [.init(
            date: todayStart,
            heartRate: heartRate,
            hrv: hrv,
            steps: Int(steps),
            distance: distance,
            activeEnergy: calories,
            activeMinutes: nil
        )]
        
        print("데이터 업데이트 완료:")
        print("시간: \(todayStart)")
        print("심박수: \(heartRate) BPM")
        print("심박변이도: \(hrv) ms")
        print("걸음수: \(Int(steps)) 걸음")
        print("거리: \(distance) m")
        print("칼로리: \(calories) kcal")
    }
    
    private func queryHealthData(
        type: HKQuantityTypeIdentifier,
        unit: HKUnit,
        predicate: NSPredicate,
        options: HKStatisticsOptions
    ) async throws -> Double {
        let quantityType = HKQuantityType.quantityType(forIdentifier: type)!
        
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: quantityType,
                quantitySamplePredicate: predicate,
                options: options
            ) { _, result, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                
                var value: Double = 0
                if options == .discreteAverage {
                    value = result?.averageQuantity()?.doubleValue(for: unit) ?? 0
                } else {
                    value = result?.sumQuantity()?.doubleValue(for: unit) ?? 0
                }
                
                continuation.resume(returning: value)
            }
            
            healthStore.execute(query)
        }
    }
    
    private func fetchHealthDataForGraph(
        type: HKQuantityType,
        unit: HKUnit,
        startDate: Date,
        endDate: Date,
        interval: DateComponents = DateComponents(minute: 30),
        options: HKStatisticsOptions
    ) async throws -> [(date: Date, value: Double)] {
        let predicate = HKQuery.predicateForSamples(
            withStart: startDate,
            end: endDate,
            options: .strictStartDate
        )
        
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: options,
                anchorDate: startDate,
                intervalComponents: interval
            )
            
            query.initialResultsHandler = { query, results, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                
                guard let results = results else {
                    continuation.resume(returning: [])
                    return
                }
                
                var timeseriesData: [(Date, Double)] = []
                
                results.enumerateStatistics(from: startDate, to: endDate) { statistics, _ in
                    let value: Double
                    if options == .discreteAverage {
                        if let quantity = statistics.averageQuantity() {
                            value = quantity.doubleValue(for: unit)
                            timeseriesData.append((statistics.startDate, value))
                        }
                    } else {
                        if let quantity = statistics.sumQuantity() {
                            value = quantity.doubleValue(for: unit)
                            timeseriesData.append((statistics.startDate, value))
                        }
                    }
                }
                
                continuation.resume(returning: timeseriesData)
            }
            
            healthStore.execute(query)
        }
    }
    
    enum HealthError: LocalizedError {
        case authorizationDenied
        
        var errorDescription: String? {
            switch self {
            case .authorizationDenied:
                return "건강 데이터 접근 권한이 거부되었습니다. 설정에서 권한을 허용해주세요."
            }
        }
    }
} 
import SwiftUI
import HealthKit
import Foundation

@MainActor
class VAHealthKitManager: ObservableObject {
    @Published var healthData: [HealthData] = []  // 그래프용 시계열 데이터
    @Published private(set) var overviewData: HealthData?      // 개요용 최신 데이터
    @Published var dataByDate: [Date: HealthData] = [:]
    @Published var graphData: [String: [(date: Date, value: Double)]] = [:]
    @Published private(set) var isLoading = false
    @Published private(set) var error: HealthError?
    @Published var characterStatus: VAHSCharacterStatus = VAHSCharacterStatus(
        mood: .normal,      // CharacterMood의 케이스 사용
        energy: 50.0,
        health: 100.0,
        stamina: 50.0,
        stress: 50.0,
        sleep: 0.0  // 초기값을 0으로 변경
    )
    @Published var sleepHistory: [Date: Double] = [:]  // 날짜별 수면 시간 기록
    
    private let healthStore = HKHealthStore()
    
    private let healthKitTypes: Set = [
        // 기존 데이터
        HKObjectType.quantityType(forIdentifier: .activeEnergyBurned)!,
        HKObjectType.quantityType(forIdentifier: .heartRate)!,
        HKObjectType.quantityType(forIdentifier: .heartRateVariabilitySDNN)!,
        HKObjectType.quantityType(forIdentifier: .stepCount)!,
        
        // 추가 데이터
        HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!,     // 수면 분석
        HKObjectType.quantityType(forIdentifier: .restingHeartRate)!,  // 휴식 심박수
        HKObjectType.quantityType(forIdentifier: .oxygenSaturation)!,  // 산소 포화도
        HKObjectType.workoutType(),                                    // 운동 기록
        HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning)! // 이동 거리
    ]
    
    private let heartRateType = HKQuantityType.quantityType(forIdentifier: .heartRate)!
    
    // 권한 상태를 추적하기 위한 프로퍼티 추가
    private var isAuthorized = false
    
    // 중복 상태 계산 방지를 위한 플래그 추가
    private var isCalculating = false
    
    private var isUpdating = false
    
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
    
    init() {
        Task {
            do {
                try await requestAuthorization()
                await loadHealthData()
            } catch {
                print("초기화 에러: \(error.localizedDescription)")
                self.error = error as? HealthError ?? .unknown
            }
        }
    }
    
    func loadHealthData() async {
        isLoading = true
        defer { isLoading = false }
        
        do {
            try await fetchLatestData()
            print("데이터 로드 완료")
            print("graphData 개수: \(graphData.count)")
            graphData.forEach { key, value in
                print("\(key): \(value.count) 데이터 포인트")
            }
        } catch {
            print("데이터 로드 에러: \(error.localizedDescription)")
            self.error = error as? HealthError ?? .unknown
        }
    }
    
    func requestAuthorization() async throws {
        print("\n===== 건강 데이터 권한 상태 확인 시작 =====")
        
        let typesToRead: Set<HKSampleType> = [
            // 기존 데이터 타입
            HKQuantityType.quantityType(forIdentifier: .heartRate)!,
            HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN)!,
            HKQuantityType.quantityType(forIdentifier: .stepCount)!,
            HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning)!,
            HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned)!,
            
            // 수면 데이터 타입 추가
            HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!,
            
            // 추가 데이터 타입
            HKQuantityType.quantityType(forIdentifier: .restingHeartRate)!,
            HKQuantityType.quantityType(forIdentifier: .oxygenSaturation)!,
            HKObjectType.workoutType()
        ]
        
        // 권한 요청
        try await healthStore.requestAuthorization(toShare: [], read: typesToRead)
        
        // 권한 상태 확인
        var unauthorizedTypes: [String] = []
        
        for type in typesToRead {
            let status = healthStore.authorizationStatus(for: type)
            print("\(type.identifier) 현재 권한 상태: \(status.rawValue)")
            
            if status.rawValue == 1 { // 1은 sharingAuthorized를 의미
                print("✅ \(type.identifier) 권한 승인됨")
            } else if status.rawValue == 2 { // 2는 sharingDenied를 의미
                print("❌ \(type.identifier) 권한 거부됨")
                unauthorizedTypes.append(type.identifier)
            } else if status.rawValue == 0 { // 0은 notDetermined를 의미
                print("⚠️ \(type.identifier) 권한이 결정되지 않음")
                unauthorizedTypes.append(type.identifier)
            } else {
                print("⚠️ \(type.identifier) 기타 상태: \(status.rawValue)")
            }
        }
        
        if !unauthorizedTypes.isEmpty {
            print("\n❌ 다음 데이터 타입에 대한 권한이 없습니다:")
            unauthorizedTypes.forEach { print("- \($0)") }
            throw HealthError.authorizationDenied
        }
        
        print("\n===== 건강 데이터 권한 확인 완료 =====\n")
    }
    
    private func normalizeValue(_ value: Double, min: Double, max: Double) -> Double {
        let normalized = ((value - min) / (max - min)) * 100
        let clamped = Swift.max(0, Swift.min(100, normalized))
        print("정규화: 값(\(value)) -> 정규화(\(normalized)) -> 제한(\(clamped))")
        return clamped
    }
    
    private func calculateEnergyScore(activeEnergy: Double, steps: Int, sleepHours: Double) -> Double {
        // 기본 점수 설정 (수면 시간에 따라 조정)
        let baseScore: Double = if sleepHours < 6 {
            30 // 수면 부족 시 기본 점수 낮춤
        } else if sleepHours < 7 {
            40 // 약간의 수면 부족
        } else {
            50 // 충분한 수면
        }
        
        print("\n===== 에너지 점수 계산 상세 =====")
        print("수면 시간: \(sleepHours)시간")
        print("기본 점수: \(baseScore) (수면 기반)")
        
        // 활동 에너지 보너스 (최대 25점)
        let energyBonus = normalizeValue(activeEnergy, min: 0, max: 300) * 0.25
        print("활동 에너지 보너스: \(energyBonus) (활동량: \(activeEnergy)kcal)")
        
        // 걸음 수 보너스 (최대 25점)
        let stepsBonus = normalizeValue(Double(steps), min: 0, max: 6000) * 0.25
        print("걸음 수 보너스: \(stepsBonus) (걸음수: \(steps)걸음)")
        
        // 최종 점수 = 기본 점수 + 보너스
        let finalScore = baseScore + energyBonus + stepsBonus
        print("최종 에너지 점수: \(finalScore)")
        
        return finalScore
    }
    
    private func calculateStressScore(heartRate: Double, hrv: Double) -> Double {
        // 기본 점수 50점 설정
        let baseScore: Double = 50
        
        // 심박수 영향 (최대 25점)
        let hrScore = normalizeValue(heartRate, min: 60, max: 100)
        let hrImpact = (100 - hrScore) * 0.25
        
        // HRV 영향 (최대 25점)
        let hrvScore = normalizeValue(hrv, min: 20, max: 80)
        let hrvImpact = hrvScore * 0.25
        
        print("\n===== 스트레스 점수 계산 상세 =====")
        print("기본 점수: \(baseScore)")
        print("심박수 영향: \(hrImpact) (심박수: \(heartRate)bpm)")
        print("HRV 영향: \(hrvImpact) (HRV: \(hrv)ms)")
        
        // 최종 점수 = 기본 점수 + 영향도
        let finalScore = baseScore + hrImpact + hrvImpact
        print("최종 스트레스 점수: \(finalScore)")
        
        return finalScore
    }
    
    private func determineCharacterState(energyScore: Double, stressScore: Double, sleepHours: Double) -> VAHSCharacterStatus {
        let mood: VAHSCharacterStatus.CharacterMood
        
        // 수면 부족이 가장 우선순위 높음
        if sleepHours < 6 {
            mood = .sleepy
        }
        // 나머지 상태 판단
        else if stressScore > 70 {
            mood = .stressed
        } else if energyScore < 40 {
            mood = .tired
        } else if energyScore > 70 {
            mood = .energetic
        } else {
            mood = .relaxed
        }
        
        return VAHSCharacterStatus(
            mood: mood,
            energy: energyScore,
            health: 100.0,
            stamina: Double(energyScore),
            stress: stressScore,
            sleep: sleepHours
        )
    }
    
    private func fetchLatestData() async throws {
        let now = Date()
        let startDate = Calendar.current.date(byAdding: .day, value: -1, to: now)!
        
        print("\n===== 데이터 조회 시작 =====")
        
        // 기본값 설정 (기본 점수가 50점 정도 나오도록 조정)
        var currentHeartRate: Double = 75  // 평균 심박수
        var currentHRV: Double = 45        // 평균 HRV
        var totalSteps: Double = 5000      // 평균적인 걸음 수
        var totalEnergy: Double = 200      // 평균적인 활동 에너지
        var sleepHours: Double = 0         // 기본값을 0으로 변경
        
        do {
            // 데이터 조회
            let energyData = try await fetchTimeSeriesData(
                type: .activeEnergyBurned,
                unit: .kilocalorie(),
                startDate: startDate,
                endDate: now,
                interval: DateComponents(hour: 1),
                options: .cumulativeSum
            )
            
            let heartRateData = try await fetchTimeSeriesData(
                type: .heartRate,
                unit: HKUnit.count().unitDivided(by: .minute()),
                startDate: startDate,
                endDate: now,
                interval: DateComponents(minute: 30),
                options: .discreteAverage
            )
            
            let hrvData = try await fetchTimeSeriesData(
                type: .heartRateVariabilitySDNN,
                unit: .secondUnit(with: .milli),
                startDate: startDate,
                endDate: now,
                interval: DateComponents(hour: 1),
                options: .discreteAverage
            )
            
            let stepsData = try await fetchTimeSeriesData(
                type: .stepCount,
                unit: .count(),
                startDate: startDate,
                endDate: now,
                interval: DateComponents(hour: 1),
                options: .cumulativeSum
            )
            
            // 실제 데이터가 있으면 기본값과 합산
            if let lastHeartRate = heartRateData.last?.1, lastHeartRate > 0 {
                currentHeartRate = (currentHeartRate + lastHeartRate) / 2
            }
            if let lastHRV = hrvData.last?.1, lastHRV > 0 {
                currentHRV = (currentHRV + lastHRV) / 2
            }
            if let lastSteps = stepsData.last?.1, lastSteps > 0 {
                totalSteps = Swift.max(totalSteps, lastSteps)
            }
            if let lastEnergy = energyData.last?.1, lastEnergy > 0 {
                totalEnergy = Swift.max(totalEnergy, lastEnergy)
            }
            
            // 수면 데이터 조회 - sleepHistory에서 먼저 확인
            let today = Calendar.current.startOfDay(for: now)
            if let savedSleepHours = sleepHistory[today] {
                print("저장된 수면 시간 사용: \(savedSleepHours)시간")
                sleepHours = savedSleepHours
            } else if let actualSleepHours = try await fetchTodaySleep(), actualSleepHours > 0 {
                print("HealthKit 수면 시간 사용: \(actualSleepHours)시간")
                sleepHours = actualSleepHours
            } else {
                print("수면 시간 데이터 없음")
            }
            
            print("\n===== 수집된 데이터 =====")
            print("심박수: \(currentHeartRate)bpm")
            print("HRV: \(currentHRV)ms")
            print("걸음 수: \(Int(totalSteps))걸음")
            print("활동 에너지: \(totalEnergy)kcal")
            print("수면 시간: \(sleepHours)시간")
            
            // 점수 계산
            let energyScore = calculateEnergyScore(
                activeEnergy: totalEnergy,
                steps: Int(totalSteps),
                sleepHours: sleepHours
            )
            let stressScore = calculateStressScore(heartRate: currentHeartRate, hrv: currentHRV)
            
            // 캐릭터 상태 결정
            let newCharacterState = determineCharacterState(
                energyScore: energyScore,
                stressScore: stressScore,
                sleepHours: sleepHours
            )
            
            // 상태 업데이트
            await MainActor.run {
                self.updateCharacterStatus(newCharacterState)
                self.overviewData = HealthData(
                    date: now,
                    heartRate: currentHeartRate,
                    hrv: currentHRV,
                    steps: Int(totalSteps),
                    activeEnergy: totalEnergy,
                    sleep: sleepHours
                )
                self.graphData = [
                    "heartRate": heartRateData,
                    "hrv": hrvData,
                    "steps": stepsData.map { ($0.0, Double($0.1)) },
                    "energy": energyData
                ]
            }
            
            print("\n===== 최종 상태 =====")
            print("수면 시간: \(sleepHours)시간")
            print("에너지 점수: \(energyScore)")
            print("스트레스 점수: \(stressScore)")
            print("캐릭터 상태: \(newCharacterState)")
            
            switch newCharacterState.mood {  // characterStatus의 mood 속성에 접근
            case .normal:
                print("행복한 상태")
            case .stressed:
                print("스트레스 받은 상태")
            case .tired:
                print("피곤한 상태 (수면 부족 또는 낮은 에너지)")
            case .energetic:
                print("활동적인 상태")
            case .relaxed:
                print("편안한 상태")
            case .sleepy:
                print("졸린 상태")
            }
            
            // HealthData 업데이트
            let healthData = HealthData(
                date: now,
                heartRate: currentHeartRate,
                hrv: currentHRV,
                steps: Int(totalSteps),
                activeEnergy: totalEnergy,
                sleep: sleepHours
            )
            
            await MainActor.run {
                self.overviewData = healthData
                self.graphData = [
                    "heartRate": heartRateData,
                    "hrv": hrvData,
                    "steps": stepsData.map { ($0.0, Double($0.1)) },
                    "energy": energyData
                ]
            }
            
            // 휴식 심박수 데이터
            let restingHeartRateData = try await fetchHealthDataForGraph(
                type: HKQuantityType.quantityType(forIdentifier: .restingHeartRate)!,
                unit: HKUnit.count().unitDivided(by: .minute()),
                startDate: startDate,
                endDate: now,
                interval: DateComponents(hour: 1),
                options: .discreteAverage
            )
            
            // 산소 포화도 데이터
            let oxygenData = try await fetchHealthDataForGraph(
                type: HKQuantityType.quantityType(forIdentifier: .oxygenSaturation)!,
                unit: .percent(),
                startDate: startDate,
                endDate: now,
                interval: DateComponents(hour: 1),
                options: .discreteAverage
            )
            
            // graphData 업데이트 부분에 추가
            await MainActor.run {
                self.graphData = [
                    "heartRate": heartRateData,
                    "hrv": hrvData,
                    "steps": stepsData.map { ($0.0, Double($0.1)) },
                    "energy": energyData,
                    "restingHeartRate": restingHeartRateData,  // 추가
                    "oxygen": oxygenData                       // 추가
                ]
            }
        } catch {
            print("데이터 조회 오류: \(error.localizedDescription)")
            throw error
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
        guard !isCalculating else { return }
        isCalculating = true
        
        defer {
            isCalculating = false
        }
        
        // 데이터 가져오기
        try await fetchLatestData()
        
        // 최신 데이터가 있을 경우에만 상태 계산
        if let latestData = overviewData {
            await applyStatusChanges(from: latestData)
        }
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
            
            query.initialResultsHandler = { _, results, error in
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
    
    private func applyStatusChanges(from healthData: HealthData) async {
        guard !isUpdating else { return }
        isUpdating = true
        
        defer {
            isUpdating = false
        }
        
        // VAHSCharacterStatus의 calculateStatus 사용
        if let newStatus = VAHSCharacterStatus.calculateStatus(from: healthData) {
            updateCharacterStatus(newStatus)
        }
    }
    
    @MainActor
    func updateSleepHours(_ hours: Double) async {
        print("\n===== 수면 시간 수동 업데이트 시작 =====")
        print("입력된 수면 시간: \(hours)시간")
        
        let today = Calendar.current.startOfDay(for: Date())
        
        // 1. 수면 기록 업데이트
        sleepHistory[today] = hours
        print("수면 기록 저장됨: \(hours)시간")
        
        // 2. 현재 데이터 업데이트
        if var currentData = overviewData {
            print("이전 수면 시간: \(currentData.sleep ?? 0)시간")
            currentData.sleep = hours
            currentData.sleepDate = today
            overviewData = currentData
            print("수면 시간 업데이트됨: \(hours)시간")
            
            // 3. 상태 재계산
            if let newStatus = VAHSCharacterStatus.calculateStatus(from: currentData) {
                print("새로운 상태 계산됨")
                updateCharacterStatus(newStatus)
            }
        } else {
            print("현재 데이터가 없어 새로운 데이터 생성")
            let newData = HealthData(
                date: Date(),
                heartRate: nil,
                hrv: nil,
                steps: nil,
                activeEnergy: nil,
                sleep: hours
            )
            overviewData = newData
            
            if let newStatus = VAHSCharacterStatus.calculateStatus(from: newData) {
                print("새로운 상태 계산됨")
                updateCharacterStatus(newStatus)
            }
        }
        
        print("===== 수면 시간 업데이트 완료 =====\n")
        
        // 최근 수면 기록 출력
        printRecentSleepHistory()
    }
    
    private func printRecentSleepHistory() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        
        // 최근 7일 날짜 생성
        let dates = (0..<7).compactMap { days in
            calendar.date(byAdding: .day, value: -days, to: today)
        }
        
        // 날짜별 수면 시간 출력
        dates.forEach { date in
            if let sleepHours = sleepHistory[date] {
                let formatter = DateFormatter()
                formatter.dateFormat = "MM/dd"
                print("\(formatter.string(from: date)): \(sleepHours)시간")
            }
        }
    }
    
    // HealthKit에서 과거 수면 데이터를 가져오는 메서드
    private func fetchSleepHistory() async throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        
        // 최근 30일 데이터 조회
        guard let startDate = calendar.date(byAdding: .day, value: -30, to: today) else {
            return
        }
        
        // TODO: HealthKit에서 수면 데이터 조회
        // let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!
        // ... HealthKit 쿼리 구현 ...
    }
    
    // 에너지 레벨 계산 (0-100)
    private func calculateEnergyLevel(from data: HealthData) -> Double {
        let activeEnergyRatio = (data.activeEnergy ?? 0) / 500.0  // 목표: 500 칼로리
        let stepsRatio = Double(data.steps ?? 0) / 10000.0        // 목표: 10000 걸음
        
        let energyLevel = (activeEnergyRatio + stepsRatio) * 50.0
        return min(max(energyLevel, 0), 100)
    }
    
    // 스트레스 레벨 계산 (0-100)
    private func calculateStressLevel(from data: HealthData) -> Double {
        let baseHRV = 50.0  // 기준 HRV
        let hrv = data.hrv ?? baseHRV
        
        let stressLevel = max(0, 100 - (hrv / baseHRV * 100))
        return min(max(stressLevel, 0), 100)
    }
    
    // 에러 처리 개선
    private func handleHealthKitError(_ error: Error) {
        DispatchQueue.main.async {
            self.error = error as? HealthError ?? HealthError.unknown
            self.isLoading = false
        }
    }
    
    enum HealthError: LocalizedError {
        case authorizationDenied
        case dataNotAvailable
        case unknown
        
        var errorDescription: String? {
            switch self {
            case .authorizationDenied:
                return "건강 데이터 접근 권한이 필요합니다. 설정에서 권한을 허용해주세요."
            case .dataNotAvailable:
                return "건강 데이터를 사용할 수 없습니다."
            case .unknown:
                return "알 수 없는 오류가 발생했습니다."
            }
        }
    }
    
    // 수면 분석 데이터 조회
    private func fetchSleepAnalysis() async throws -> [SleepSession]? {
        let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!
        let predicate = createTodayPredicate()
        
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: sleepType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]
            ) { _, samples, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                
                let sleepSamples = (samples as? [HKCategorySample])?.map { sample in
                    SleepSession(
                        startDate: sample.startDate,
                        endDate: sample.endDate,
                        isAsleep: sample.value == HKCategoryValueSleepAnalysis.asleep.rawValue
                    )
                }
                
                continuation.resume(returning: sleepSamples)
            }
            
            healthStore.execute(query)
        }
    }
    
    // 휴식 심박수 조회
    private func fetchRestingHeartRate() async throws -> Double? {
        let heartRateType = HKQuantityType.quantityType(forIdentifier: .restingHeartRate)!
        let predicate = createTodayPredicate()
        
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: heartRateType,
                quantitySamplePredicate: predicate,
                options: .discreteAverage
            ) { _, statistics, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                
                let heartRate = statistics?.averageQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
                continuation.resume(returning: heartRate)
            }
            
            healthStore.execute(query)
        }
    }
    
    // 산소 포화도 조회
    private func fetchOxygenSaturation() async throws -> Double? {
        let oxygenType = HKQuantityType.quantityType(forIdentifier: .oxygenSaturation)!
        let predicate = createTodayPredicate()
        
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: oxygenType,
                quantitySamplePredicate: predicate,
                options: .discreteAverage
            ) { _, statistics, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                
                let oxygen = statistics?.averageQuantity()?.doubleValue(for: .percent())
                continuation.resume(returning: oxygen)
            }
            
            healthStore.execute(query)
        }
    }
    
    // 운동 기록 조회
    private func fetchTodayWorkouts() async throws -> [WorkoutSession]? {
        let workoutType = HKObjectType.workoutType()
        let predicate = createTodayPredicate()
        
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: workoutType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]
            ) { _, samples, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                
                let workouts = (samples as? [HKWorkout])?.map { workout in
                    WorkoutSession(
                        type: workout.workoutActivityType,
                        duration: workout.duration,
                        energyBurned: workout.totalEnergyBurned?.doubleValue(for: .kilocalorie()),
                        distance: workout.totalDistance?.doubleValue(for: .meter())
                    )
                }
                
                continuation.resume(returning: workouts)
            }
            
            healthStore.execute(query)
        }
    }
    
    // MARK: - Health Data Fetching Methods
    private func fetchTodayActiveEnergy() async throws -> Double? {
        let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned)!
        let predicate = createTodayPredicate()
        
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: energyType,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, statistics, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                
                let energy = statistics?.sumQuantity()?.doubleValue(for: .kilocalorie())
                continuation.resume(returning: energy)
            }
            
            healthStore.execute(query)
        }
    }
    
    private func fetchLatestHeartRate() async throws -> Double? {
        let heartRateType = HKQuantityType.quantityType(forIdentifier: .heartRate)!
        let predicate = createTodayPredicate()
        
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: heartRateType,
                quantitySamplePredicate: predicate,
                options: .discreteAverage
            ) { _, statistics, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                
                let heartRate = statistics?.averageQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
                continuation.resume(returning: heartRate)
            }
            
            healthStore.execute(query)
        }
    }
    
    private func fetchLatestHRV() async throws -> Double? {
        let hrvType = HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN)!
        let predicate = createTodayPredicate()
        
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: hrvType,
                quantitySamplePredicate: predicate,
                options: .discreteAverage
            ) { _, statistics, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                
                let hrv = statistics?.averageQuantity()?.doubleValue(for: .secondUnit(with: .milli))
                continuation.resume(returning: hrv)
            }
            
            healthStore.execute(query)
        }
    }
    
    private func fetchTodaySteps() async throws -> Int? {
        let stepsType = HKQuantityType.quantityType(forIdentifier: .stepCount)!
        let predicate = createTodayPredicate()
        
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: stepsType,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, statistics, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                
                let steps = statistics?.sumQuantity()?.doubleValue(for: .count())
                continuation.resume(returning: Int(steps ?? 0))
            }
            
            healthStore.execute(query)
        }
    }
    
    private func fetchTodayDistance() async throws -> Double? {
        let distanceType = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning)!
        let predicate = createTodayPredicate()
        
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: distanceType,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, statistics, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                
                let distance = statistics?.sumQuantity()?.doubleValue(for: .meter())
                continuation.resume(returning: distance)
            }
            
            healthStore.execute(query)
        }
    }
    
    private func createTodayPredicate() -> NSPredicate {
        let calendar = Calendar.current
        let now = Date()
        let startOfDay = calendar.startOfDay(for: now)
        return HKQuery.predicateForSamples(
            withStart: startOfDay,
            end: now,
            options: .strictStartDate
        )
    }
    
    private func fetchHealthDataForGraph(startDate: Date, endDate: Date) async throws {
        print("\n===== 시계열 데이터 조회 시작 =====")
        print("조회 기간: \(formatDate(startDate)) ~ \(formatDate(endDate))")
        
        let calendar = Calendar.current
        let interval = DateComponents(minute: 30)
        var newHealthData: [HealthData] = []
        
        // 심박수 데이터 수집
        let heartRateData = try await fetchTimeSeriesData(
            type: .heartRate,
            unit: HKUnit.count().unitDivided(by: .minute()),
            startDate: startDate,
            endDate: endDate,
            interval: interval,
            options: .discreteAverage
        )
        
        // HRV 데이터 수집
        let hrvData = try await fetchTimeSeriesData(
            type: .heartRateVariabilitySDNN,
            unit: .secondUnit(with: .milli),
            startDate: startDate,
            endDate: endDate,
            interval: interval,
            options: .discreteAverage
        )
        
        // 걸음 수 데이터 수집
        let stepsData = try await fetchTimeSeriesData(
            type: .stepCount,
            unit: .count(),
            startDate: startDate,
            endDate: endDate,
            interval: interval,
            options: .cumulativeSum
        )
        
        // 활동 에너지 데이터 수집
        let energyData = try await fetchTimeSeriesData(
            type: .activeEnergyBurned,
            unit: .kilocalorie(),
            startDate: startDate,
            endDate: endDate,
            interval: interval,
            options: .cumulativeSum
        )
        
        // 데이터 통합
        var dataByDate: [Date: HealthData] = [:]
        
        for (date, value) in heartRateData {
            let roundedDate = calendar.date(bySetting: .minute, value: 0, of: date)!
            var data = dataByDate[roundedDate] ?? HealthData(date: roundedDate)
            data.heartRate = value
            dataByDate[roundedDate] = data
        }
        
        for (date, value) in hrvData {
            let roundedDate = calendar.date(bySetting: .minute, value: 0, of: date)!
            var data = dataByDate[roundedDate] ?? HealthData(date: roundedDate)
            data.hrv = value
            dataByDate[roundedDate] = data
        }
        
        for (date, value) in stepsData {
            let roundedDate = calendar.date(bySetting: .minute, value: 0, of: date)!
            var data = dataByDate[roundedDate] ?? HealthData(date: roundedDate)
            data.steps = Int(value)
            dataByDate[roundedDate] = data
        }
        
        for (date, value) in energyData {
            let roundedDate = calendar.date(bySetting: .minute, value: 0, of: date)!
            var data = dataByDate[roundedDate] ?? HealthData(date: roundedDate)
            data.activeEnergy = value
            dataByDate[roundedDate] = data
        }
        
        // 그래프 데이터 업데이트
        await MainActor.run {
            self.graphData = [
                "heartRate": heartRateData,
                "hrv": hrvData,
                "steps": stepsData.map { ($0.0, Double($0.1)) },
                "energy": energyData
            ]
            
            // 시계열 데이터 정렬 및 저장
            self.healthData = dataByDate.values.sorted(by: { $0.date < $1.date })
            
            print("\n수집된 데이터:")
            print("심박수: \(heartRateData.count)개")
            print("HRV: \(hrvData.count)개")
            print("걸음 수: \(stepsData.count)개")
            print("활동 에너지: \(energyData.count)개")
        }
    }
    
    // formatDate를 nonisolated로 선언
    nonisolated private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd HH:mm"
        return formatter.string(from: date)
    }
    
    private func fetchTimeSeriesData(
        type: HKQuantityTypeIdentifier,
        unit: HKUnit,
        startDate: Date,
        endDate: Date,
        interval: DateComponents,
        options: HKStatisticsOptions
    ) async throws -> [(Date, Double)] {
        print("\n----- \(type.rawValue) 데이터 조회 시작 -----")
        print("시작: \(formatDate(startDate))")
        print("종료: \(formatDate(endDate))")
        
        let quantityType = HKQuantityType.quantityType(forIdentifier: type)!
        
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: quantityType,
                quantitySamplePredicate: HKQuery.predicateForSamples(
                    withStart: startDate,
                    end: endDate,
                    options: .strictStartDate
                ),
                options: options,
                anchorDate: startDate,
                intervalComponents: interval
            )
            
            query.initialResultsHandler = { _, results, error in
                if let error = error {
                    print("❌ \(type.rawValue) 데이터 조회 실패: \(error.localizedDescription)")
                    continuation.resume(throwing: error)
                    return
                }
                
                var timeseriesData: [(Date, Double)] = []
                
                results?.enumerateStatistics(from: startDate, to: endDate) { statistics, _ in
                    if let quantity = options == .discreteAverage 
                        ? statistics.averageQuantity() 
                        : statistics.sumQuantity() {
                        let value = quantity.doubleValue(for: unit)
                        timeseriesData.append((statistics.startDate, value))
                    }
                }
                
                print("✅ \(type.rawValue) 데이터 포인트: \(timeseriesData.count)개")
                if !timeseriesData.isEmpty {
                    print("첫 데이터: \(self.formatDate(timeseriesData[0].0)) - \(timeseriesData[0].1)")
                    print("마지막 데이터: \(self.formatDate(timeseriesData.last!.0)) - \(timeseriesData.last!.1)")
                }
                
                continuation.resume(returning: timeseriesData)
            }
            
            healthStore.execute(query)
        }
    }
    
    private func fetchTodaySleep() async throws -> Double? {
        let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!
        
        // 어제 저녁 8시부터 오늘 정오까지
        let calendar = Calendar.current
        let now = Date()
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!
        let yesterdayEvening = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!
        let todayNoon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now)!
        
        let predicate = HKQuery.predicateForSamples(
            withStart: yesterdayEvening,
            end: todayNoon,
            options: .strictStartDate
        )
        
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: sleepType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]
            ) { _, samples, error in
                if let error = error {
                    print("수면 데이터 조회 오류: \(error.localizedDescription)")
                    continuation.resume(throwing: error)
                    return
                }
                
                guard let sleepSamples = samples as? [HKCategorySample] else {
                    print("수면 샘플 없음")
                    continuation.resume(returning: 0)
                    return
                }
                
                var totalSleepTime = 0.0
                
                for sample in sleepSamples {
                    if sample.value == HKCategoryValueSleepAnalysis.asleep.rawValue {
                        let duration = sample.endDate.timeIntervalSince(sample.startDate)
                        totalSleepTime += duration
                    }
                }
                
                let sleepHours = totalSleepTime / 3600.0
                print("총 수면 시간: \(sleepHours)시간")
                continuation.resume(returning: sleepHours)
            }
            
            healthStore.execute(query)
        }
    }
    
    // MainActor에서 상태 업데이트
    private func updateCharacterStatus(_ newStatus: VAHSCharacterStatus) {
        characterStatus = newStatus
        objectWillChange.send()
    }
    
    private static func determineMood(energy: Double, stress: Double, sleep: Double) -> VAHSCharacterStatus.CharacterMood {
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
    
    // 새로운 메서드 추가
    @MainActor
    func updateSleepHoursOnly(_ hours: Double) async {
        print("\n===== 수면 시간 수동 업데이트 시작 =====")
        print("입력된 수면 시간: \(hours)시간")
        
        // 유효성 검사 추가
        let validHours = min(max(hours, 0), 24)  // 0~24시간 범위로 제한
        
        let today = Calendar.current.startOfDay(for: Date())
        
        // 수면 기록만 업데이트
        sleepHistory[today] = validHours
        
        // 현재 데이터 업데이트 (상태 변경 없이)
        if var currentData = overviewData {
            currentData.sleep = validHours
            currentData.sleepDate = today
            overviewData = currentData
        } else {
            overviewData = HealthData(
                date: Date(),
                heartRate: nil,
                hrv: nil,
                steps: nil,
                activeEnergy: nil,
                sleep: validHours
            )
        }
        
        // 캐릭터 상태 업데이트
        let newStatus = determineCharacterState(
            energyScore: characterStatus.energy,
            stressScore: characterStatus.stress,
            sleepHours: validHours
        )
        updateCharacterStatus(newStatus)
        
        print("===== 수면 시간 업데이트 완료 =====\n")
    }
} 

import SwiftUI
import Charts

struct TrendsView: View {
    @ObservedObject var vaHealthManager: VAHealthKitManager
    
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // 심박수 차트
                if let heartRateData = vaHealthManager.graphData["heartRate"] {
                    VStack(alignment: .leading) {
                        Text("심박수")
                            .font(.headline)
                        Text("\(heartRateData.count)개의 데이터 포인트")
                            .font(.caption)
                        
                        Chart {
                            ForEach(heartRateData, id: \.date) { point in
                                LineMark(
                                    x: .value("시간", point.date),
                                    y: .value("BPM", point.value)
                                )
                                .foregroundStyle(.red)
                            }
                        }
                        .frame(height: 200)
                    }
                    .padding()
                    .background(Color(.systemBackground))
                    .cornerRadius(10)
                    .shadow(radius: 2)
                }
                
                // HRV 차트
                if let hrvData = vaHealthManager.graphData["hrv"] {
                    VStack(alignment: .leading) {
                        Text("심박변이도")
                            .font(.headline)
                        Text("\(hrvData.count)개의 데이터 포인트")
                            .font(.caption)
                        
                        Chart {
                            ForEach(hrvData, id: \.date) { point in
                                LineMark(
                                    x: .value("시간", point.date),
                                    y: .value("ms", point.value)
                                )
                                .foregroundStyle(.orange)
                            }
                        }
                        .frame(height: 200)
                    }
                    .padding()
                    .background(Color(.systemBackground))
                    .cornerRadius(10)
                    .shadow(radius: 2)
                }
                
                // 걸음수 차트
                if let stepsData = vaHealthManager.graphData["steps"] {
                    VStack(alignment: .leading) {
                        Text("걸음수")
                            .font(.headline)
                        Text("\(stepsData.count)개의 데이터 포인트")
                            .font(.caption)
                        
                        Chart {
                            ForEach(stepsData, id: \.date) { point in
                                LineMark(
                                    x: .value("시간", point.date),
                                    y: .value("걸음", point.value)
                                )
                                .foregroundStyle(.blue)
                            }
                        }
                        .frame(height: 200)
                    }
                    .padding()
                    .background(Color(.systemBackground))
                    .cornerRadius(10)
                    .shadow(radius: 2)
                }
                
                // 활동 에너지 차트
                if let energyData = vaHealthManager.graphData["energy"] {
                    VStack(alignment: .leading) {
                        Text("활동 에너지")
                            .font(.headline)
                        Text("\(energyData.count)개의 데이터 포인트")
                            .font(.caption)
                        
                        Chart {
                            ForEach(energyData, id: \.date) { point in
                                LineMark(
                                    x: .value("시간", point.date),
                                    y: .value("kcal", point.value)
                                )
                                .foregroundStyle(.green)
                            }
                        }
                        .frame(height: 200)
                    }
                    .padding()
                    .background(Color(.systemBackground))
                    .cornerRadius(10)
                    .shadow(radius: 2)
                }
            }
            .padding()
        }
        .task {
            await vaHealthManager.loadHealthData()
        }
    }
}

extension HealthData {
    var stepsDouble: Double? {
        if let steps = steps {
            return Double(steps)
        }
        return nil
    }
}

// Preview
#Preview {
    NavigationView {
        TrendsView(vaHealthManager: VAHealthKitManager())
    }
}

// Helper extension for date formatting
private extension Date {
    func formattedTime() -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter.string(from: self)
    }
}

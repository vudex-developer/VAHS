import SwiftUI
import HealthKit
import Charts

struct TrendsView: View {
    @ObservedObject var vaHealthManager: VAHealthKitManager
    
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if let heartRateData = vaHealthManager.graphData["heartRate"] {
                    GraphCard(title: "Heart Rate", data: heartRateData, unit: "BPM", color: .red)
                }
                
                if let hrvData = vaHealthManager.graphData["hrv"] {
                    GraphCard(title: "HRV", data: hrvData, unit: "ms", color: .orange)
                }
                
                if let stepsData = vaHealthManager.graphData["steps"] {
                    GraphCard(title: "Steps", data: stepsData, unit: "steps", color: .green)
                }
                
                if let energyData = vaHealthManager.graphData["energy"] {
                    GraphCard(title: "Energy", data: energyData, unit: "kcal", color: .blue)
                }
            }
            .padding()
        }
        .navigationTitle("Trends")
    }
}

struct GraphCard: View {
    let title: String
    let data: [(date: Date, value: Double)]
    let unit: String
    let color: Color
    
    var body: some View {
        VStack(alignment: .leading) {
            Text(title)
                .font(.headline)
            
            if #available(iOS 16.0, *) {
                Chart(data.prefix(10), id: \.date) { item in
                    LineMark(
                        x: .value("Time", item.date),
                        y: .value(unit, item.value)
                    )
                    .foregroundStyle(color)
                }
                .frame(height: 150)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .hour)) { value in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.hour())
                    }
                }
            } else {
                Text("Charts require iOS 16 or later")
                    .foregroundColor(.secondary)
            }
            
            // 최신 값 표시
            if let latestValue = data.last?.value {
                Text("Latest: \(String(format: "%.1f", latestValue)) \(unit)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding()
        .background(Color.gray.opacity(0.1))
        .cornerRadius(10)
    }
}

// 데이터 행을 위한 보조 뷰
struct DataRow: View {
    let date: Date
    let value: String
    let unit: String
    
    var body: some View {
        HStack {
            Text(date.formatted(date: .abbreviated, time: .shortened))
            Spacer()
            Text("\(value) \(unit)")
        }
    }
}
import SwiftUI
import Charts

struct ChartView<T: Numeric & Plottable & BinaryFloatingPoint>: View {
    let title: String
    let data: [HealthData]
    let valueKey: KeyPath<HealthData, T?>
    let unit: String
    let timeUnit: Calendar.Component
    
    init(
        title: String,
        data: [HealthData],
        valueKey: KeyPath<HealthData, T?>,
        unit: String,
        timeUnit: Calendar.Component
    ) {
        self.title = title
        self.data = data
        self.valueKey = valueKey
        self.unit = unit
        self.timeUnit = timeUnit
    }
    
    private func alignToDay(_ date: Date) -> Date {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return calendar.date(from: components) ?? date
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            
            Chart(data) { item in
                LineMark(
                    x: .value("시간", item.date),
                    y: .value("값", item[keyPath: valueKey] ?? 0)
                )
                .foregroundStyle(.blue)
            }
            .frame(height: 200)
            .chartXAxis {
                if timeUnit == .hour {
                    AxisMarks(values: .stride(by: .hour)) { value in
                        AxisGridLine()
                        if let date = value.as(Date.self) {
                            let calendar = Calendar.current
                            let hour = calendar.component(.hour, from: date)
                            if hour % 3 == 0 {  // 3시간 단위로만 라벨 표시
                                AxisValueLabel {
                                    Text("\(hour)시")
                                        .font(.caption)
                                }
                            }
                        }
                    }
                } else {
                    AxisMarks(values: .stride(by: .day)) { value in
                        AxisGridLine()
                        if let date = value.as(Date.self) {
                            AxisValueLabel {
                                Text(date, format: .dateTime.month().day())
                                    .font(.caption)
                            }
                        }
                    }
                }
            }
            .chartXScale(domain: {
                let calendar = Calendar.current
                let now = Date()
                if timeUnit == .hour {
                    let past24h = now.addingTimeInterval(-24 * 3600)
                    return past24h...now
                } else {
                    let past7d = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now))!
                    return past7d...now
                }
            }())
            .chartYAxis {
                AxisMarks(position: .leading)
            }
        }
        .padding()
        .background(Color.gray.opacity(0.1))
        .cornerRadius(10)
    }
}

struct IntChartView: View {
    let title: String
    let data: [HealthData]
    let valueKey: KeyPath<HealthData, Int?>
    let unit: String
    let timeUnit: Calendar.Component
    
    init(
        title: String,
        data: [HealthData],
        valueKey: KeyPath<HealthData, Int?>,
        unit: String,
        timeUnit: Calendar.Component
    ) {
        self.title = title
        self.data = data
        self.valueKey = valueKey
        self.unit = unit
        self.timeUnit = timeUnit
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            
            Chart(data) { item in
                LineMark(
                    x: .value("시간", item.date),
                    y: .value("값", item[keyPath: valueKey] ?? 0)
                )
                .foregroundStyle(.blue)
            }
            .frame(height: 200)
            .chartXAxis {
                AxisMarks(values: .stride(by: timeUnit)) { value in
                    AxisGridLine()
                    AxisValueLabel(format: timeUnit == .hour ? .dateTime.hour() : .dateTime.day())
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading)
            }
        }
        .padding()
        .background(Color.gray.opacity(0.1))
        .cornerRadius(10)
    }
} 

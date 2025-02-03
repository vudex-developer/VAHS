import SwiftUI

struct SleepInputView: View {
    @ObservedObject var vaHealthManager: VAHealthKitManager
    @State private var sleepHours: Double = 7.0
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationView {
            Form {
                Section("수면 시간 입력") {
                    VStack {
                        Text("\(Int(sleepHours))시간 \(Int((sleepHours.truncatingRemainder(dividingBy: 1) * 60).rounded()))분")
                            .font(.title2)
                            .padding()
                        
                        Slider(value: $sleepHours, in: 0...12, step: 0.25)
                    }
                }
            }
            .navigationTitle("수면 시간")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("취소") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("저장") {
                        Task {
                            await vaHealthManager.updateSleepHours(sleepHours)
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

#Preview {
    SleepInputView(vaHealthManager: VAHealthKitManager())
} 
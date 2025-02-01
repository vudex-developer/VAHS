import SwiftUI

struct SleepInputView: View {
    @Environment(\.presentationMode) var presentationMode
    @ObservedObject var vaHealthManager: VAHealthKitManager
    @State private var sleepHours: Double
    
    init(vaHealthManager: VAHealthKitManager) {
        self.vaHealthManager = vaHealthManager
        _sleepHours = State(initialValue: vaHealthManager.characterStatus.sleep)
    }
    
    var body: some View {
        NavigationView {
            VStack {
                HStack(spacing: 30) {
                    Button(action: {
                        if sleepHours > 0 {
                            sleepHours -= 0.5
                        }
                    }) {
                        Image(systemName: "minus.circle.fill")
                            .font(.title)
                            .foregroundColor(.blue)
                    }
                    
                    Text("\(String(format: "%.1f", sleepHours))시간")
                        .font(.title)
                    
                    Button(action: {
                        if sleepHours < 12 {
                            sleepHours += 0.5
                        }
                    }) {
                        Image(systemName: "plus.circle.fill")
                            .font(.title)
                            .foregroundColor(.blue)
                    }
                }
                .padding(.vertical, 30)
                
                Button("완료") {
                    Task {
                        await vaHealthManager.updateSleepHoursOnly(sleepHours)
                        presentationMode.wrappedValue.dismiss()
                    }
                }
                .font(.headline)
                .foregroundColor(.white)
                .padding()
                .background(Color.blue)
                .cornerRadius(10)
            }
            .navigationTitle("수면 시간")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("취소") {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            }
        }
    }
}

#Preview {
    SleepInputView(vaHealthManager: VAHealthKitManager())
} 
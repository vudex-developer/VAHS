import SwiftUI

struct UpdateView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vaHealthManager: VAHealthKitManager
    
    var body: some View {
        NavigationView {
            OverviewView(vaHealthManager: vaHealthManager)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("닫기") {
                            dismiss()
                        }
                    }
                }
        }
        .navigationViewStyle(.stack)
    }
}

#Preview {
    UpdateView(vaHealthManager: VAHealthKitManager())
} 
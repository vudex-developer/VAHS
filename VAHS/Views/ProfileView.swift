import SwiftUI

struct ProfileView: View {
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationView {
            List {
                Section(header: Text("개인 정보")) {
                    Text("이름: Luke")
                    Text("나이: 30")
                    Text("성별: 남성")
                }
                
                Section(header: Text("건강 정보")) {
                    Text("키: 175cm")
                    Text("체중: 70kg")
                    Text("혈액형: A형")
                }
                
                Section(header: Text("앱 설정")) {
                    Toggle("알림 설정", isOn: .constant(true))
                    Toggle("자동 업데이트", isOn: .constant(true))
                }
            }
            .navigationTitle("프로필")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("닫기") {
                        dismiss()
                    }
                }
            }
        }
    }
}

#Preview {
    ProfileView()
} 
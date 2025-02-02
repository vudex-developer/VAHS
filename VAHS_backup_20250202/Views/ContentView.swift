//
//  ContentView.swift
//  VAHS
//
//  Created by Luke Mac Mini on 1/30/25.
//

import SwiftUI
import HealthKit
import Charts
import ContactsUI

struct ContentView: View {
    @StateObject var vaHealthManager = VAHealthKitManager()
    
    var body: some View {
        TabView {
            OverviewView(vaHealthManager: vaHealthManager)
                .tabItem {
                    Image(systemName: "house.fill")
                    Text("홈")
                }
            
            TrendsView(vaHealthManager: vaHealthManager)
                .tabItem {
                    Image(systemName: "chart.xyaxis.line")
                    Text("변화추이")
                }
        }
        .task {
            do {
                try await vaHealthManager.requestAuthorization()
                await vaHealthManager.loadHealthData()
            } catch {
                print("건강 데이터 권한 요청 실패: \(error.localizedDescription)")
            }
        }
    }
    
    init() {
        // 네비게이션 타이틀 스타일 설정
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.titlePositionAdjustment = UIOffset(horizontal: 0, vertical: 0)
        
        // 타이틀 텍스트 스타일 설정
        appearance.titleTextAttributes = [
            .foregroundColor: UIColor.label,
            .font: UIFont.boldSystemFont(ofSize: 20)
        ]
        
        // 네비게이션 바 appearance 적용
        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
    }
}

#Preview {
    ContentView()
}

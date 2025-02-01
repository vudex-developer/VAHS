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
    @StateObject private var vaHealthManager: VAHealthKitManager
    @State private var showingError = false
    @State private var errorMessage = ""
    
    init() {
        _vaHealthManager = StateObject(wrappedValue: VAHealthKitManager())
    }
    
    var body: some View {
        NavigationView {
            TabView {
                // 개요 탭
                OverviewView(vaHealthManager: vaHealthManager)
                    .tabItem {
                        Label("개요", systemImage: "heart.text.square")
                    }
                
                // 변화 추이 탭
                TrendsView(vaHealthManager: vaHealthManager)
                    .tabItem {
                        Label("변화 추이", systemImage: "chart.xyaxis.line")
                    }
            }
            .navigationTitle("건강 데이터")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    ProfileImageView()
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("업데이트") {
                        Task {
                            do {
                                let calendar = Calendar.current
                                let endDate = Date()
                                let startDate = calendar.date(byAdding: .day, value: -7, to: endDate)!
                                
                                try await vaHealthManager.fetchHealthData(startDate: startDate, endDate: endDate)
                            } catch {
                                errorMessage = error.localizedDescription
                                showingError = true
                            }
                        }
                    }
                    .disabled(vaHealthManager.isLoading)
                }
            }
        }
        .task {
            // 앱 시작시 한 번만 데이터 로드
            do {
                let calendar = Calendar.current
                let endDate = Date()
                let startDate = calendar.date(byAdding: .day, value: -7, to: endDate)!
                try await vaHealthManager.fetchHealthData(startDate: startDate, endDate: endDate)
            } catch {
                errorMessage = error.localizedDescription
                showingError = true
            }
        }
    }
}

#Preview {
    ContentView()
}

//
//  ContentView.swift
//  VAHS
//
//  Created by Luke Mac Mini on 1/30/25.
//

import SwiftUI
import HealthKit
import Charts

struct ContentView: View {
    @ObservedObject var vaHealthManager: VAHealthKitManager
    @State private var selectedTab = 0
    
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                // 메인 콘텐츠
                TabView(selection: $selectedTab) {
                    CharacterStateView(vaHealthManager: vaHealthManager)
                        .tag(0)
                    
                    TrendsView(vaHealthManager: vaHealthManager)
                        .tag(1)
                }
                .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))
                .ignoresSafeArea()
                
                // 커스텀 탭바
                VStack(spacing: 0) {
                    Spacer()
                    
                    // 그라데이션 배경과 탭 버튼
                    ZStack {
                        // 그라데이션 배경
                        LinearGradient(
                            gradient: Gradient(colors: [Color.black.opacity(0), Color.black.opacity(0.5)]),
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 100)  // 높이 감소
                        
                        // 탭 버튼
                        HStack(spacing: 0) {
                            Spacer()
                            
                            // 캐릭터 탭
                            VStack(spacing: 4) {
                                Image(systemName: "face.smiling")
                                    .font(.system(size: 24))
                                Text("캐릭터")
                                    .font(.system(size: 12))
                            }
                            .foregroundColor(selectedTab == 0 ? .white : .gray)
                            .frame(height: 50)
                            .onTapGesture {
                                selectedTab = 0
                            }
                            .padding(.bottom, 20)  // 패딩 감소
                            
                            Spacer()
                            
                            // 변화추이 탭
                            VStack(spacing: 4) {
                                Image(systemName: "chart.line.uptrend.xyaxis")
                                    .font(.system(size: 24))
                                Text("변화추이")
                                    .font(.system(size: 12))
                            }
                            .foregroundColor(selectedTab == 1 ? .white : .gray)
                            .frame(height: 50)
                            .onTapGesture {
                                selectedTab = 1
                            }
                            .padding(.bottom, 20)  // 패딩 감소
                            
                            Spacer()
                        }
                    }
                }
                .edgesIgnoringSafeArea(.bottom)
            }
        }
    }
}

// 그래프 컴포넌트
struct GraphView: View {
    let title: String
    let data: [(date: Date, value: Double)]
    
    var body: some View {
        VStack(alignment: .leading) {
            Text(title)
                .font(.headline)
            if #available(iOS 16.0, *) {
                Chart(data.prefix(10), id: \.date) { item in
                    LineMark(
                        x: .value("시간", item.date),
                        y: .value("값", item.value)
                    )
                }
                .frame(height: 150)
            } else {
                // iOS 16 미만을 위한 대체 뷰
                Text("Charts는 iOS 16 이상에서 지원됩니다")
                    .foregroundColor(.secondary)
            }
        }
        .padding()
    }
}

#Preview {
    ContentView(vaHealthManager: VAHealthKitManager())
}

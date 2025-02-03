//
//  VAHSApp.swift
//  VAHS
//
//  Created by Luke Mac Mini on 1/30/25.
//

import SwiftUI

@main
struct VAHSApp: App {
    @StateObject private var vaHealthManager = VAHealthKitManager()
    
    var body: some Scene {
        WindowGroup {
            ContentView(vaHealthManager: vaHealthManager)
        }
    }
}

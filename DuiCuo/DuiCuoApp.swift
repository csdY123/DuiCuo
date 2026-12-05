//
//  DuiCuoApp.swift
//  DuiCuo
//
//  Created by ChenSenDa on 2026/12/4.
//

import SwiftUI

@main
struct DuiCuoApp: App {
    @State private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
        }
    }
}

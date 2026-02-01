//
//  meta_screenApp.swift
//  meta-screen
//
//  Created by Aaron Ong on 31/1/26.
//

import SwiftUI

@main
struct meta_screenApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            ContentView()
        }
    }
}

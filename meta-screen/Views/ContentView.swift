//
//  ContentView.swift
//  meta-screen
//
//  Created by Aaron Ong on 31/1/26.
//

import SwiftUI

struct ContentView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Meta Screen")
                .font(.title2)
            Text("Menu bar app is running.")
                .foregroundStyle(.secondary)
            Text("Use the menu bar icon to capture a region.")
                .foregroundStyle(.secondary)
            Text("Hotkey: Command + Shift + 2")
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 320)
    }
}

#Preview {
    ContentView()
}

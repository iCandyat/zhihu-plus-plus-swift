/*
 * Zhihu++ Swift - Free & Ad-Free Zhihu iOS client with Liquid Glass UI.
 * Copyright (C) 2024-2026, zly2006 <i@zly2006.me> and contributors.
 * SPDX-License-Identifier: AGPL-3.0-only
 */

import SwiftUI

@main
struct ZhihuPlusPlusApp: App {
    @State private var apiClient = ZhihuAPIClient()
    @State private var settingsStore = AppSettingsStore()
    @State private var speechPlayer = SpeechPlayerManager()

    var body: some Scene {
        WindowGroup {
            RootTabShellView()
                .environment(apiClient)
                .environment(settingsStore)
                .environment(speechPlayer)
        }
    }
}

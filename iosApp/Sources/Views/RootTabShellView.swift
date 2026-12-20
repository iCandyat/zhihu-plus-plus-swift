/*
 * Zhihu++ Swift - Free & Ad-Free Zhihu iOS client with Liquid Glass UI.
 * Copyright (C) 2024-2026, zly2006 <i@zly2006.me> and contributors.
 * SPDX-License-Identifier: AGPL-3.0-only
 */

import SwiftUI

enum MainAppTab: Hashable {
    case home
    case follow
    case daily
    case account
    case search
}

struct RootTabShellView: View {
    @Environment(ZhihuAPIClient.self) private var api
    @Environment(AppSettingsStore.self) private var settings
    @Environment(SpeechPlayerManager.self) private var speech

    @State private var selectedTab: MainAppTab = .home
    @State private var homePath = NavigationPath()
    @State private var followPath = NavigationPath()
    @State private var dailyPath = NavigationPath()
    @State private var accountPath = NavigationPath()
    @State private var searchPath = NavigationPath()
    @State private var searchQuery = ""

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("首页", systemImage: "house.fill", value: MainAppTab.home) {
                NavigationStack(path: $homePath) {
                    HomeFeedView(path: $homePath)
                        .zhihuRouteDestinations()
                }
            }

            Tab("关注", systemImage: "person.2.fill", value: MainAppTab.follow) {
                NavigationStack(path: $followPath) {
                    FollowFeedView()
                        .zhihuRouteDestinations()
                }
            }

            Tab("日报", systemImage: "newspaper.fill", value: MainAppTab.daily) {
                NavigationStack(path: $dailyPath) {
                    DailyStoriesView()
                        .zhihuRouteDestinations()
                }
            }

            Tab("我的", systemImage: "person.crop.circle.fill", value: MainAppTab.account) {
                NavigationStack(path: $accountPath) {
                    AccountAndSettingsView()
                        .zhihuRouteDestinations()
                }
            }

            Tab(value: MainAppTab.search, role: .search) {
                NavigationStack(path: $searchPath) {
                    SearchDiscoveryView(searchText: $searchQuery)
                        .zhihuRouteDestinations()
                }
            }
        }
        .searchable(text: $searchQuery, prompt: "搜索知乎问答、文章或直达 URL…")
        .tabViewStyle(.sidebarAdaptable)
        .tabBarMinimizeBehavior(settings.minimizeTabBarOnScroll ? .onScrollDown : .never)
        .speechBottomAccessory(speech: speech, onTapOpen: openRoute)
        .tint(settings.accentColor)
        .onOpenURL { url in
            if let route = ZhihuRoute.resolve(urlString: url.absoluteString) {
                openRoute(route)
            }
        }
    }

    private func openRoute(_ route: ZhihuRoute) {
        switch selectedTab {
        case .home:
            homePath.append(route)
        case .follow:
            followPath.append(route)
        case .daily:
            dailyPath.append(route)
        case .account:
            accountPath.append(route)
        case .search:
            searchPath.append(route)
        }
    }
}

extension View {
    @ViewBuilder
    func speechBottomAccessory(
        speech: SpeechPlayerManager,
        onTapOpen: @escaping (ZhihuRoute) -> Void
    ) -> some View {
        if #available(iOS 26.1, *) {
            self.tabViewBottomAccessory(isEnabled: speech.hasActiveSession) {
                SpeechAccessoryBar(speech: speech, onTapOpen: onTapOpen)
            }
        } else if speech.hasActiveSession {
            self.tabViewBottomAccessory {
                SpeechAccessoryBar(speech: speech, onTapOpen: onTapOpen)
            }
        } else {
            self
        }
    }

    func zhihuRouteDestinations() -> some View {
        navigationDestination(for: ZhihuRoute.self) { route in
            switch route {
            case .answer, .article, .pin, .dailyStory:
                ContentReaderView(route: route)
            case let .question(id, title):
                QuestionDetailView(questionID: id, fallbackTitle: title)
            case let .person(token, name):
                PersonProfileView(urlToken: token, fallbackName: name)
            }
        }
    }
}

/*
 * Zhihu++ Swift - Free & Ad-Free Zhihu iOS client with Liquid Glass UI.
 * Copyright (C) 2024-2026, zly2006 <i@zly2006.me> and contributors.
 * SPDX-License-Identifier: AGPL-3.0-only
 */

import SwiftUI

struct FollowFeedView: View {
    @Environment(ZhihuAPIClient.self) private var api
    @Environment(AppSettingsStore.self) private var settings

    @State private var cards: [ZhihuFeedCard] = []
    @State private var nextURL: String?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showLoginSheet = false

    var body: some View {
        Group {
            if !api.isLoggedIn {
                guestPromptView
            } else {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        if let errorMessage, cards.isEmpty {
                            VStack(spacing: 12) {
                                Text(errorMessage)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Button("重试") {
                                    Task { await reload() }
                                }
                                .buttonStyle(.glassProminent)
                            }
                            .padding(24)
                        }

                        ForEach(cards) { card in
                            NavigationLink(value: card.route) {
                                FeedCardRowView(
                                    card: card,
                                    accentColor: settings.accentColor,
                                    onToggleBookmark: { settings.toggleBookmark(card: $0) },
                                    isBookmarked: settings.isBookmarked(card.route)
                                )
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                if card.id == cards.last?.id, let nextURL, !isLoading {
                                    Task { await loadMore(url: nextURL) }
                                }
                            }
                        }

                        if isLoading {
                            ProgressView("正在同步关注动态…")
                                .padding(.vertical, 20)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .refreshable {
                    await reload()
                }
                .task {
                    if cards.isEmpty {
                        await reload()
                    }
                }
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("关注动态")
        .sheet(isPresented: $showLoginSheet) {
            LoginSheetView()
        }
    }

    private var guestPromptView: some View {
        VStack(spacing: 18) {
            Image(systemName: "person.2.wave.2.fill")
                .font(.system(size: 46))
                .foregroundStyle(settings.accentColor)

            Text("登录后查看关注的时间线")
                .font(.title3.weight(.bold))

            Text("支持内置网页登录或粘贴 Cookie（Keychain 加密保存，绝不外传）。未登录时您仍可无限制浏览首页、热榜、日报与搜索。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            Button {
                showLoginSheet = true
            } label: {
                Label("登录知乎账号", systemImage: "key.fill")
                    .padding(.horizontal, 10)
            }
            .buttonStyle(.glassProminent)
            .tint(settings.accentColor)
        }
        .padding(28)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding(24)
    }

    private func reload() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let page = try await api.fetchFollowFeed(nextURL: nil)
            cards = settings.filterFeed(page.items)
            nextURL = page.nextURL
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadMore(url: String) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            let page = try await api.fetchFollowFeed(nextURL: url)
            cards.append(contentsOf: settings.filterFeed(page.items))
            nextURL = page.nextURL
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct DailyStoriesView: View {
    @Environment(ZhihuAPIClient.self) private var api
    @Environment(AppSettingsStore.self) private var settings

    @State private var sections: [ZhihuDailySection] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                if let errorMessage, sections.isEmpty {
                    VStack(spacing: 12) {
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button("重试") {
                            Task { await reload() }
                        }
                        .buttonStyle(.glassProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(24)
                }

                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 12) {
                        LiquidGlassTagPill(
                            text: ZhihuFormatters.dailyDateTitle(section.dateString),
                            systemImage: "calendar",
                            tint: settings.accentColor
                        )

                        ForEach(section.stories) { story in
                            NavigationLink(value: ZhihuRoute.dailyStory(id: story.id, title: story.title)) {
                                dailyRow(story: story)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !sections.isEmpty {
                    Button {
                        Task { await loadPreviousDay() }
                    } label: {
                        HStack {
                            Spacer()
                            if isLoading {
                                ProgressView()
                            } else {
                                Label("加载前一天日报", systemImage: "clock.arrow.circlepath")
                                    .font(.subheadline.weight(.semibold))
                            }
                            Spacer()
                        }
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.glass)
                    .disabled(isLoading)
                } else if isLoading {
                    ProgressView("正在加载知乎日报…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("知乎日报")
        .refreshable {
            await reload()
        }
        .task {
            if sections.isEmpty {
                await reload()
            }
        }
    }

    private func dailyRow(story: ZhihuDailyStory) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text(story.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if !story.hint.isEmpty {
                    Text(story.hint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 4)

            if let img = story.imageURL, let url = URL(string: img) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Rectangle().fill(.quaternary)
                    }
                }
                .frame(width: 78, height: 78)
                .clipShape(.rect(cornerRadius: 14))
            }
        }
        .padding(14)
        .background(.regularMaterial, in: .rect(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(.white.opacity(0.14), lineWidth: 0.6)
        )
    }

    private func reload() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let latest = try await api.fetchDailyLatest()
            sections = [latest]
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadPreviousDay() async {
        guard !isLoading, let lastDate = sections.last?.dateString, !lastDate.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            let prev = try await api.fetchDailyBefore(dateString: lastDate)
            if !sections.contains(where: { $0.dateString == prev.dateString }) {
                sections.append(prev)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

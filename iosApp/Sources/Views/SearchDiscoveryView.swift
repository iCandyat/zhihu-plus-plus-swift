/*
 * Zhihu++ Swift - Free & Ad-Free Zhihu iOS client with Liquid Glass UI.
 * Copyright (C) 2024-2026, zly2006 <i@zly2006.me> and contributors.
 * SPDX-License-Identifier: AGPL-3.0-only
 */

import SwiftUI

struct SearchDiscoveryView: View {
    @Environment(ZhihuAPIClient.self) private var api
    @Environment(AppSettingsStore.self) private var settings

    @Binding var searchText: String

    @State private var hotQueries: [String] = []
    @State private var results: [ZhihuFeedCard] = []
    @State private var nextURL: String?
    @State private var sortOption: String = ""
    @State private var contentType: String = ""
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    discoverySuggestions
                } else {
                    filterChipsBar

                    if let errorMessage, results.isEmpty {
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 20)
                    }

                    ForEach(results) { card in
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
                            if card.id == results.last?.id, let nextURL, !isLoading {
                                Task { await loadMore(url: nextURL) }
                            }
                        }
                    }

                    if isLoading {
                        ProgressView("正在检索知乎全站内容…")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("搜索")
        .onSubmit(of: .search) {
            Task { await executeSearch() }
        }
        .task {
            if hotQueries.isEmpty {
                hotQueries = await api.fetchHotSearchQueries()
            }
        }
    }

    private var filterChipsBar: some View {
        GlassEffectContainer(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Menu {
                        Picker("排序", selection: $sortOption) {
                            Text("综合排序").tag("")
                            Text("最多赞同").tag("upvoted_count")
                            Text("最新发布").tag("created_time")
                        }
                    } label: {
                        Label(sortLabel, systemImage: "arrow.up.arrow.down")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .glassEffect(.regular.interactive(true), in: .capsule)
                    }

                    Menu {
                        Picker("类型", selection: $contentType) {
                            Text("全部内容").tag("")
                            Text("仅看回答").tag("answer")
                            Text("仅看文章").tag("article")
                        }
                    } label: {
                        Label(typeLabel, systemImage: "line.3.horizontal.decrease.circle")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .glassEffect(.regular.interactive(true), in: .capsule)
                    }

                    Button {
                        Task { await executeSearch() }
                    } label: {
                        Label("搜索", systemImage: "magnifyingglass")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(settings.accentColor)
                }
            }
        }
        .onChange(of: sortOption) { _, _ in
            Task { await executeSearch() }
        }
        .onChange(of: contentType) { _, _ in
            Task { await executeSearch() }
        }
    }

    private var discoverySuggestions: some View {
        VStack(alignment: .leading, spacing: 20) {
            // 直达链接解析框
            if let clipRoute = ZhihuRoute.resolve(urlString: searchText) {
                NavigationLink(value: clipRoute) {
                    Label("直接打开知乎链接 (\(clipRoute.badgeLabel))", systemImage: "link.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
            }

            if !settings.searchHistory.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("搜索历史")
                            .font(.headline)
                        Spacer()
                        Button("清空") {
                            settings.searchHistory.removeAll()
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                        ForEach(settings.searchHistory, id: \.self) { item in
                            Button {
                                searchText = item
                                Task { await executeSearch() }
                            } label: {
                                Text(item)
                                    .font(.footnote.weight(.medium))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .padding(.horizontal, 10)
                                    .glassEffect(.regular.interactive(true), in: .capsule)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if !hotQueries.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Label("全站热搜", systemImage: "sparkles")
                        .font(.headline)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(Array(hotQueries.prefix(16).enumerated()), id: \.offset) { idx, word in
                            Button {
                                searchText = word
                                Task { await executeSearch() }
                            } label: {
                                HStack(spacing: 8) {
                                    Text("\(idx + 1)")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(idx < 3 ? .orange : .secondary)
                                        .frame(width: 18)
                                    Text(word)
                                        .font(.subheadline)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(10)
                                .background(.regularMaterial, in: .rect(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var sortLabel: String {
        switch sortOption {
        case "upvoted_count": "最多赞同"
        case "created_time": "最新发布"
        default: "综合排序"
        }
    }

    private var typeLabel: String {
        switch contentType {
        case "answer": "仅看回答"
        case "article": "仅看文章"
        default: "全部内容"
        }
    }

    private func executeSearch() async {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !isLoading else { return }

        if let directRoute = ZhihuRoute.resolve(urlString: q) {
            results = [
                ZhihuFeedCard(
                    id: directRoute.id,
                    title: "直达链接：\(q)",
                    excerpt: "点击直接打开对应的知乎\(directRoute.badgeLabel)",
                    author: nil,
                    voteupCount: 0,
                    commentCount: 0,
                    createdTime: nil,
                    thumbnailURL: nil,
                    isPaidContent: false,
                    isAd: false,
                    heatText: nil,
                    rank: nil,
                    route: directRoute
                ),
            ]
            return
        }

        settings.recordSearchQuery(q)
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let page = try await api.searchContent(query: q, sort: sortOption, contentType: contentType, nextURL: nil)
            results = settings.filterFeed(page.items)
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
            let page = try await api.searchContent(query: searchText, sort: sortOption, contentType: contentType, nextURL: url)
            results.append(contentsOf: settings.filterFeed(page.items))
            nextURL = page.nextURL
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

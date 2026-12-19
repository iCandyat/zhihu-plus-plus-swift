/*
 * Zhihu++ Swift - Free & Ad-Free Zhihu iOS client with Liquid Glass UI.
 * Copyright (C) 2024-2026, zly2006 <i@zly2006.me> and contributors.
 * SPDX-License-Identifier: AGPL-3.0-only
 */

import SwiftUI

struct HomeFeedView: View {
    @Environment(ZhihuAPIClient.self) private var api
    @Environment(AppSettingsStore.self) private var settings

    @Binding var path: NavigationPath

    enum SectionMode: String, CaseIterable, Identifiable {
        case recommend = "推荐"
        case hotList = "热榜"

        var id: String { rawValue }
    }

    @State private var selectedSection: SectionMode = .recommend
    @State private var cards: [ZhihuFeedCard] = []
    @State private var hotCards: [ZhihuFeedCard] = []
    @State private var nextURL: String?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var candidateKeywordCard: ZhihuFeedCard?
    @Namespace private var sectionNamespace

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                liquidSectionBar
                    .padding(.top, 4)

                if let errorMessage, activeCards.isEmpty {
                    errorBanner(message: errorMessage)
                }

                ForEach(activeCards) { card in
                    NavigationLink(value: card.route) {
                        FeedCardRowView(
                            card: card,
                            accentColor: settings.accentColor,
                            onBlockAuthor: { name in
                                if !settings.blockedAuthorNames.contains(name) {
                                    settings.blockedAuthorNames.append(name)
                                    applyLocalFilters()
                                }
                            },
                            onExtractKeywords: { target in
                                candidateKeywordCard = target
                            },
                            onToggleBookmark: { target in
                                settings.toggleBookmark(card: target)
                            },
                            isBookmarked: settings.isBookmarked(card.route)
                        )
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if selectedSection == .recommend,
                           card.id == cards.last?.id,
                           let nextURL,
                           !isLoading
                        {
                            Task { await loadMoreRecommend(url: nextURL) }
                        }
                    }
                }

                if isLoading {
                    ProgressView("正在为您净化加载…")
                        .padding(.vertical, 20)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("知乎++")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Picker("推荐源", selection: Bindable(settings).recommendationModeRaw) {
                        ForEach(RecommendationSourceMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode.rawValue)
                        }
                    }
                } label: {
                    Label(settings.recommendationMode.rawValue, systemImage: "sparkles")
                        .font(.footnote.weight(.medium))
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 6) {
                    if settings.filteredCount > 0 {
                        Text("已净 \(settings.filteredCount)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(settings.accentColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .glassEffect(.regular.tint(settings.accentColor.opacity(0.18)), in: .capsule)
                    }
                    Button {
                        Task { await reloadCurrentSection() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
        .refreshable {
            await reloadCurrentSection()
        }
        .task {
            if cards.isEmpty {
                await reloadCurrentSection()
            }
        }
        .onChange(of: selectedSection) { _, _ in
            if activeCards.isEmpty {
                Task { await reloadCurrentSection() }
            }
        }
        .onChange(of: settings.recommendationModeRaw) { _, _ in
            if selectedSection == .recommend {
                Task { await reloadCurrentSection() }
            }
        }
        .sheet(item: $candidateKeywordCard) { target in
            KeywordExtractionSheet(card: target) { selectedWords in
                for word in selectedWords where !settings.blockedKeywords.contains(word) {
                    settings.blockedKeywords.append(word)
                }
                applyLocalFilters()
            }
            .presentationDetents([.medium])
        }
    }

    private var activeCards: [ZhihuFeedCard] {
        selectedSection == .recommend ? cards : hotCards
    }

    /// 液态玻璃分段胶囊切换器（`GlassEffectContainer` + `glassEffectID` 动态融合过渡）
    private var liquidSectionBar: some View {
        GlassEffectContainer(spacing: 16) {
            HStack(spacing: 10) {
                ForEach(SectionMode.allCases) { mode in
                    let isSelected = selectedSection == mode
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            selectedSection = mode
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: mode == .recommend ? "wand.and.stars" : "flame.fill")
                                .font(.footnote.weight(.semibold))
                            Text(mode.rawValue)
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(isSelected ? .white : .primary)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .glassEffect(
                            isSelected
                                ? .regular.tint(settings.accentColor).interactive(true)
                                : .regular.interactive(true),
                            in: .capsule
                        )
                        .glassEffectID("home-section-\(mode.rawValue)", in: sectionNamespace)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
        }
    }

    private func errorBanner(message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.largeTitle)
                .foregroundStyle(.orange)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("重新加载") {
                Task { await reloadCurrentSection() }
            }
            .buttonStyle(.glassProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private func applyLocalFilters() {
        cards = settings.filterFeed(cards)
        hotCards = settings.filterFeed(hotCards)
    }

    private func reloadCurrentSection() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            switch selectedSection {
            case .recommend:
                let page = try await api.fetchHomeFeed(nextURL: nil, mode: settings.recommendationMode)
                let filtered = settings.filterFeed(page.items)
                cards = deduplicate(filtered)
                nextURL = page.nextURL
            case .hotList:
                let list = try await api.fetchHotList()
                hotCards = settings.filterFeed(list)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadMoreRecommend(url: String) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            let page = try await api.fetchHomeFeed(nextURL: url, mode: settings.recommendationMode)
            let filtered = settings.filterFeed(page.items)
            cards = deduplicate(cards + filtered)
            nextURL = page.nextURL
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deduplicate(_ list: [ZhihuFeedCard]) -> [ZhihuFeedCard] {
        var seen = Set<String>()
        var output: [ZhihuFeedCard] = []
        for item in list {
            if seen.insert(item.route.id).inserted {
                output.append(item)
            }
        }
        return output
    }
}

struct KeywordExtractionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let card: ZhihuFeedCard
    let onConfirm: ([String]) -> Void

    @State private var candidates: [String] = []
    @State private var selected: Set<String> = []

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("从当前内容中智能提取高频候选词，勾选后立即加入本地屏蔽词库：")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if candidates.isEmpty {
                    ContentUnavailableView("未提取到足够词汇", systemImage: "text.magnifyingglass")
                } else {
                    FlowTagsGrid(items: candidates, selected: $selected)
                }

                Spacer()
            }
            .padding(20)
            .navigationTitle("智能抽词屏蔽")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("屏蔽 (\(selected.count))") {
                        onConfirm(Array(selected))
                        dismiss()
                    }
                    .disabled(selected.isEmpty)
                }
            }
            .task {
                candidates = AISummaryService.extractLocalKeywords(from: "\(card.title)\n\(card.excerpt)", limit: 12)
            }
        }
    }
}

struct FlowTagsGrid: View {
    let items: [String]
    @Binding var selected: Set<String>

    private let columns = [GridItem(.adaptive(minimum: 92), spacing: 10)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(items, id: \.self) { word in
                let isSelected = selected.contains(word)
                Button {
                    if isSelected {
                        selected.remove(word)
                    } else {
                        selected.insert(word)
                    }
                } label: {
                    Text(word)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(isSelected ? .white : .primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 10)
                        .glassEffect(
                            isSelected ? .regular.tint(.red).interactive(true) : .regular.interactive(true),
                            in: .capsule
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

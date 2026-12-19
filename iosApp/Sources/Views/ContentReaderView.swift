/*
 * Zhihu++ Swift - Free & Ad-Free Zhihu iOS client with Liquid Glass UI.
 * Copyright (C) 2024-2026, zly2006 <i@zly2006.me> and contributors.
 * SPDX-License-Identifier: AGPL-3.0-only
 */

import Photos
import SwiftUI
import UIKit

struct ContentReaderView: View {
    @Environment(ZhihuAPIClient.self) private var api
    @Environment(AppSettingsStore.self) private var settings
    @Environment(SpeechPlayerManager.self) private var speech

    let initialRoute: ZhihuRoute

    @State private var activeRoute: ZhihuRoute
    @State private var detail: ZhihuArticleDetail?
    @State private var blocks: [HTMLContentParser.Block] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    @State private var aiSummary: AISummaryService.SummaryResult?
    @State private var isSummarizing = false
    @State private var showCommentsSheet = false
    @State private var previewImageURL: URL?
    @State private var toastMessage: String?
    @State private var isImmersive = false
    @Namespace private var actionDockNamespace

    init(route: ZhihuRoute) {
        self.initialRoute = route
        self._activeRoute = State(initialValue: route)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let detail {
                        headerSection(detail: detail)

                        if let aiSummary {
                            aiSummaryCard(summary: aiSummary)
                        }

                        if detail.isPaidContent {
                            HStack(spacing: 8) {
                                Image(systemName: "lock.trianglebadge.exclamationmark.fill")
                                    .foregroundStyle(.orange)
                                Text("该内容含盐选付费段落，仅展示知乎公开预览部分。")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(12)
                            .glassEffect(.regular.tint(.orange.opacity(0.18)), in: .rect(cornerRadius: 14))
                        }

                        ForEach(blocks) { block in
                            renderBlock(block)
                        }

                        footerMeta(detail: detail)
                    } else if isLoading {
                        ProgressView("正在解析无水印正文…")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 80)
                    } else if let errorMessage {
                        VStack(spacing: 12) {
                            Image(systemName: "wifi.exclamationmark")
                                .font(.largeTitle)
                                .foregroundStyle(.orange)
                            Text(errorMessage)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Button("重试") {
                                Task { await loadContent(for: activeRoute) }
                            }
                            .buttonStyle(.glassProminent)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(36)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 110)
            }
            .contentShape(.rect)
            .onTapGesture(count: 2) {
                Task { await toggleUpvote() }
            }

            if let detail, !isImmersive {
                floatingLiquidGlassDock(detail: detail)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if let toastMessage {
                Text(toastMessage)
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .glassEffect(.regular.tint(settings.accentColor.opacity(0.25)), in: .capsule)
                    .padding(.bottom, 84)
                    .transition(.opacity)
            }
        }
        .background(Color(.systemBackground))
        .navigationTitle(detail?.route.badgeLabel ?? activeRoute.badgeLabel)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 8) {
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            isImmersive.toggle()
                        }
                    } label: {
                        Image(systemName: isImmersive ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    }

                    Menu {
                        if let detail {
                            Button {
                                toggleBookmark(detail: detail)
                            } label: {
                                Label(
                                    settings.isBookmarked(detail.route) ? "取消本地收藏" : "加入本地收藏",
                                    systemImage: settings.isBookmarked(detail.route) ? "bookmark.slash" : "bookmark"
                                )
                            }

                            Button {
                                copyMarkdown(detail: detail)
                            } label: {
                                Label("复制 Markdown 全文", systemImage: "doc.on.doc")
                            }

                            if let shareURL = detail.route.shareURL {
                                ShareLink(item: shareURL) {
                                    Label("分享原链接", systemImage: "square.and.arrow.up")
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .task(id: activeRoute) {
            await loadContent(for: activeRoute)
        }
        .sheet(isPresented: $showCommentsSheet) {
            if let detail {
                CommentsSheetView(route: detail.route, totalCount: detail.commentCount)
                    .presentationDetents([.medium, .large])
            }
        }
        .fullScreenCover(item: Binding(
            get: { previewImageURL.map { IdentifiableURL(url: $0) } },
            set: { previewImageURL = $0?.url }
        )) { item in
            WatermarkFreeImageViewer(url: item.url)
        }
    }

    // MARK: - Header & Body Blocks

    private func headerSection(detail: ZhihuArticleDetail) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let qID = detail.questionID {
                NavigationLink(value: ZhihuRoute.question(id: qID, title: detail.title)) {
                    HStack(alignment: .top, spacing: 8) {
                        Text(detail.title)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 2)
                        Image(systemName: "chevron.right.circle.fill")
                            .font(.title3)
                            .foregroundStyle(settings.accentColor)
                    }
                }
                .buttonStyle(.plain)
            } else {
                Text(detail.title)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)
            }

            if !detail.topics.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(detail.topics, id: \.self) { topic in
                            LiquidGlassTagPill(text: topic, tint: settings.accentColor)
                        }
                    }
                }
            }

            HStack(spacing: 12) {
                if !detail.author.urlToken.isEmpty {
                    NavigationLink(value: ZhihuRoute.person(urlToken: detail.author.urlToken, name: detail.author.name)) {
                        authorBadgeRow(author: detail.author)
                    }
                    .buttonStyle(.plain)
                } else {
                    authorBadgeRow(author: detail.author)
                }
                Spacer()
            }
            .padding(12)
            .background(.regularMaterial, in: .rect(cornerRadius: 16))
        }
    }

    private func authorBadgeRow(author: ZhihuAuthor) -> some View {
        HStack(spacing: 10) {
            AvatarView(urlString: author.avatarURL, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(author.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    if let badge = author.badgeTitle {
                        Text(badge)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(settings.accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(settings.accentColor.opacity(0.14), in: .capsule)
                    }
                }
                if !author.headline.isEmpty {
                    Text(author.headline)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private func aiSummaryCard(summary: AISummaryService.SummaryResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(
                    summary.poweredByLLM ? "AI 大模型深度总结" : "端侧智能速览摘要",
                    systemImage: "sparkles"
                )
                .font(.subheadline.weight(.bold))
                .foregroundStyle(settings.accentColor)

                Spacer()

                Button {
                    withAnimation { aiSummary = nil }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Text(summary.overview)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)

            ForEach(summary.keyPoints, id: \.self) { point in
                HStack(alignment: .top, spacing: 6) {
                    Text("•")
                        .foregroundStyle(settings.accentColor)
                        .fontWeight(.bold)
                    Text(point)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            if !summary.keywords.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(summary.keywords, id: \.self) { kw in
                            Text("#\(kw)")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(.quaternary.opacity(0.6), in: .capsule)
                        }
                    }
                }
            }
        }
        .padding(16)
        .glassEffect(.regular.tint(settings.accentColor.opacity(0.16)), in: .rect(cornerRadius: 20))
    }

    @ViewBuilder
    private func renderBlock(_ block: HTMLContentParser.Block) -> some View {
        switch block.kind {
        case let .heading(level, text):
            Text(text)
                .font(level <= 2 ? .title3.weight(.bold) : .headline.weight(.semibold))
                .padding(.top, 6)
                .textSelection(.enabled)

        case let .paragraph(text):
            Text(text)
                .font(.system(size: settings.readerFontSize))
                .lineSpacing(settings.readerLineSpacing)
                .foregroundStyle(.primary)
                .textSelection(.enabled)

        case let .quote(text):
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(settings.accentColor)
                    .frame(width: 3.5)
                Text(text)
                    .font(.system(size: max(14, settings.readerFontSize - 1)))
                    .foregroundStyle(.secondary)
                    .lineSpacing(settings.readerLineSpacing * 0.8)
                    .textSelection(.enabled)
            }
            .padding(.vertical, 4)

        case let .code(code):
            ScrollView(.horizontal, showsIndicators: true) {
                Text(code)
                    .font(.system(.footnote, design: .monospaced))
                    .padding(12)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 12))

        case let .image(url, caption):
            VStack(spacing: 6) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case let .success(image):
                        image
                            .resizable()
                            .scaledToFit()
                            .clipShape(.rect(cornerRadius: 14))
                            .onTapGesture {
                                previewImageURL = url
                            }
                    case .failure:
                        Label("图片加载失败", systemImage: "photo.badge.exclamationmark")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(20)
                            .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 12))
                    default:
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(28)
                            .background(.quaternary.opacity(0.3), in: .rect(cornerRadius: 12))
                    }
                }
                if let caption, !caption.isEmpty {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

        case .divider:
            Divider().padding(.vertical, 6)
        }
    }

    private func footerMeta(detail: ZhihuArticleDetail) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider().padding(.vertical, 6)
            HStack(spacing: 12) {
                if let updated = detail.updatedTime ?? detail.createdTime {
                    Text("编辑于 \(ZhihuFormatters.relativeTime(updated))")
                }
                if let ip = detail.ipInfo, !ip.isEmpty {
                    Text(ip)
                }
            }
            .font(.caption)
            .foregroundStyle(.tertiary)
        }
    }

    // MARK: - Liquid Glass Floating Action Dock

    private func floatingLiquidGlassDock(detail: ZhihuArticleDetail) -> some View {
        GlassEffectContainer(spacing: 14) {
            HStack(spacing: 10) {
                // 赞同按钮
                Button {
                    Task { await toggleUpvote() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: detail.votingState == 1 ? "hand.thumbsup.fill" : "hand.thumbsup")
                        Text(ZhihuFormatters.compactCount(detail.voteupCount))
                            .font(.footnote.weight(.bold))
                    }
                    .foregroundStyle(detail.votingState == 1 ? .white : .primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .glassEffect(
                        detail.votingState == 1
                            ? .regular.tint(settings.accentColor).interactive(true)
                            : .regular.interactive(true),
                        in: .capsule
                    )
                    .glassEffectID("dock-vote", in: actionDockNamespace)
                }
                .buttonStyle(.plain)

                // 评论面板按钮
                Button {
                    showCommentsSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "bubble.left.and.bubble.right")
                        Text(ZhihuFormatters.compactCount(detail.commentCount))
                            .font(.footnote.weight(.semibold))
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .glassEffect(.regular.interactive(true), in: .capsule)
                    .glassEffectID("dock-comments", in: actionDockNamespace)
                }
                .buttonStyle(.plain)

                // AI 总结按钮
                Button {
                    Task { await runAISummary(detail: detail) }
                } label: {
                    Group {
                        if isSummarizing {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "sparkles")
                        }
                    }
                    .frame(width: 20, height: 20)
                    .padding(10)
                    .glassEffect(
                        aiSummary != nil
                            ? .regular.tint(settings.accentColor).interactive(true)
                            : .regular.interactive(true),
                        in: .circle
                    )
                    .glassEffectID("dock-ai", in: actionDockNamespace)
                }
                .buttonStyle(.plain)
                .disabled(isSummarizing)

                // 语音朗读按钮
                Button {
                    let plain = HTMLContentParser.stripTags(detail.htmlContent)
                    speech.speak(title: detail.title, author: detail.author.name, plainText: plain, route: detail.route)
                    showToast("已开始朗读全文")
                } label: {
                    Image(systemName: "headphones")
                        .frame(width: 20, height: 20)
                        .padding(10)
                        .glassEffect(.regular.interactive(true), in: .circle)
                        .glassEffectID("dock-tts", in: actionDockNamespace)
                }
                .buttonStyle(.plain)

                // 下一回答快捷切换
                if let nextID = detail.nextAnswerIDs.first {
                    Button {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            aiSummary = nil
                            activeRoute = .answer(id: nextID, questionTitle: detail.title)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("下一答")
                                .font(.caption.weight(.bold))
                            Image(systemName: "arrow.right")
                                .font(.caption.weight(.bold))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .glassEffect(.regular.tint(settings.accentColor.opacity(0.24)).interactive(true), in: .capsule)
                        .glassEffectID("dock-next", in: actionDockNamespace)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Actions

    private func loadContent(for route: ZhihuRoute) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let loaded = try await api.fetchArticleOrAnswerDetail(route: route)
            detail = loaded
            blocks = HTMLContentParser.parseBlocks(from: loaded.htmlContent)
            settings.recordHistory(
                title: loaded.title,
                subtitle: "\(loaded.author.name) · \(loaded.route.badgeLabel)",
                route: loaded.route
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func toggleUpvote() async {
        guard var current = detail else { return }
        let targetUp = current.votingState != 1
        if !api.isLoggedIn {
            current.votingState = targetUp ? 1 : 0
            current.voteupCount += targetUp ? 1 : -1
            detail = current
            showToast(targetUp ? "已在本地标记赞同（登录可同步至知乎）" : "已取消本地赞同")
            return
        }
        do {
            let newCount = try await api.voteContent(route: current.route, upvote: targetUp)
            current.votingState = targetUp ? 1 : 0
            current.voteupCount = newCount
            detail = current
        } catch {
            showToast(error.localizedDescription)
        }
    }

    private func runAISummary(detail: ZhihuArticleDetail) async {
        isSummarizing = true
        defer { isSummarizing = false }
        let plain = HTMLContentParser.stripTags(detail.htmlContent)
        let summary = await AISummaryService.summarize(
            title: detail.title,
            plainText: plain,
            endpoint: settings.aiEndpoint,
            apiKey: settings.aiApiKey,
            modelName: settings.aiModelName
        )
        withAnimation(.spring(response: 0.35)) {
            aiSummary = summary
        }
    }

    private func toggleBookmark(detail: ZhihuArticleDetail) {
        let card = ZhihuFeedCard(
            id: detail.route.id,
            title: detail.title,
            excerpt: String(HTMLContentParser.stripTags(detail.htmlContent).prefix(120)),
            author: detail.author,
            voteupCount: detail.voteupCount,
            commentCount: detail.commentCount,
            createdTime: detail.createdTime,
            thumbnailURL: nil,
            isPaidContent: detail.isPaidContent,
            isAd: false,
            heatText: nil,
            rank: nil,
            route: detail.route
        )
        settings.toggleBookmark(card: card)
        showToast(settings.isBookmarked(detail.route) ? "已加入本地收藏" : "已移出本地收藏")
    }

    private func copyMarkdown(detail: ZhihuArticleDetail) {
        var md = "# \(detail.title)\n\n"
        md += "> 作者：**\(detail.author.name)**"
        if !detail.author.headline.isEmpty {
            md += "（\(detail.author.headline)）"
        }
        if let url = detail.route.shareURL {
            md += "\n> 原文：\(url.absoluteString)"
        }
        md += "\n\n---\n\n"
        for block in blocks {
            switch block.kind {
            case let .heading(level, text):
                md += String(repeating: "#", count: min(6, max(1, level))) + " \(text)\n\n"
            case let .paragraph(text):
                md += "\(text)\n\n"
            case let .quote(text):
                md += "> \(text)\n\n"
            case let .code(code):
                md += "```\n\(code)\n```\n\n"
            case let .image(url, caption):
                md += "![\(caption ?? "图片")](\(url.absoluteString))\n\n"
            case .divider:
                md += "---\n\n"
            }
        }
        UIPasteboard.general.string = md
        showToast("已复制 Markdown 到剪贴板")
    }

    private func showToast(_ text: String) {
        withAnimation { toastMessage = text }
        Task {
            try? await Task.sleep(for: .seconds(2.2))
            if toastMessage == text {
                withAnimation { toastMessage = nil }
            }
        }
    }
}

private struct IdentifiableURL: Identifiable {
    var id: String { url.absoluteString }
    let url: URL
}

/// 无水印原图查看与保存到系统相册
struct WatermarkFreeImageViewer: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL

    @State private var scale: CGFloat = 1.0
    @State private var saveStatus: String?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()

            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(scale)
                        .gesture(
                            MagnifyGesture()
                                .onChanged { value in
                                    scale = max(1.0, min(4.0, value.magnification))
                                }
                                .onEnded { _ in
                                    withAnimation(.spring) {
                                        if scale < 1.1 { scale = 1.0 }
                                    }
                                }
                        )
                        .onTapGesture(count: 2) {
                            withAnimation(.spring) {
                                scale = scale > 1.2 ? 1.0 : 2.2
                            }
                        }
                } else {
                    ProgressView().tint(.white)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack {
                HStack {
                    if let saveStatus {
                        Text(saveStatus)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .glassEffect(.regular, in: .capsule)
                    }
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.headline)
                            .padding(10)
                    }
                    .buttonStyle(.glass)
                }
                .padding()

                Spacer()

                GlassEffectContainer(spacing: 16) {
                    HStack(spacing: 14) {
                        Button {
                            Task { await saveOriginalImage() }
                        } label: {
                            Label("保存无水印原图", systemImage: "arrow.down.to.line")
                                .padding(.horizontal, 10)
                        }
                        .buttonStyle(.glassProminent)

                        ShareLink(item: url) {
                            Label("分享", systemImage: "square.and.arrow.up")
                                .padding(.horizontal, 8)
                        }
                        .buttonStyle(.glass)
                    }
                }
                .padding(.bottom, 32)
            }
        }
    }

    private func saveOriginalImage() async {
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            guard let uiImage = UIImage(data: data) else {
                saveStatus = "图片解码失败"
                return
            }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                saveStatus = "请在系统设置中允许访问相册"
                return
            }
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: uiImage)
            }
            saveStatus = "已保存无水印原图到相册"
        } catch {
            saveStatus = "保存失败：\(error.localizedDescription)"
        }
    }
}

/*
 * Zhihu++ Swift - Free & Ad-Free Zhihu iOS client with Liquid Glass UI.
 * Copyright (C) 2024-2026, zly2006 <i@zly2006.me> and contributors.
 * SPDX-License-Identifier: AGPL-3.0-only
 */

import SwiftUI

// MARK: - Question Detail & Answer Stream

struct QuestionDetailView: View {
    @Environment(ZhihuAPIClient.self) private var api
    @Environment(AppSettingsStore.self) private var settings

    let questionID: String
    let fallbackTitle: String?

    @State private var question: ZhihuQuestionDetail?
    @State private var answers: [ZhihuFeedCard] = []
    @State private var nextURL: String?
    @State private var sortOrder: String = "default"
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showDescription = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                questionHeader

                GlassEffectContainer(spacing: 12) {
                    HStack(spacing: 8) {
                        sortButton(title: "默认排序", order: "default")
                        sortButton(title: "按时间最新", order: "updated")
                        Spacer()
                    }
                }

                if let errorMessage, answers.isEmpty {
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 20)
                }

                ForEach(answers) { answer in
                    NavigationLink(value: answer.route) {
                        FeedCardRowView(
                            card: answer,
                            accentColor: settings.accentColor,
                            onToggleBookmark: { settings.toggleBookmark(card: $0) },
                            isBookmarked: settings.isBookmarked(answer.route)
                        )
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if answer.id == answers.last?.id, let nextURL, !isLoading {
                            Task { await loadMoreAnswers(url: nextURL) }
                        }
                    }
                }

                if isLoading {
                    ProgressView("正在加载回答列表…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("问题详情")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await loadQuestionAndAnswers()
        }
        .onChange(of: sortOrder) { _, _ in
            Task { await reloadAnswersOnly() }
        }
    }

    private var questionHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let topics = question?.topics, !topics.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(topics, id: \.self) { topic in
                            LiquidGlassTagPill(text: topic, tint: settings.accentColor)
                        }
                    }
                }
            }

            Text(question?.title ?? fallbackTitle ?? "知乎问题")
                .font(.title3.weight(.bold))

            if let question {
                HStack(spacing: 16) {
                    Label("\(ZhihuFormatters.compactCount(question.answerCount)) 回答", systemImage: "text.bubble")
                    Label("\(ZhihuFormatters.compactCount(question.followerCount)) 关注", systemImage: "star")
                    Label("\(ZhihuFormatters.compactCount(question.visitCount)) 浏览", systemImage: "eye")
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                let descText = HTMLContentParser.stripTags(question.detailHTML)
                if !descText.isEmpty {
                    Text(descText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(showDescription ? nil : 3)
                        .onTapGesture {
                            withAnimation { showDescription.toggle() }
                        }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: .rect(cornerRadius: 22))
    }

    private func sortButton(title: String, order: String) -> some View {
        let selected = sortOrder == order
        return Button {
            sortOrder = order
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(selected ? .white : .primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .glassEffect(
                    selected
                        ? .regular.tint(settings.accentColor).interactive(true)
                        : .regular.interactive(true),
                    in: .capsule
                )
        }
        .buttonStyle(.plain)
    }

    private func loadQuestionAndAnswers() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        async let detailTask = try? api.fetchQuestionDetail(questionID: questionID)
        do {
            let page = try await api.fetchQuestionAnswers(questionID: questionID, sortOrder: sortOrder, nextURL: nil)
            if let q = await detailTask {
                question = q
                settings.recordHistory(
                    title: q.title,
                    subtitle: "\(q.answerCount) 个回答 · 问题",
                    route: .question(id: questionID, title: q.title)
                )
            }
            answers = settings.filterFeed(page.items)
            nextURL = page.nextURL
        } catch {
            question = await detailTask
            errorMessage = error.localizedDescription
        }
    }

    private func reloadAnswersOnly() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await api.fetchQuestionAnswers(questionID: questionID, sortOrder: sortOrder, nextURL: nil)
            answers = settings.filterFeed(page.items)
            nextURL = page.nextURL
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadMoreAnswers(url: String) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await api.fetchQuestionAnswers(questionID: questionID, sortOrder: sortOrder, nextURL: url)
            answers.append(contentsOf: settings.filterFeed(page.items))
            nextURL = page.nextURL
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Comments Bottom Sheet

struct CommentsSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ZhihuAPIClient.self) private var api
    @Environment(AppSettingsStore.self) private var settings

    let route: ZhihuRoute
    let totalCount: Int

    @State private var comments: [ZhihuComment] = []
    @State private var nextURL: String?
    @State private var orderBy: String = "score"
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if let errorMessage, comments.isEmpty {
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                ForEach(comments) { comment in
                    VStack(alignment: .leading, spacing: 8) {
                        commentRow(comment: comment, isChild: false)

                        if !comment.childComments.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(comment.childComments) { child in
                                    commentRow(comment: child, isChild: true)
                                }
                            }
                            .padding(10)
                            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 12))
                            .padding(.leading, 36)
                        }
                    }
                    .padding(.vertical, 4)
                    .onAppear {
                        if comment.id == comments.last?.id, let nextURL, !isLoading {
                            Task { await loadMore(url: nextURL) }
                        }
                    }
                }

                if isLoading {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("评论 (\(ZhihuFormatters.compactCount(max(totalCount, comments.count))))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Picker("排序", selection: $orderBy) {
                        Text("精选").tag("score")
                        Text("最新").tag("ts")
                    }
                    .pickerStyle(.segmented)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .task {
                await reload()
            }
            .onChange(of: orderBy) { _, _ in
                Task { await reload() }
            }
        }
    }

    private func commentRow(comment: ZhihuComment, isChild: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            AvatarView(urlString: comment.author.avatarURL, size: isChild ? 22 : 30)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(comment.author.name)
                        .font(.footnote.weight(.semibold))
                    if let reply = comment.replyToAuthorName, !reply.isEmpty {
                        Image(systemName: "arrowtriangle.right.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(.tertiary)
                        Text(reply)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if comment.likeCount > 0 {
                        Label("\(comment.likeCount)", systemImage: "hand.thumbsup")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Text(comment.contentText)
                    .font(.subheadline)
                    .textSelection(.enabled)

                HStack(spacing: 8) {
                    Text(ZhihuFormatters.relativeTime(comment.createdTime))
                    if let ip = comment.ipInfo {
                        Text(ip)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.tertiary)
            }
        }
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let page = try await api.fetchComments(for: route, orderBy: orderBy, nextURL: nil)
            comments = page.items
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
            let page = try await api.fetchComments(for: route, orderBy: orderBy, nextURL: url)
            comments.append(contentsOf: page.items)
            nextURL = page.nextURL
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - User Profile View

struct PersonProfileView: View {
    @Environment(ZhihuAPIClient.self) private var api
    @Environment(AppSettingsStore.self) private var settings

    let urlToken: String
    let fallbackName: String?

    @State private var profile: ZhihuPersonProfile?
    @State private var answers: [ZhihuFeedCard] = []
    @State private var nextURL: String?
    @State private var sortBy: String = "voteups"
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let profile {
                    profileCard(profile: profile)
                }

                HStack {
                    Text("TA 的回答")
                        .font(.headline)
                    Spacer()
                    Picker("排序", selection: $sortBy) {
                        Text("按赞同").tag("voteups")
                        Text("按最新").tag("created")
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                }

                ForEach(answers) { card in
                    NavigationLink(value: card.route) {
                        FeedCardRowView(card: card, accentColor: settings.accentColor)
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if card.id == answers.last?.id, let nextURL, !isLoading {
                            Task { await loadMoreAnswers(url: nextURL) }
                        }
                    }
                }

                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                } else if let errorMessage, profile == nil {
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(profile?.name ?? fallbackName ?? "用户主页")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await loadAll()
        }
        .onChange(of: sortBy) { _, _ in
            Task { await reloadAnswers() }
        }
    }

    private func profileCard(profile: ZhihuPersonProfile) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                AvatarView(urlString: profile.avatarURL, size: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text(profile.name)
                        .font(.title3.weight(.bold))
                    if !profile.headline.isEmpty {
                        Text(profile.headline)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if let badge = profile.badgeTitle {
                        LiquidGlassTagPill(text: badge, systemImage: "checkmark.seal.fill", tint: settings.accentColor)
                    }
                }
                Spacer()
            }

            if !profile.descriptionText.isEmpty {
                Text(profile.descriptionText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }

            HStack(spacing: 20) {
                statColumn(value: profile.followerCount, label: "关注者")
                statColumn(value: profile.followingCount, label: "关注了")
                statColumn(value: profile.voteupCount, label: "获赞同")
                statColumn(value: profile.answerCount, label: "回答")
                statColumn(value: profile.articlesCount, label: "文章")
            }
        }
        .padding(18)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private func statColumn(value: Int, label: String) -> some View {
        VStack(spacing: 2) {
            Text(ZhihuFormatters.compactCount(value))
                .font(.subheadline.weight(.bold))
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func loadAll() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        async let pTask = try? api.fetchPersonProfile(urlToken: urlToken)
        do {
            let page = try await api.fetchPersonAnswers(urlToken: urlToken, sortBy: sortBy, nextURL: nil)
            profile = await pTask
            answers = settings.filterFeed(page.items)
            nextURL = page.nextURL
        } catch {
            profile = await pTask
            errorMessage = error.localizedDescription
        }
    }

    private func reloadAnswers() async {
        isLoading = true
        defer { isLoading = false }
        if let page = try? await api.fetchPersonAnswers(urlToken: urlToken, sortBy: sortBy, nextURL: nil) {
            answers = settings.filterFeed(page.items)
            nextURL = page.nextURL
        }
    }

    private func loadMoreAnswers(url: String) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        if let page = try? await api.fetchPersonAnswers(urlToken: urlToken, sortBy: sortBy, nextURL: url) {
            answers.append(contentsOf: settings.filterFeed(page.items))
            nextURL = page.nextURL
        }
    }
}

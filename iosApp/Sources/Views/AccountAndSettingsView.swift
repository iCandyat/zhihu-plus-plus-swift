/*
 * Zhihu++ Swift - Free & Ad-Free Zhihu iOS client with Liquid Glass UI.
 * Copyright (C) 2024-2026, zly2006 <i@zly2006.me> and contributors.
 * SPDX-License-Identifier: AGPL-3.0-only
 */

import SwiftUI
import WebKit

struct AccountAndSettingsView: View {
    @Environment(ZhihuAPIClient.self) private var api
    @Environment(AppSettingsStore.self) private var settings

    @State private var showLoginSheet = false
    @State private var newKeyword = ""
    @State private var newBlockedAuthor = ""
    @State private var showImportAlert = false
    @State private var importJSONText = ""
    @State private var statusBanner: String?

    private let colorChoices: [(String, String, Color)] = [
        ("知乎蓝", "#0A84FF", .blue),
        ("流光紫", "#5E5CE6", .indigo),
        ("冰川青", "#64D2FF", .cyan),
        ("翡翠绿", "#30D158", .green),
        ("琥珀橙", "#FF9F0A", .orange),
        ("霓虹粉", "#FF375F", .pink),
    ]

    var body: some View {
        List {
            Section {
                accountProfileCard
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            Section("个人中心") {
                NavigationLink {
                    BookmarksListView()
                } label: {
                    LabeledContent {
                        Text("\(settings.bookmarkedCards.count)")
                    } label: {
                        Label("本地收藏夹", systemImage: "bookmark.fill")
                    }
                }

                NavigationLink {
                    HistoryListView()
                } label: {
                    LabeledContent {
                        Text("\(settings.historyRecords.count)")
                    } label: {
                        Label("浏览历史", systemImage: "clock.arrow.circlepath")
                    }
                }
            }

            Section("去广告与内容净化") {
                @Bindable var bindableSettings = settings

                Toggle(isOn: $bindableSettings.blockAdsAndPromotions) {
                    Label("拦截信息流广告与商业推广", systemImage: "shield.lefthalf.filled")
                }

                Toggle(isOn: $bindableSettings.blockPaidSaltSelected) {
                    Label("屏蔽知乎盐选付费专栏", systemImage: "lock.slash.fill")
                }

                Toggle(isOn: $bindableSettings.enableQualityFilter) {
                    Label("启用低赞质量过滤", systemImage: "slider.horizontal.3")
                }

                if settings.enableQualityFilter {
                    Stepper(
                        "最低赞同门槛：\(settings.minAnswerUpvotes)",
                        value: $bindableSettings.minAnswerUpvotes,
                        in: 5...500,
                        step: 5
                    )
                }

                NavigationLink {
                    BlocklistManagerView()
                } label: {
                    LabeledContent {
                        Text("\(settings.blockedKeywords.count) 词 / \(settings.blockedAuthorNames.count) 人")
                    } label: {
                        Label("屏蔽词与黑名单管理", systemImage: "hand.raised.slash.fill")
                    }
                }

                LabeledContent("累计净化拦截") {
                    Text("\(settings.filteredCount) 条")
                        .foregroundStyle(settings.accentColor)
                        .fontWeight(.semibold)
                }
            }

            Section("iOS 27.3 液态玻璃与阅读外观") {
                @Bindable var bindableSettings = settings

                Toggle(isOn: $bindableSettings.minimizeTabBarOnScroll) {
                    Label("下滑阅读时自动收缩液态底栏", systemImage: "dock.arrow.down.rectangle")
                }

                VStack(alignment: .leading, spacing: 10) {
                    Label("液态玻璃折射色调", systemImage: "drop.halffull")
                    HStack(spacing: 12) {
                        ForEach(colorChoices, id: \.1) { item in
                            Button {
                                settings.glassTintHex = item.1
                            } label: {
                                Circle()
                                    .fill(item.2)
                                    .frame(width: 28, height: 28)
                                    .overlay {
                                        if settings.glassTintHex == item.1 {
                                            Image(systemName: "checkmark")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("正文字号")
                        Spacer()
                        Text("\(Int(settings.readerFontSize)) pt")
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $bindableSettings.readerFontSize, in: 14...24, step: 1)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("段落行距")
                        Spacer()
                        Text("\(Int(settings.readerLineSpacing)) pt")
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $bindableSettings.readerLineSpacing, in: 3...14, step: 1)
                }
            }

            Section {
                @Bindable var bindableSettings = settings
                TextField("API Endpoint", text: $bindableSettings.aiEndpoint)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("模型名称（如 gpt-4o-mini / deepseek-chat）", text: $bindableSettings.aiModelName)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("API Key（安全存储于系统 Keychain）", text: $bindableSettings.aiApiKey)
                    .textInputAutocapitalization(.never)
            } header: {
                Text("AI 大模型总结（OpenAI 兼容接口）")
            } footer: {
                Text("留空 API Key 时，阅读页点击 ✨ 将自动使用 Apple NaturalLanguage 端侧离线摘要，无需联网上传正文。")
            }

            Section("关于 Zhihu++ Swift") {
                LabeledContent("构建目标", value: "iOS 27.3 SDK · Liquid Glass")
                LabeledContent("签名引擎", value: "zse96 v2 原生 Swift")
                LabeledContent("开源许可", value: "AGPL-3.0-only")
                if let upstreamURL = URL(string: "https://github.com/zly2006/zhihu-plus-plus") {
                    Link(destination: upstreamURL) {
                        Label("上游项目 zly2006/zhihu-plus-plus", systemImage: "arrow.up.right.square")
                    }
                }
            }
        }
        .navigationTitle("账号与设置")
        .sheet(isPresented: $showLoginSheet) {
            LoginSheetView()
        }
        .task {
            if api.isLoggedIn && api.currentUser == nil {
                try? await api.refreshCurrentUser()
            }
        }
    }

    private var accountProfileCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                AvatarView(urlString: api.currentUser?.avatarURL ?? "", size: 56)

                VStack(alignment: .leading, spacing: 4) {
                    Text(api.isLoggedIn ? (api.currentUser?.name ?? "已登录知乎账号") : "匿名防茧房模式")
                        .font(.headline.weight(.bold))
                    Text(
                        api.isLoggedIn
                            ? (api.currentUser?.headline.isEmpty == false ? api.currentUser!.headline : "凭据已加密保存于 iOS Keychain")
                            : "零追踪 · 无广告 · 免登录直连热榜与搜索"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                }

                Spacer()
            }

            HStack(spacing: 10) {
                if api.isLoggedIn {
                    if let token = api.currentUser?.urlToken, !token.isEmpty {
                        NavigationLink(value: ZhihuRoute.person(urlToken: token, name: api.currentUser?.name)) {
                            Label("我的主页", systemImage: "person.crop.circle")
                                .font(.footnote.weight(.semibold))
                        }
                        .buttonStyle(.glass)
                    }

                    Button(role: .destructive) {
                        api.logout()
                    } label: {
                        Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right")
                            .font(.footnote.weight(.semibold))
                    }
                    .buttonStyle(.glass)
                } else {
                    Button {
                        showLoginSheet = true
                    } label: {
                        Label("登录知乎账号（网页 / Cookie）", systemImage: "key.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(settings.accentColor)
                }
            }
        }
        .padding(18)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .padding(.vertical, 6)
    }
}

// MARK: - Blocklist Management

struct BlocklistManagerView: View {
    @Environment(AppSettingsStore.self) private var settings

    @State private var keywordInput = ""
    @State private var authorInput = ""
    @State private var importSheetVisible = false
    @State private var importBuffer = ""

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("输入屏蔽词（支持 re:正则表达式）", text: $keywordInput)
                        .textInputAutocapitalization(.never)
                    Button("添加") {
                        let w = keywordInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !w.isEmpty, !settings.blockedKeywords.contains(w) {
                            settings.blockedKeywords.insert(w, at: 0)
                        }
                        keywordInput = ""
                    }
                    .disabled(keywordInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                ForEach(settings.blockedKeywords, id: \.self) { word in
                    Text(word)
                }
                .onDelete { offsets in
                    settings.blockedKeywords.remove(atOffsets: offsets)
                }
            } header: {
                Text("屏蔽词（前缀 re: 表示正则匹配）")
            }

            Section("已屏蔽作者") {
                HStack {
                    TextField("输入要屏蔽的作者昵称", text: $authorInput)
                    Button("添加") {
                        let name = authorInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !name.isEmpty, !settings.blockedAuthorNames.contains(name) {
                            settings.blockedAuthorNames.insert(name, at: 0)
                        }
                        authorInput = ""
                    }
                    .disabled(authorInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if settings.blockedAuthorNames.isEmpty {
                    Text("可在首页卡片长按菜单中一键屏蔽作者")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(settings.blockedAuthorNames, id: \.self) { author in
                        Text(author)
                    }
                    .onDelete { offsets in
                        settings.blockedAuthorNames.remove(atOffsets: offsets)
                    }
                }
            }

            Section("跨设备迁移") {
                ShareLink(item: settings.exportBlocklistJSON()) {
                    Label("导出屏蔽规则 JSON", systemImage: "square.and.arrow.up")
                }

                Button {
                    importSheetVisible = true
                } label: {
                    Label("从 JSON 导入屏蔽规则", systemImage: "square.and.arrow.down")
                }
            }
        }
        .navigationTitle("屏蔽词与黑名单")
        .sheet(isPresented: $importSheetVisible) {
            NavigationStack {
                VStack(spacing: 12) {
                    Text("粘贴导出的屏蔽列表 JSON：")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    TextEditor(text: $importBuffer)
                        .font(.system(.footnote, design: .monospaced))
                        .padding(8)
                        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 12))
                }
                .padding()
                .navigationTitle("导入屏蔽规则")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { importSheetVisible = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("合并导入") {
                            settings.importBlocklistJSON(importBuffer)
                            importBuffer = ""
                            importSheetVisible = false
                        }
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }
}

// MARK: - Bookmarks & History

struct BookmarksListView: View {
    @Environment(AppSettingsStore.self) private var settings

    var body: some View {
        Group {
            if settings.bookmarkedCards.isEmpty {
                ContentUnavailableView(
                    "暂无本地收藏",
                    systemImage: "bookmark",
                    description: Text("在任意文章、回答或卡片长按即可加入离线收藏列表。")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        ForEach(settings.bookmarkedCards) { card in
                            NavigationLink(value: card.route) {
                                FeedCardRowView(
                                    card: card,
                                    accentColor: settings.accentColor,
                                    onToggleBookmark: { settings.toggleBookmark(card: $0) },
                                    isBookmarked: true
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("本地收藏夹")
    }
}

struct HistoryListView: View {
    @Environment(AppSettingsStore.self) private var settings

    var body: some View {
        Group {
            if settings.historyRecords.isEmpty {
                ContentUnavailableView("暂无浏览记录", systemImage: "clock")
            } else {
                List {
                    ForEach(settings.historyRecords) { record in
                        NavigationLink(value: record.route) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(record.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(2)
                                HStack {
                                    Text(record.subtitle)
                                    Spacer()
                                    Text(ZhihuFormatters.relativeTime(record.visitedAt.timeIntervalSince1970))
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .onDelete { offsets in
                        settings.historyRecords.remove(atOffsets: offsets)
                    }
                }
            }
        }
        .navigationTitle("浏览历史")
        .toolbar {
            if !settings.historyRecords.isEmpty {
                Button("清空", role: .destructive) {
                    settings.historyRecords.removeAll()
                }
            }
        }
    }
}

// MARK: - Login Sheet (WKWebView + Manual Cookie)

struct LoginSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ZhihuAPIClient.self) private var api
    @Environment(AppSettingsStore.self) private var settings

    enum LoginTab: String, CaseIterable, Identifiable {
        case web = "网页登录"
        case cookie = "Cookie 导入"
        var id: String { rawValue }
    }

    @State private var selectedTab: LoginTab = .web
    @State private var rawCookieInput = ""
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("登录方式", selection: $selectedTab) {
                    ForEach(LoginTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding()

                if selectedTab == .web {
                    ZhihuLoginWebView { cookies in
                        Task {
                            await api.mergeWebViewCookies(cookies)
                            if api.isLoggedIn {
                                dismiss()
                            }
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("粘贴浏览器中 `zhihu.com` 的 Cookie 字符串（需包含 `z_c0=...`），凭据仅保存在本机 Keychain：")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        TextEditor(text: $rawCookieInput)
                            .font(.system(.footnote, design: .monospaced))
                            .frame(height: 150)
                            .padding(8)
                            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 14))

                        if let errorText {
                            Text(errorText)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }

                        Button {
                            Task {
                                do {
                                    try await api.importRawCookieString(rawCookieInput)
                                    dismiss()
                                } catch {
                                    errorText = error.localizedDescription
                                }
                            }
                        } label: {
                            Text("验证并保存 Cookie")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(settings.accentColor)
                        .disabled(rawCookieInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Spacer()
                    }
                    .padding()
                }
            }
            .navigationTitle("登录知乎")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

struct ZhihuLoginWebView: UIViewRepresentable {
    let onCookiesCaptured: ([HTTPCookie]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCookiesCaptured: onCookiesCaptured)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.customUserAgent = ZhihuAPIClient.desktopUserAgent
        if let url = URL(string: "https://www.zhihu.com/signin") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onCookiesCaptured: ([HTTPCookie]) -> Void

        init(onCookiesCaptured: @escaping ([HTTPCookie]) -> Void) {
            self.onCookiesCaptured = onCookiesCaptured
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [onCookiesCaptured] cookies in
                if cookies.contains(where: { $0.name == "z_c0" && !$0.value.isEmpty }) {
                    onCookiesCaptured(cookies)
                }
            }
        }
    }
}

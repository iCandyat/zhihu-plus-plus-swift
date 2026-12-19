/*
 * Zhihu++ Swift - Free & Ad-Free Zhihu iOS client with Liquid Glass UI.
 * Copyright (C) 2024-2026, zly2006 <i@zly2006.me> and contributors.
 * SPDX-License-Identifier: AGPL-3.0-only
 */

import AVFoundation
import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AppSettingsStore {
    var blockPaidSaltSelected: Bool {
        didSet { defaults.set(blockPaidSaltSelected, forKey: Keys.blockPaid) }
    }
    var blockAdsAndPromotions: Bool {
        didSet { defaults.set(blockAdsAndPromotions, forKey: Keys.blockAds) }
    }
    var enableQualityFilter: Bool {
        didSet { defaults.set(enableQualityFilter, forKey: Keys.qualityFilter) }
    }
    var minAnswerUpvotes: Int {
        didSet { defaults.set(minAnswerUpvotes, forKey: Keys.minUpvotes) }
    }
    var recommendationModeRaw: String {
        didSet { defaults.set(recommendationModeRaw, forKey: Keys.recMode) }
    }
    var readerFontSize: Double {
        didSet { defaults.set(readerFontSize, forKey: Keys.fontSize) }
    }
    var readerLineSpacing: Double {
        didSet { defaults.set(readerLineSpacing, forKey: Keys.lineSpacing) }
    }
    var minimizeTabBarOnScroll: Bool {
        didSet { defaults.set(minimizeTabBarOnScroll, forKey: Keys.minimizeTab) }
    }
    var glassTintHex: String {
        didSet { defaults.set(glassTintHex, forKey: Keys.glassTint) }
    }
    var blockedKeywords: [String] {
        didSet { saveJSON(blockedKeywords, forKey: Keys.blockedKeywords) }
    }
    var blockedAuthorNames: [String] {
        didSet { saveJSON(blockedAuthorNames, forKey: Keys.blockedAuthors) }
    }
    var filteredCount: Int {
        didSet { defaults.set(filteredCount, forKey: Keys.filteredCount) }
    }
    var historyRecords: [HistoryRecord] {
        didSet { saveJSON(historyRecords, forKey: Keys.history) }
    }
    var bookmarkedCards: [ZhihuFeedCard] {
        didSet { saveJSON(bookmarkedCards, forKey: Keys.bookmarks) }
    }
    var searchHistory: [String] {
        didSet { saveJSON(searchHistory, forKey: Keys.searchHistory) }
    }

    // AI 大模型配置（API Key 存于 Keychain）
    var aiEndpoint: String {
        didSet { defaults.set(aiEndpoint, forKey: Keys.aiEndpoint) }
    }
    var aiModelName: String {
        didSet { defaults.set(aiModelName, forKey: Keys.aiModel) }
    }
    var aiApiKey: String {
        didSet { KeychainStore.saveString(aiApiKey, for: Keys.aiApiKey) }
    }

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let blockPaid = "zhpp.blockPaidSaltSelected"
        static let blockAds = "zhpp.blockAdsAndPromotions"
        static let qualityFilter = "zhpp.enableQualityFilter"
        static let minUpvotes = "zhpp.minAnswerUpvotes"
        static let recMode = "zhpp.recommendationMode"
        static let fontSize = "zhpp.readerFontSize"
        static let lineSpacing = "zhpp.readerLineSpacing"
        static let minimizeTab = "zhpp.minimizeTabBarOnScroll"
        static let glassTint = "zhpp.glassTintHex"
        static let blockedKeywords = "zhpp.blockedKeywords"
        static let blockedAuthors = "zhpp.blockedAuthors"
        static let filteredCount = "zhpp.filteredCount"
        static let history = "zhpp.historyRecords"
        static let bookmarks = "zhpp.bookmarkedCards"
        static let searchHistory = "zhpp.searchHistory"
        static let aiEndpoint = "zhpp.aiEndpoint"
        static let aiModel = "zhpp.aiModelName"
        static let aiApiKey = "zhpp.aiApiKey"
    }

    init() {
        let d = UserDefaults.standard
        self.blockPaidSaltSelected = d.object(forKey: Keys.blockPaid) as? Bool ?? true
        self.blockAdsAndPromotions = d.object(forKey: Keys.blockAds) as? Bool ?? true
        self.enableQualityFilter = d.object(forKey: Keys.qualityFilter) as? Bool ?? false
        self.minAnswerUpvotes = d.object(forKey: Keys.minUpvotes) as? Int ?? 15
        self.recommendationModeRaw = d.string(forKey: Keys.recMode) ?? RecommendationSourceMode.hybrid.rawValue
        self.readerFontSize = d.object(forKey: Keys.fontSize) as? Double ?? 17.0
        self.readerLineSpacing = d.object(forKey: Keys.lineSpacing) as? Double ?? 7.0
        self.minimizeTabBarOnScroll = d.object(forKey: Keys.minimizeTab) as? Bool ?? true
        self.glassTintHex = d.string(forKey: Keys.glassTint) ?? "#0A84FF"
        self.blockedKeywords = Self.loadJSON([String].self, from: d, key: Keys.blockedKeywords) ?? ["盐选专栏", "知乎盐选", "拼多多助力"]
        self.blockedAuthorNames = Self.loadJSON([String].self, from: d, key: Keys.blockedAuthors) ?? []
        self.filteredCount = d.integer(forKey: Keys.filteredCount)
        self.historyRecords = Self.loadJSON([HistoryRecord].self, from: d, key: Keys.history) ?? []
        self.bookmarkedCards = Self.loadJSON([ZhihuFeedCard].self, from: d, key: Keys.bookmarks) ?? []
        self.searchHistory = Self.loadJSON([String].self, from: d, key: Keys.searchHistory) ?? []
        self.aiEndpoint = d.string(forKey: Keys.aiEndpoint) ?? "https://api.openai.com/v1/chat/completions"
        self.aiModelName = d.string(forKey: Keys.aiModel) ?? "gpt-4o-mini"
        self.aiApiKey = KeychainStore.loadString(for: Keys.aiApiKey) ?? ""
    }

    var recommendationMode: RecommendationSourceMode {
        get { RecommendationSourceMode(rawValue: recommendationModeRaw) ?? .hybrid }
        set { recommendationModeRaw = newValue.rawValue }
    }

    var accentColor: Color {
        switch glassTintHex {
        case "#0A84FF": .blue
        case "#5E5CE6": .indigo
        case "#30D158": .green
        case "#FF9F0A": .orange
        case "#FF375F": .pink
        case "#64D2FF": .cyan
        default: .blue
        }
    }

    func shouldFilter(_ card: ZhihuFeedCard) -> Bool {
        if blockAdsAndPromotions && card.isAd {
            return true
        }
        if blockPaidSaltSelected && card.isPaidContent {
            return true
        }
        if let authorName = card.author?.name, !authorName.isEmpty,
           blockedAuthorNames.contains(where: { $0.caseInsensitiveCompare(authorName) == .orderedSame })
        {
            return true
        }
        if enableQualityFilter && card.author?.isFollowing != true {
            if card.voteupCount > 0 && card.voteupCount < minAnswerUpvotes {
                return true
            }
        }
        let haystack = "\(card.title)\n\(card.excerpt)"
        for keyword in blockedKeywords where !keyword.isEmpty {
            if keyword.hasPrefix("re:"), keyword.count > 3 {
                let pattern = String(keyword.dropFirst(3))
                if haystack.range(of: pattern, options: .regularExpression) != nil {
                    return true
                }
            } else if haystack.localizedCaseInsensitiveContains(keyword) {
                return true
            }
        }
        return false
    }

    func filterFeed(_ cards: [ZhihuFeedCard]) -> [ZhihuFeedCard] {
        var accepted: [ZhihuFeedCard] = []
        var newlyFiltered = 0
        for card in cards {
            if shouldFilter(card) {
                newlyFiltered += 1
            } else {
                accepted.append(card)
            }
        }
        if newlyFiltered > 0 {
            filteredCount += newlyFiltered
        }
        return accepted
    }

    func recordHistory(title: String, subtitle: String, route: ZhihuRoute) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }
        var list = historyRecords.filter { $0.route.id != route.id }
        list.insert(
            HistoryRecord(
                id: route.id,
                title: trimmedTitle,
                subtitle: subtitle,
                route: route,
                visitedAt: Date()
            ),
            at: 0
        )
        if list.count > 200 {
            list = Array(list.prefix(200))
        }
        historyRecords = list
    }

    func isBookmarked(_ route: ZhihuRoute) -> Bool {
        bookmarkedCards.contains(where: { $0.route.id == route.id })
    }

    func toggleBookmark(card: ZhihuFeedCard) {
        if let index = bookmarkedCards.firstIndex(where: { $0.route.id == card.route.id }) {
            bookmarkedCards.remove(at: index)
        } else {
            bookmarkedCards.insert(card, at: 0)
        }
    }

    func recordSearchQuery(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        var list = searchHistory.filter { $0.caseInsensitiveCompare(q) != .orderedSame }
        list.insert(q, at: 0)
        if list.count > 20 {
            list = Array(list.prefix(20))
        }
        searchHistory = list
    }

    func exportBlocklistJSON() -> String {
        struct Payload: Codable {
            let keywords: [String]
            let authors: [String]
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(Payload(keywords: blockedKeywords, authors: blockedAuthorNames)) else {
            return "{}"
        }
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    @discardableResult
    func importBlocklistJSON(_ json: String) -> Bool {
        struct Payload: Codable {
            let keywords: [String]?
            let authors: [String]?
        }
        guard let data = json.data(using: .utf8),
              let payload = try? JSONDecoder().decode(Payload.self, from: data)
        else { return false }

        if let kw = payload.keywords {
            blockedKeywords = Array(Set(blockedKeywords + kw)).sorted()
        }
        if let au = payload.authors {
            blockedAuthorNames = Array(Set(blockedAuthorNames + au)).sorted()
        }
        return true
    }

    private func saveJSON<T: Encodable>(_ value: T, forKey key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    private static func loadJSON<T: Decodable>(_ type: T.Type, from defaults: UserDefaults, key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

/// 全局朗读（听文章/听回答）控制器，配合 `tabViewBottomAccessory` 提供液态玻璃悬浮迷你播放条。
@MainActor
@Observable
final class SpeechPlayerManager: NSObject, AVSpeechSynthesizerDelegate {
    var currentTitle: String = ""
    var currentAuthor: String = ""
    var currentRoute: ZhihuRoute?
    var isPlaying: Bool = false
    var isPaused: Bool = false
    var progress: Double = 0.0

    var hasActiveSession: Bool {
        !currentTitle.isEmpty && (isPlaying || isPaused)
    }

    private let synthesizer = AVSpeechSynthesizer()
    private var totalCharacters: Int = 1

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(title: String, author: String, plainText: String, route: ZhihuRoute) {
        synthesizer.stopSpeaking(at: .immediate)
        let fullText = "\(title)。作者：\(author)。\(plainText)"
        guard !fullText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)

        currentTitle = title
        currentAuthor = author
        currentRoute = route
        totalCharacters = max(1, fullText.count)
        progress = 0.0

        let utterance = AVSpeechUtterance(string: fullText)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        isPlaying = true
        isPaused = false
        synthesizer.speak(utterance)
    }

    func togglePlayPause() {
        if synthesizer.isPaused {
            synthesizer.continueSpeaking()
            isPlaying = true
            isPaused = false
        } else if synthesizer.isSpeaking {
            synthesizer.pauseSpeaking(at: .word)
            isPlaying = false
            isPaused = true
        }
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        isPlaying = false
        isPaused = false
        currentTitle = ""
        currentAuthor = ""
        currentRoute = nil
        progress = 0.0
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        willSpeakRangeOfSpeechString characterRange: NSRange,
        utterance: AVSpeechUtterance
    ) {
        let endLocation = characterRange.location + characterRange.length
        Task { @MainActor in
            self.progress = min(1.0, Double(endLocation) / Double(self.totalCharacters))
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isPlaying = false
            self.isPaused = false
            self.progress = 1.0
        }
    }
}

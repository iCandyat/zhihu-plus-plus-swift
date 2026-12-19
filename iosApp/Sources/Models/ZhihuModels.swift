/*
 * Zhihu++ Swift - Free & Ad-Free Zhihu iOS client with Liquid Glass UI.
 * Copyright (C) 2024-2026, zly2006 <i@zly2006.me> and contributors.
 * SPDX-License-Identifier: AGPL-3.0-only
 */

import Foundation

enum ZhihuRoute: Hashable, Codable, Identifiable {
    case answer(id: String, questionTitle: String? = nil)
    case article(id: String, title: String? = nil)
    case question(id: String, title: String? = nil)
    case pin(id: String)
    case person(urlToken: String, name: String? = nil)
    case dailyStory(id: Int, title: String)

    var id: String {
        switch self {
        case let .answer(id, _): "answer:\(id)"
        case let .article(id, _): "article:\(id)"
        case let .question(id, _): "question:\(id)"
        case let .pin(id): "pin:\(id)"
        case let .person(token, _): "person:\(token)"
        case let .dailyStory(id, _): "daily:\(id)"
        }
    }

    var badgeLabel: String {
        switch self {
        case .answer: "回答"
        case .article: "文章"
        case .question: "问题"
        case .pin: "想法"
        case .person: "用户"
        case .dailyStory: "日报"
        }
    }

    var shareURL: URL? {
        switch self {
        case let .answer(id, _): URL(string: "https://www.zhihu.com/answer/\(id)")
        case let .article(id, _): URL(string: "https://zhuanlan.zhihu.com/p/\(id)")
        case let .question(id, _): URL(string: "https://www.zhihu.com/question/\(id)")
        case let .pin(id): URL(string: "https://www.zhihu.com/pin/\(id)")
        case let .person(token, _): URL(string: "https://www.zhihu.com/people/\(token)")
        case let .dailyStory(id, _): URL(string: "https://daily.zhihu.com/story/\(id)")
        }
    }

    static func resolve(urlString: String) -> ZhihuRoute? {
        guard let url = URL(string: urlString) else { return nil }
        let host = (url.host ?? "").lowercased()
        let segments = url.pathComponents.filter { $0 != "/" }

        if url.scheme == "zhihu-plus-plus" {
            if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let target = components.queryItems?.first(where: { $0.name == "url" })?.value
            {
                return resolve(urlString: target)
            }
        }

        if host == "zhuanlan.zhihu.com", segments.count >= 2, segments[0] == "p" {
            return .article(id: segments[1])
        }

        if host.hasSuffix("zhihu.com") {
            if segments.count >= 4, segments[0] == "question", segments[2] == "answer" {
                return .answer(id: segments[3])
            }
            if segments.count >= 2 {
                switch segments[0] {
                case "answer", "answers":
                    return .answer(id: segments[1])
                case "article", "articles", "p":
                    return .article(id: segments[1])
                case "question", "questions":
                    return .question(id: segments[1])
                case "pin", "pins":
                    return .pin(id: segments[1])
                case "people", "org", "members":
                    return .person(urlToken: segments[1])
                default:
                    break
                }
            }
        }
        return nil
    }
}

struct ZhihuAuthor: Hashable, Codable, Identifiable {
    let id: String
    let name: String
    let headline: String
    let avatarURL: String
    let urlToken: String
    let badgeTitle: String?
    let followersCount: Int?
    let isFollowing: Bool
}

struct ZhihuFeedCard: Identifiable, Hashable, Codable {
    let id: String
    let title: String
    let excerpt: String
    let author: ZhihuAuthor?
    let voteupCount: Int
    let commentCount: Int
    let createdTime: TimeInterval?
    let thumbnailURL: String?
    let isPaidContent: Bool
    let isAd: Bool
    let heatText: String?
    let rank: Int?
    let route: ZhihuRoute
}

struct ZhihuPage<Item> {
    let items: [Item]
    let nextURL: String?
    let isEnd: Bool
}

struct ZhihuArticleDetail: Identifiable, Hashable {
    let id: String
    let route: ZhihuRoute
    let title: String
    let questionID: String?
    let author: ZhihuAuthor
    let htmlContent: String
    var voteupCount: Int
    var commentCount: Int
    let createdTime: TimeInterval?
    let updatedTime: TimeInterval?
    let ipInfo: String?
    let isPaidContent: Bool
    var votingState: Int // 1: upvoted, 0: neutral, -1: downvoted
    let topics: [String]
    let nextAnswerIDs: [String]
    let prevAnswerIDs: [String]
}

struct ZhihuQuestionDetail: Identifiable, Hashable {
    let id: String
    let title: String
    let detailHTML: String
    let excerpt: String
    let answerCount: Int
    let followerCount: Int
    let visitCount: Int
    let commentCount: Int
    var isFollowing: Bool
    let topics: [String]
}

struct ZhihuComment: Identifiable, Hashable {
    let id: String
    let author: ZhihuAuthor
    let contentText: String
    let createdTime: TimeInterval
    var likeCount: Int
    var isLiked: Bool
    let ipInfo: String?
    let replyToAuthorName: String?
    let childComments: [ZhihuComment]
    let childCommentCount: Int
}

struct ZhihuDailyStory: Identifiable, Hashable, Codable {
    let id: Int
    let title: String
    let hint: String
    let imageURL: String?
    let dateString: String
}

struct ZhihuDailySection: Identifiable, Hashable {
    var id: String { dateString }
    let dateString: String
    let stories: [ZhihuDailyStory]
}

struct ZhihuPersonProfile: Identifiable, Hashable {
    let id: String
    let urlToken: String
    let name: String
    let headline: String
    let descriptionText: String
    let avatarURL: String
    let coverURL: String?
    let badgeTitle: String?
    let ipInfo: String?
    let answerCount: Int
    let articlesCount: Int
    let questionCount: Int
    let pinsCount: Int
    var followerCount: Int
    let followingCount: Int
    let voteupCount: Int
    var isFollowing: Bool
}

struct HistoryRecord: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let route: ZhihuRoute
    let visitedAt: Date
}

enum RecommendationSourceMode: String, CaseIterable, Identifiable {
    case hybrid = "混合推荐"
    case web = "网页推荐"
    case guest = "防茧房游客"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .hybrid: "融合精选与个性化流，本地重排去重"
        case .web: "使用当前登录账号获取推荐流"
        case .guest: "强制以匿名会话拉取推荐，打破信息茧房"
        }
    }
}

enum ZhihuFormatters {
    static func compactCount(_ count: Int) -> String {
        if count >= 100_000_000 {
            return String(format: "%.1f 亿", Double(count) / 100_000_000.0)
        } else if count >= 10_000 {
            let value = Double(count) / 10_000.0
            return value >= 100 ? String(format: "%.0f 万", value) : String(format: "%.1f 万", value)
        }
        return "\(count)"
    }

    static func relativeTime(_ timestamp: TimeInterval?) -> String {
        guard let timestamp, timestamp > 0 else { return "" }
        let now = Date().timeIntervalSince1970
        let diff = max(0, Int(now - timestamp))
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(diff / 60) 分钟前" }
        if diff < 86_400 { return "\(diff / 3600) 小时前" }
        if diff < 604_800 { return "\(diff / 86_400) 天前" }
        let date = Date(timeIntervalSince1970: timestamp)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        let sameYear = Calendar.current.component(.year, from: date) == Calendar.current.component(.year, from: Date())
        formatter.dateFormat = sameYear ? "MM-dd HH:mm" : "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static func dailyDateTitle(_ raw: String) -> String {
        guard raw.count == 8 else { return raw }
        let y = raw.prefix(4)
        let m = raw.dropFirst(4).prefix(2)
        let d = raw.suffix(2)
        return "\(y) 年 \(m) 月 \(d) 日"
    }
}

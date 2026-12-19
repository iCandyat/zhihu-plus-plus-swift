/*
 * Zhihu++ Swift - Free & Ad-Free Zhihu iOS client with Liquid Glass UI.
 * Copyright (C) 2024-2026, zly2006 <i@zly2006.me> and contributors.
 * SPDX-License-Identifier: AGPL-3.0-only
 */

import Foundation
import Observation

enum ZhihuAPIError: LocalizedError {
    case invalidURL
    case loginRequired
    case riskControl(url: String)
    case httpStatus(Int, String)
    case emptyPayload

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            "无效的知乎接口地址"
        case .loginRequired:
            "该功能需要先登录知乎账号"
        case .riskControl:
            "触发知乎安全验证，请在账号页通过内置网页完成验证或更新 Cookie"
        case let .httpStatus(code, detail):
            detail.isEmpty ? "请求失败 (HTTP \(code))" : "HTTP \(code)：\(detail)"
        case .emptyPayload:
            "知乎返回了空数据"
        }
    }
}

@MainActor
@Observable
final class ZhihuAPIClient {
    static let desktopUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.0 Safari/605.1.15"
    static let mobileUserAgent = "com.zhihu.android/Futureve/11.12.0 Mozilla/5.0 (Linux; Android 15; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36"

    private(set) var cookies: [String: String] = [:]
    private(set) var anonymousCookies: [String: String] = [:]
    private(set) var currentUser: ZhihuAuthor?
    private(set) var isInitializingAnonymous = false

    private let session: URLSession
    private static let cookieKeychainKey = "zhpp.zhihu.cookies.json"

    var isLoggedIn: Bool {
        if let zc0 = cookies["z_c0"], !zc0.isEmpty {
            return true
        }
        return false
    }

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.timeoutIntervalForRequest = 20
        self.session = URLSession(configuration: config)

        if let saved = KeychainStore.loadString(for: Self.cookieKeychainKey),
           let data = saved.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data)
        {
            self.cookies = decoded
        }
    }

    // MARK: - Session & Cookie Management

    func importRawCookieString(_ raw: String) async throws {
        let parsed = Self.parseCookieAssignments(raw)
        guard !parsed.isEmpty else {
            throw ZhihuAPIError.httpStatus(400, "未能从输入中解析出有效 Cookie 键值对（需包含 z_c0）")
        }
        for (k, v) in parsed where !v.isEmpty {
            cookies[k] = v
        }
        if cookies["d_c0"] == nil, let anonDc0 = anonymousCookies["d_c0"] {
            cookies["d_c0"] = anonDc0
        }
        persistCookies()
        try? await refreshCurrentUser()
    }

    func mergeWebViewCookies(_ newCookies: [HTTPCookie]) async {
        var changed = false
        for cookie in newCookies where cookie.domain.contains("zhihu.com") {
            if cookie.name == "z_c0" && cookie.value.isEmpty { continue }
            if cookies[cookie.name] != cookie.value {
                cookies[cookie.name] = cookie.value
                changed = true
            }
        }
        if changed {
            persistCookies()
            try? await refreshCurrentUser()
        }
    }

    func logout() {
        cookies.removeAll()
        currentUser = nil
        KeychainStore.delete(for: Self.cookieKeychainKey)
    }

    private func persistCookies() {
        if let data = try? JSONEncoder().encode(cookies),
           let text = String(data: data, encoding: .utf8)
        {
            KeychainStore.saveString(text, for: Self.cookieKeychainKey)
        }
    }

    static func parseCookieAssignments(_ raw: String) -> [String: String] {
        let ignored: Set<String> = ["domain", "path", "expires", "max-age", "httponly", "secure", "samesite"]
        var result: [String: String] = [:]
        for part in raw.components(separatedBy: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let name = trimmed[..<eq].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = trimmed[trimmed.index(after: eq)...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !value.isEmpty, !ignored.contains(name.lowercased()) else { continue }
            result[name] = value
        }
        return result
    }

    /// 自动获取匿名设备 `d_c0` 与 `_xsrf` Cookie，确保未登录游客态也能通过 `x-zse-96` 签名请求知乎接口。
    func ensureDeviceCookie(forGuest: Bool) async {
        if !forGuest, let dc0 = cookies["d_c0"], !dc0.isEmpty {
            return
        }
        if let anonDc0 = anonymousCookies["d_c0"], !anonDc0.isEmpty {
            if !forGuest && cookies["d_c0"] == nil {
                cookies["d_c0"] = anonDc0
                persistCookies()
            }
            return
        }
        guard !isInitializingAnonymous else { return }
        isInitializingAnonymous = true
        defer { isInitializingAnonymous = false }

        if let signinURL = URL(string: "https://www.zhihu.com/signin?next=%2F") {
            var req = URLRequest(url: signinURL)
            req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("https://www.zhihu.com/", forHTTPHeaderField: "Referer")
            if let (_, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse
            {
                captureResponseCookies(from: http, intoGuest: true)
            }
        }

        if let udidURL = URL(string: "https://www.zhihu.com/udid") {
            var req = URLRequest(url: udidURL)
            req.httpMethod = "POST"
            req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("https://www.zhihu.com/signin", forHTTPHeaderField: "Referer")
            req.setValue("https://www.zhihu.com", forHTTPHeaderField: "Origin")
            req.setValue("fetch", forHTTPHeaderField: "x-requested-with")
            if let xsrf = anonymousCookies["_xsrf"] {
                req.setValue(xsrf, forHTTPHeaderField: "x-xsrftoken")
            }
            let zse93 = ZseSigner.webZse93
            req.setValue(zse93, forHTTPHeaderField: "x-zse-93")
            req.setValue(
                ZseSigner.createZse96Header(zse93: zse93, url: udidURL, dc0: anonymousCookies["d_c0"]),
                forHTTPHeaderField: "x-zse-96"
            )
            if let (_, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse
            {
                captureResponseCookies(from: http, intoGuest: true)
            }
        }

        if !forGuest, cookies["d_c0"] == nil, let dc0 = anonymousCookies["d_c0"] {
            cookies["d_c0"] = dc0
            persistCookies()
        }
    }

    private func captureResponseCookies(from response: HTTPURLResponse, intoGuest: Bool) {
        guard let url = response.url else { return }
        var stringHeaders: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            if let k = key as? String, let v = value as? String {
                stringHeaders[k] = v
            }
        }
        let parsed = HTTPCookie.cookies(withResponseHeaderFields: stringHeaders, for: url)
        for cookie in parsed {
            guard !cookie.value.isEmpty else { continue }
            if intoGuest {
                if ["d_c0", "_xsrf", "__zse_ck"].contains(cookie.name) {
                    anonymousCookies[cookie.name] = cookie.value
                }
            } else {
                if cookie.name == "z_c0" && cookie.value.isEmpty { continue }
                cookies[cookie.name] = cookie.value
            }
        }
    }

    // MARK: - Core Signed Request

    func requestJSON(
        urlString: String,
        method: String = "GET",
        include: String? = nil,
        bodyJSON: [String: Any]? = nil,
        asGuest: Bool = false,
        extraHeaders: [String: String] = [:]
    ) async throws -> [String: Any] {
        var finalURLString = urlString.replacingOccurrences(of: "http://", with: "https://")
        if let include, !include.isEmpty, var components = URLComponents(string: finalURLString) {
            var items = components.queryItems ?? []
            if !items.contains(where: { $0.name == "include" }) {
                items.append(URLQueryItem(name: "include", value: include))
                components.queryItems = items
                finalURLString = components.url?.absoluteString ?? finalURLString
            }
        }

        guard let url = URL(string: finalURLString) else {
            throw ZhihuAPIError.invalidURL
        }

        let host = (url.host ?? "").lowercased()
        let isZhihuDomain = host == "zhihu.com" || host.hasSuffix(".zhihu.com")
        let useGuest = asGuest || !isLoggedIn

        if isZhihuDomain {
            await ensureDeviceCookie(forGuest: useGuest)
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        request.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")

        var bodyString: String?
        if let bodyJSON {
            let data = try JSONSerialization.data(withJSONObject: bodyJSON)
            request.httpBody = data
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            bodyString = String(data: data, encoding: .utf8)
        }

        if isZhihuDomain {
            let activeCookies = useGuest ? anonymousCookies : cookies
            let cookieHeader = activeCookies
                .filter { !$0.value.isEmpty }
                .map { "\($0.key)=\($0.value)" }
                .joined(separator: "; ")
            if !cookieHeader.isEmpty {
                request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
            }
            if let xsrf = activeCookies["_xsrf"], !xsrf.isEmpty {
                request.setValue(xsrf, forHTTPHeaderField: "x-xsrftoken")
            }

            let isApiHost = host == "api.zhihu.com"
            let zse93 = isApiHost ? ZseSigner.apiZse93 : ZseSigner.webZse93
            let dc0 = activeCookies["d_c0"] ?? anonymousCookies["d_c0"]
            request.setValue(zse93, forHTTPHeaderField: "x-zse-93")
            request.setValue(
                ZseSigner.createZse96Header(zse93: zse93, url: url, dc0: dc0, body: bodyString),
                forHTTPHeaderField: "x-zse-96"
            )
            request.setValue("fetch", forHTTPHeaderField: "x-requested-with")
            request.setValue("https://www.zhihu.com/", forHTTPHeaderField: "Referer")
        }

        for (k, v) in extraHeaders {
            request.setValue(v, forHTTPHeaderField: k)
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ZhihuAPIError.emptyPayload
        }

        if isZhihuDomain {
            captureResponseCookies(from: http, intoGuest: useGuest)
            if !useGuest { persistCookies() }
        }

        if let finalURL = http.url?.absoluteString,
           finalURL.contains("/unhuman") || finalURL.contains("/risk_control")
        {
            throw ZhihuAPIError.riskControl(url: finalURL)
        }

        let jsonObj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if http.statusCode >= 400 {
            let errDict = jsonObj?["error"] as? [String: Any]
            let msg = (errDict?["message"] as? String) ?? ""
            if http.statusCode == 403, let redirect = errDict?["redirect"] as? String, !redirect.isEmpty {
                throw ZhihuAPIError.riskControl(url: redirect)
            }
            throw ZhihuAPIError.httpStatus(http.statusCode, msg)
        }

        guard let jsonObj else {
            throw ZhihuAPIError.emptyPayload
        }
        return jsonObj
    }

    // MARK: - Current Account

    func refreshCurrentUser() async throws {
        guard isLoggedIn else {
            currentUser = nil
            return
        }
        let json = try await requestJSON(
            urlString: "https://www.zhihu.com/api/v4/me",
            include: "allow_message,is_followed,is_following,is_org,badge_v2,answer_count,follower_count,articles_count"
        )
        currentUser = Self.parseAuthor(from: json)
    }

    // MARK: - Home / Follow / HotList / Daily / Search

    func fetchHomeFeed(nextURL: String? = nil, mode: RecommendationSourceMode) async throws -> ZhihuPage<ZhihuFeedCard> {
        let include = "data[*].content,excerpt,headline,target.author.badge_v2"
        switch mode {
        case .web:
            let url = nextURL ?? "https://api.zhihu.com/topstory/recommend"
            let json = try await requestJSON(urlString: url, include: nextURL == nil ? include : nil, asGuest: false)
            return Self.parseFeedPage(from: json)

        case .guest:
            let url = nextURL ?? "https://api.zhihu.com/topstory/recommend"
            let json = try await requestJSON(urlString: url, include: nextURL == nil ? include : nil, asGuest: true)
            return Self.parseFeedPage(from: json)

        case .hybrid:
            if let nextURL {
                let json = try await requestJSON(urlString: nextURL, asGuest: !isLoggedIn)
                return Self.parseFeedPage(from: json)
            }
            async let primaryTask = requestJSON(
                urlString: "https://api.zhihu.com/topstory/recommend",
                include: include,
                asGuest: !isLoggedIn
            )
            async let hotFallbackTask = try? fetchHotList()

            do {
                let primaryJSON = try await primaryTask
                let primaryPage = Self.parseFeedPage(from: primaryJSON)
                if !primaryPage.items.isEmpty {
                    return primaryPage
                }
            } catch {
                if let hotCards = await hotFallbackTask, !hotCards.isEmpty {
                    return ZhihuPage(items: hotCards, nextURL: nil, isEnd: true)
                }
                throw error
            }

            if let hotCards = await hotFallbackTask, !hotCards.isEmpty {
                return ZhihuPage(items: hotCards, nextURL: nil, isEnd: true)
            }
            return ZhihuPage(items: [], nextURL: nil, isEnd: true)
        }
    }

    func fetchHotList() async throws -> [ZhihuFeedCard] {
        let url = "https://www.zhihu.com/api/v3/feed/topstory/hot-lists/total?limit=50&mobile=true"
        let json = try await requestJSON(urlString: url, asGuest: !isLoggedIn)
        let rawList = (json["data"] as? [[String: Any]]) ?? []
        return rawList.enumerated().compactMap { index, item in
            Self.parseFeedCard(from: item, rank: index + 1)
        }
    }

    func fetchFollowFeed(nextURL: String? = nil) async throws -> ZhihuPage<ZhihuFeedCard> {
        guard isLoggedIn else {
            throw ZhihuAPIError.loginRequired
        }
        let url = nextURL ?? "https://www.zhihu.com/api/v3/moments?limit=15&desktop=true"
        let json = try await requestJSON(urlString: url)
        return Self.parseFeedPage(from: json)
    }

    func fetchDailyLatest() async throws -> ZhihuDailySection {
        let json: [String: Any]
        do {
            json = try await requestJSON(urlString: "https://news-at.zhihu.com/api/4/stories/latest")
        } catch {
            json = try await requestJSON(urlString: "https://daily.zhihu.com/api/4/stories/latest")
        }
        return Self.parseDailySection(from: json)
    }

    func fetchDailyBefore(dateString: String) async throws -> ZhihuDailySection {
        let json: [String: Any]
        do {
            json = try await requestJSON(urlString: "https://news-at.zhihu.com/api/4/stories/before/\(dateString)")
        } catch {
            json = try await requestJSON(urlString: "https://daily.zhihu.com/api/4/stories/before/\(dateString)")
        }
        return Self.parseDailySection(from: json)
    }

    func fetchDailyStoryDetail(id: Int, fallbackTitle: String) async throws -> ZhihuArticleDetail {
        let json = try await requestJSON(urlString: "https://daily.zhihu.com/api/7/story/\(id)")
        let body = (json["body"] as? String) ?? ""
        let title = (json["title"] as? String) ?? fallbackTitle
        let imageSource = (json["image_source"] as? String) ?? "知乎日报精选"

        // 如果日报内包含知乎原文链接，提取出来便于跳转
        let author = ZhihuAuthor(
            id: "daily",
            name: "知乎日报",
            headline: imageSource,
            avatarURL: (json["image"] as? String) ?? "",
            urlToken: "",
            badgeTitle: "官方日报",
            followersCount: nil,
            isFollowing: false
        )

        return ZhihuArticleDetail(
            id: "daily-\(id)",
            route: .dailyStory(id: id, title: title),
            title: title,
            questionID: nil,
            author: author,
            htmlContent: body,
            voteupCount: 0,
            commentCount: 0,
            createdTime: nil,
            updatedTime: nil,
            ipInfo: nil,
            isPaidContent: false,
            votingState: 0,
            topics: ["知乎日报"],
            nextAnswerIDs: [],
            prevAnswerIDs: []
        )
    }

    func fetchHotSearchQueries() async -> [String] {
        guard let json = try? await requestJSON(urlString: "https://www.zhihu.com/api/v4/search/hot_search", asGuest: !isLoggedIn),
              let topSearch = json["top_search"] as? [String: Any],
              let words = topSearch["words"] as? [[String: Any]]
        else { return [] }
        return words.compactMap { ($0["display_query"] as? String) ?? ($0["query"] as? String) }
    }

    func searchContent(query: String, sort: String = "", contentType: String = "", nextURL: String? = nil) async throws -> ZhihuPage<ZhihuFeedCard> {
        let url: String
        if let nextURL {
            url = nextURL
        } else {
            var components = URLComponents(string: "https://www.zhihu.com/api/v4/search_v3")!
            var items: [URLQueryItem] = [
                URLQueryItem(name: "gk_version", value: "gz-gaokao"),
                URLQueryItem(name: "t", value: "general"),
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "correction", value: "1"),
                URLQueryItem(name: "offset", value: "0"),
                URLQueryItem(name: "limit", value: "20"),
                URLQueryItem(name: "search_source", value: (sort.isEmpty && contentType.isEmpty) ? "Normal" : "Filter"),
            ]
            if !sort.isEmpty {
                items.append(URLQueryItem(name: "sort", value: sort))
            }
            if !contentType.isEmpty {
                items.append(URLQueryItem(name: "vertical", value: contentType))
                items.append(URLQueryItem(name: "vertical_info", value: "0,0,0,0,0,0,0,0,0,0,0,0"))
            }
            components.queryItems = items
            url = components.url!.absoluteString
        }

        let json = try await requestJSON(
            urlString: url,
            include: nextURL == nil ? "data[*].highlight,object,type" : nil
        )
        let rawData = (json["data"] as? [[String: Any]]) ?? []
        var cards: [ZhihuFeedCard] = []
        for entry in rawData {
            guard (entry["type"] as? String) == "search_result",
                  let obj = entry["object"] as? [String: Any]
            else { continue }
            if let card = Self.parseTargetObject(obj, idPrefix: "search") {
                cards.append(card)
            }
        }
        let (next, isEnd) = Self.parsePaging(json)
        return ZhihuPage(items: cards, nextURL: next, isEnd: isEnd)
    }

    // MARK: - Content Detail, Question, Profile & Comments

    func fetchArticleOrAnswerDetail(route: ZhihuRoute) async throws -> ZhihuArticleDetail {
        switch route {
        case let .answer(id, fallbackTitle):
            let include = ".settings,content,paid_info,can_comment,excerpt,voteup_count,comment_count,ip_info,pagination_info,question.topics,reaction.relation.voting,author.badge_v2,relationship.voting"
            let json = try await requestJSON(
                urlString: "https://www.zhihu.com/api/v4/answers/\(id)",
                include: include
            )
            return Self.parseAnswerDetail(from: json, fallbackID: id, fallbackTitle: fallbackTitle)

        case let .article(id, fallbackTitle):
            let include = "content,topics,paid_info,can_comment,excerpt,voteup_count,comment_count,ip_info,relationship.voting,author.badge_v2"
            let json = try await requestJSON(
                urlString: "https://www.zhihu.com/api/v4/articles/\(id)",
                include: include
            )
            return Self.parseColumnArticleDetail(from: json, fallbackID: id, fallbackTitle: fallbackTitle)

        case let .pin(id):
            let json = try await requestJSON(
                urlString: "https://www.zhihu.com/api/v4/pins/\(id)",
                include: "topics"
            )
            return Self.parsePinDetail(from: json, fallbackID: id)

        case let .dailyStory(id, title):
            return try await fetchDailyStoryDetail(id: id, fallbackTitle: title)

        default:
            throw ZhihuAPIError.invalidURL
        }
    }

    func fetchQuestionDetail(questionID: String) async throws -> ZhihuQuestionDetail {
        let include = "read_count,visit_count,answer_count,voteup_count,comment_count,follower_count,detail,excerpt,author,relationship.is_following,topics"
        let json = try await requestJSON(
            urlString: "https://www.zhihu.com/api/v4/questions/\(questionID)",
            include: include
        )
        let title = HTMLContentParser.stripTags((json["title"] as? String) ?? "问题详情")
        let detail = (json["detail"] as? String) ?? ""
        let excerpt = HTMLContentParser.stripTags((json["excerpt"] as? String) ?? "")
        let answerCount = Self.intValue(json["answer_count"])
        let followerCount = Self.intValue(json["follower_count"])
        let visitCount = Self.intValue(json["visit_count"])
        let commentCount = Self.intValue(json["comment_count"])
        let rel = json["relationship"] as? [String: Any]
        let isFollowing = (rel?["is_following"] as? Bool) ?? false
        let topics = ((json["topics"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }

        return ZhihuQuestionDetail(
            id: questionID,
            title: title,
            detailHTML: detail,
            excerpt: excerpt,
            answerCount: answerCount,
            followerCount: followerCount,
            visitCount: visitCount,
            commentCount: commentCount,
            isFollowing: isFollowing,
            topics: topics
        )
    }

    func fetchQuestionAnswers(questionID: String, sortOrder: String = "default", nextURL: String? = nil) async throws -> ZhihuPage<ZhihuFeedCard> {
        let url = nextURL ?? "https://www.zhihu.com/api/v4/questions/\(questionID)/feeds?limit=20&order=\(sortOrder)&include=data%5B%2A%5D.is_normal%2Ccontent%2Cexcerpt%2Cvoteup_count%2Ccomment_count%2Ccreated_time%2Ctarget.author.badge_v2"
        let json = try await requestJSON(urlString: url)
        return Self.parseFeedPage(from: json)
    }

    func fetchComments(for route: ZhihuRoute, orderBy: String = "score", nextURL: String? = nil) async throws -> ZhihuPage<ZhihuComment> {
        let resourcePath: String
        switch route {
        case let .answer(id, _): resourcePath = "answers/\(id)"
        case let .article(id, _): resourcePath = "articles/\(id)"
        case let .pin(id): resourcePath = "pins/\(id)"
        case let .question(id, _): resourcePath = "questions/\(id)"
        default: return ZhihuPage(items: [], nextURL: nil, isEnd: true)
        }
        let url = nextURL ?? "https://www.zhihu.com/api/v4/comment_v5/\(resourcePath)/root_comment?order_by=\(orderBy)&limit=20&status=open"
        let extraHeaders = [
            "x-app-version": "11.12.0",
            "x-app-za": "OS=Android&Release=15&VersionName=11.12.0&VersionCode=41208&Product=com.zhihu.android&DeviceType=AndroidPhone",
        ]
        let json = try await requestJSON(urlString: url, extraHeaders: extraHeaders)
        let rawList = (json["data"] as? [[String: Any]]) ?? []
        let comments = rawList.compactMap { Self.parseComment(from: $0) }
        let (next, isEnd) = Self.parsePaging(json)
        return ZhihuPage(items: comments, nextURL: next, isEnd: isEnd)
    }

    func voteContent(route: ZhihuRoute, upvote: Bool) async throws -> Int {
        guard isLoggedIn else { throw ZhihuAPIError.loginRequired }
        switch route {
        case let .answer(id, _):
            let json = try await requestJSON(
                urlString: "https://www.zhihu.com/api/v4/answers/\(id)/voters",
                method: "POST",
                bodyJSON: ["type": upvote ? "up" : "neutral"]
            )
            return Self.intValue(json["voteup_count"])
        case let .article(id, _):
            let json = try await requestJSON(
                urlString: "https://www.zhihu.com/api/v4/articles/\(id)/voters",
                method: "POST",
                bodyJSON: ["voting": upvote ? 1 : 0]
            )
            return Self.intValue(json["voteup_count"])
        default:
            return 0
        }
    }

    func fetchPersonProfile(urlToken: String) async throws -> ZhihuPersonProfile {
        let include = "allow_message,is_followed,is_following,is_org,badge_v2,answer_count,follower_count,following_count,articles_count,question_count,pins_count,voteup_count,description,cover_url,ip_info"
        let json = try await requestJSON(
            urlString: "https://www.zhihu.com/api/v4/members/\(urlToken)",
            include: include
        )
        let author = Self.parseAuthor(from: json)
        return ZhihuPersonProfile(
            id: author.id,
            urlToken: author.urlToken.isEmpty ? urlToken : author.urlToken,
            name: author.name,
            headline: author.headline,
            descriptionText: HTMLContentParser.stripTags((json["description"] as? String) ?? ""),
            avatarURL: author.avatarURL,
            coverURL: json["cover_url"] as? String,
            badgeTitle: author.badgeTitle,
            ipInfo: json["ip_info"] as? String,
            answerCount: Self.intValue(json["answer_count"]),
            articlesCount: Self.intValue(json["articles_count"]),
            questionCount: Self.intValue(json["question_count"]),
            pinsCount: Self.intValue(json["pins_count"]),
            followerCount: Self.intValue(json["follower_count"]),
            followingCount: Self.intValue(json["following_count"]),
            voteupCount: Self.intValue(json["voteup_count"]),
            isFollowing: author.isFollowing
        )
    }

    func fetchPersonAnswers(urlToken: String, sortBy: String = "voteups", nextURL: String? = nil) async throws -> ZhihuPage<ZhihuFeedCard> {
        let include = "data[*].comment_count,content,voteup_count,created_time,updated_time,excerpt,paid_info,author.badge_v2,question"
        let url = nextURL ?? "https://www.zhihu.com/api/v4/members/\(urlToken)/answers?limit=20&offset=0&sort_by=\(sortBy)"
        let json = try await requestJSON(urlString: url, include: nextURL == nil ? include : nil)
        let rawList = (json["data"] as? [[String: Any]]) ?? []
        let items = rawList.compactMap { Self.parseTargetObject($0, idPrefix: "member-ans") }
        let (next, isEnd) = Self.parsePaging(json)
        return ZhihuPage(items: items, nextURL: next, isEnd: isEnd)
    }

    // MARK: - JSON Parsing Helpers

    private static func parseFeedPage(from json: [String: Any]) -> ZhihuPage<ZhihuFeedCard> {
        let rawData = (json["data"] as? [[String: Any]]) ?? []
        var cards: [ZhihuFeedCard] = []
        for entry in rawData {
            if let groupList = entry["list"] as? [[String: Any]] {
                for sub in groupList {
                    if let card = parseFeedCard(from: sub, rank: nil) {
                        cards.append(card)
                    }
                }
            } else if let card = parseFeedCard(from: entry, rank: nil) {
                cards.append(card)
            }
        }
        let (next, isEnd) = parsePaging(json)
        return ZhihuPage(items: cards, nextURL: next, isEnd: isEnd)
    }

    private static func parsePaging(_ json: [String: Any]) -> (String?, Bool) {
        guard let paging = json["paging"] as? [String: Any] else {
            return (nil, true)
        }
        let isEnd = (paging["is_end"] as? Bool) ?? (paging["isEnd"] as? Bool) ?? false
        let next = (paging["next"] as? String)?.replacingOccurrences(of: "http://", with: "https://")
        return (isEnd ? nil : next, isEnd)
    }

    private static func parseFeedCard(from dict: [String: Any], rank: Int?) -> ZhihuFeedCard? {
        let feedType = (dict["type"] as? String) ?? ""
        if feedType.contains("advert") || dict["ad"] != nil || dict["adjson"] != nil {
            return ZhihuFeedCard(
                id: "ad-\(UUID().uuidString)",
                title: "广告推广",
                excerpt: "",
                author: nil,
                voteupCount: 0,
                commentCount: 0,
                createdTime: nil,
                thumbnailURL: nil,
                isPaidContent: false,
                isAd: true,
                heatText: nil,
                rank: nil,
                route: .question(id: "0")
            )
        }

        let target = (dict["target"] as? [String: Any]) ?? dict
        var card = parseTargetObject(target, idPrefix: stringID(dict["id"]), rank: rank)

        if let detailText = dict["detail_text"] as? String, !detailText.isEmpty, let existing = card {
            card = ZhihuFeedCard(
                id: existing.id,
                title: existing.title,
                excerpt: existing.excerpt,
                author: existing.author,
                voteupCount: existing.voteupCount,
                commentCount: existing.commentCount,
                createdTime: existing.createdTime,
                thumbnailURL: existing.thumbnailURL ?? extractThumbnail(from: dict),
                isPaidContent: existing.isPaidContent,
                isAd: existing.isAd,
                heatText: detailText,
                rank: rank,
                route: existing.route
            )
        }
        return card
    }

    private static func parseTargetObject(_ target: [String: Any], idPrefix: String, rank: Int? = nil) -> ZhihuFeedCard? {
        let targetType = (target["type"] as? String) ?? ""
        let targetID = stringID(target["id"])
        guard !targetID.isEmpty else { return nil }

        let authorDict = target["author"] as? [String: Any]
        let author = authorDict.map { parseAuthor(from: $0) }
        let paidInfo = target["paid_info"]
        let labelInfo = target["label_info"] as? [String: Any]
        let isPaid = (paidInfo != nil && !(paidInfo is NSNull))
            || ((labelInfo?["text"] as? String)?.contains("盐选") == true)

        let rawExcerpt = (target["excerpt"] as? String)
            ?? (target["excerpt_new"] as? String)
            ?? (target["excerpt_title"] as? String)
            ?? ""
        let excerpt = HTMLContentParser.stripTags(rawExcerpt)
        let voteCount = intValue(target["voteup_count"] ?? target["like_count"] ?? target["follower_count"])
        let commentCount = intValue(target["comment_count"] ?? target["answer_count"])
        let createdTime = doubleValue(target["created_time"] ?? target["created"] ?? target["updated_time"])
        let thumb = extractThumbnail(from: target)

        let route: ZhihuRoute
        let title: String

        switch targetType {
        case "answer":
            let qDict = target["question"] as? [String: Any]
            let qTitle = HTMLContentParser.stripTags((qDict?["title"] as? String) ?? (target["title"] as? String) ?? "回答")
            title = qTitle
            route = .answer(id: targetID, questionTitle: qTitle)

        case "article":
            let t = HTMLContentParser.stripTags((target["title"] as? String) ?? "专栏文章")
            title = t
            route = .article(id: targetID, title: t)

        case "question":
            let t = HTMLContentParser.stripTags((target["title"] as? String) ?? "知乎问题")
            title = t
            route = .question(id: targetID, title: t)

        case "pin", "moments_pin":
            let t = HTMLContentParser.stripTags((target["excerpt_title"] as? String) ?? excerpt)
            title = t.isEmpty ? "\(author?.name ?? "知友") 的想法" : String(t.prefix(50))
            route = .pin(id: targetID)

        default:
            if let qDict = target["question"] as? [String: Any], let qTitle = qDict["title"] as? String {
                let clean = HTMLContentParser.stripTags(qTitle)
                title = clean
                route = .answer(id: targetID, questionTitle: clean)
            } else if let rawTitle = target["title"] as? String, !rawTitle.isEmpty {
                let clean = HTMLContentParser.stripTags(rawTitle)
                title = clean
                if let url = target["url"] as? String, url.contains("questions") {
                    route = .question(id: targetID, title: clean)
                } else {
                    route = .article(id: targetID, title: clean)
                }
            } else {
                return nil
            }
        }

        let uniqueID = idPrefix.isEmpty ? "\(targetType)-\(targetID)" : "\(idPrefix)-\(targetType)-\(targetID)"
        return ZhihuFeedCard(
            id: uniqueID,
            title: title,
            excerpt: excerpt,
            author: author,
            voteupCount: voteCount,
            commentCount: commentCount,
            createdTime: createdTime,
            thumbnailURL: thumb,
            isPaidContent: isPaid,
            isAd: false,
            heatText: nil,
            rank: rank,
            route: route
        )
    }

    private static func extractThumbnail(from dict: [String: Any]) -> String? {
        if let thumb = dict["thumbnail"] as? String, thumb.hasPrefix("http") {
            return thumb
        }
        if let children = dict["children"] as? [[String: Any]],
           let img = children.first?["thumbnail"] as? String,
           img.hasPrefix("http")
        {
            return img
        }
        if let thumbInfo = dict["thumbnail_extra_info"] as? [String: Any],
           let url = thumbInfo["url"] as? String,
           url.hasPrefix("http")
        {
            return url
        }
        if let imageUrl = dict["image_url"] as? String, imageUrl.hasPrefix("http") {
            return imageUrl
        }
        return nil
    }

    private static func parseAuthor(from dict: [String: Any]) -> ZhihuAuthor {
        let id = stringID(dict["id"])
        let name = (dict["name"] as? String) ?? "匿名知友"
        let headline = HTMLContentParser.stripTags((dict["headline"] as? String) ?? "")
        let avatar = (dict["avatar_url"] as? String) ?? ""
        let token = (dict["url_token"] as? String) ?? ""
        let badgeV2 = dict["badge_v2"] as? [String: Any]
        let badgeTitle = (badgeV2?["title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let followers = (dict["follower_count"] != nil) ? intValue(dict["follower_count"]) : nil
        let isFollowing = (dict["is_following"] as? Bool) ?? false

        return ZhihuAuthor(
            id: id.isEmpty ? UUID().uuidString : id,
            name: name,
            headline: headline,
            avatarURL: avatar,
            urlToken: token,
            badgeTitle: badgeTitle,
            followersCount: followers,
            isFollowing: isFollowing
        )
    }

    private static func parseAnswerDetail(from json: [String: Any], fallbackID: String, fallbackTitle: String?) -> ZhihuArticleDetail {
        let id = stringID(json["id"]).isEmpty ? fallbackID : stringID(json["id"])
        let qDict = json["question"] as? [String: Any]
        let qID = stringID(qDict?["id"])
        let title = HTMLContentParser.stripTags((qDict?["title"] as? String) ?? fallbackTitle ?? "回答详情")
        let author = (json["author"] as? [String: Any]).map(parseAuthor)
            ?? ZhihuAuthor(id: "anon", name: "知乎用户", headline: "", avatarURL: "", urlToken: "", badgeTitle: nil, followersCount: nil, isFollowing: false)
        let content = (json["content"] as? String) ?? (json["excerpt"] as? String) ?? ""
        let paidInfo = json["paid_info"]
        let isPaid = paidInfo != nil && !(paidInfo is NSNull)
        let rel = json["relationship"] as? [String: Any]
        let voting = intValue(rel?["voting"])
        let topics = ((qDict?["topics"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }

        let pagination = json["pagination_info"] as? [String: Any]
        let nextIDs = ((pagination?["next_answer_ids"] as? [Any]) ?? []).map(stringID).filter { !$0.isEmpty }
        let prevIDs = ((pagination?["prev_answer_ids"] as? [Any]) ?? []).map(stringID).filter { !$0.isEmpty }

        return ZhihuArticleDetail(
            id: id,
            route: .answer(id: id, questionTitle: title),
            title: title,
            questionID: qID.isEmpty ? nil : qID,
            author: author,
            htmlContent: content,
            voteupCount: intValue(json["voteup_count"]),
            commentCount: intValue(json["comment_count"]),
            createdTime: doubleValue(json["created_time"]),
            updatedTime: doubleValue(json["updated_time"]),
            ipInfo: json["ip_info"] as? String,
            isPaidContent: isPaid,
            votingState: voting,
            topics: topics,
            nextAnswerIDs: nextIDs,
            prevAnswerIDs: prevIDs
        )
    }

    private static func parseColumnArticleDetail(from json: [String: Any], fallbackID: String, fallbackTitle: String?) -> ZhihuArticleDetail {
        let id = stringID(json["id"]).isEmpty ? fallbackID : stringID(json["id"])
        let title = HTMLContentParser.stripTags((json["title"] as? String) ?? fallbackTitle ?? "专栏文章")
        let author = (json["author"] as? [String: Any]).map(parseAuthor)
            ?? ZhihuAuthor(id: "anon", name: "知乎作者", headline: "", avatarURL: "", urlToken: "", badgeTitle: nil, followersCount: nil, isFollowing: false)
        let content = (json["content"] as? String) ?? ""
        let rel = json["relationship"] as? [String: Any]
        let voting = intValue(rel?["voting"])
        let topics = ((json["topics"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }

        return ZhihuArticleDetail(
            id: id,
            route: .article(id: id, title: title),
            title: title,
            questionID: nil,
            author: author,
            htmlContent: content,
            voteupCount: intValue(json["voteup_count"]),
            commentCount: intValue(json["comment_count"]),
            createdTime: doubleValue(json["created"] ?? json["created_time"]),
            updatedTime: doubleValue(json["updated"] ?? json["updated_time"]),
            ipInfo: json["ip_info"] as? String,
            isPaidContent: json["paid_info"] != nil && !(json["paid_info"] is NSNull),
            votingState: voting,
            topics: topics,
            nextAnswerIDs: [],
            prevAnswerIDs: []
        )
    }

    private static func parsePinDetail(from json: [String: Any], fallbackID: String) -> ZhihuArticleDetail {
        let id = stringID(json["id"]).isEmpty ? fallbackID : stringID(json["id"])
        let author = (json["author"] as? [String: Any]).map(parseAuthor)
            ?? ZhihuAuthor(id: "anon", name: "知友", headline: "", avatarURL: "", urlToken: "", badgeTitle: nil, followersCount: nil, isFollowing: false)

        var htmlParts: [String] = []
        if let contentBlocks = json["content"] as? [[String: Any]] {
            for block in contentBlocks {
                let bType = (block["type"] as? String) ?? ""
                if bType == "text", let text = block["content"] as? String {
                    htmlParts.append("<p>\(text)</p>")
                } else if bType == "image", let url = (block["original_url"] as? String) ?? (block["url"] as? String) {
                    htmlParts.append("<figure><img src=\"\(url)\"/></figure>")
                }
            }
        }
        if htmlParts.isEmpty, let rawHtml = json["content_html"] as? String {
            htmlParts.append(rawHtml)
        }

        let topics = ((json["topics"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }
        return ZhihuArticleDetail(
            id: id,
            route: .pin(id: id),
            title: "\(author.name) 的想法",
            questionID: nil,
            author: author,
            htmlContent: htmlParts.joined(separator: "\n"),
            voteupCount: intValue(json["like_count"] ?? json["reaction_count"]),
            commentCount: intValue(json["comment_count"]),
            createdTime: doubleValue(json["created"]),
            updatedTime: doubleValue(json["updated"]),
            ipInfo: json["ip_info"] as? String,
            isPaidContent: false,
            votingState: 0,
            topics: topics,
            nextAnswerIDs: [],
            prevAnswerIDs: []
        )
    }

    private static func parseDailySection(from json: [String: Any]) -> ZhihuDailySection {
        let date = (json["date"] as? String) ?? ""
        let rawStories = (json["stories"] as? [[String: Any]]) ?? []
        let stories: [ZhihuDailyStory] = rawStories.compactMap { item in
            let id = intValue(item["id"])
            guard id > 0 else { return nil }
            let title = (item["title"] as? String) ?? ""
            let hint = (item["hint"] as? String) ?? ""
            let images = (item["images"] as? [String]) ?? []
            let img = images.first ?? (item["image"] as? String)
            return ZhihuDailyStory(id: id, title: title, hint: hint, imageURL: img, dateString: date)
        }
        return ZhihuDailySection(dateString: date, stories: stories)
    }

    private static func parseComment(from dict: [String: Any]) -> ZhihuComment? {
        let id = stringID(dict["id"])
        guard !id.isEmpty else { return nil }
        let authorDict = (dict["author"] as? [String: Any])
        let memberDict = (authorDict?["member"] as? [String: Any]) ?? authorDict ?? [:]
        let author = parseAuthor(from: memberDict)
        let content = HTMLContentParser.stripTags((dict["content"] as? String) ?? "")
        let created = doubleValue(dict["created_time"]) ?? 0
        let likes = intValue(dict["like_count"] ?? dict["vote_count"])
        let liked = (dict["liked"] as? Bool) ?? (dict["voting"] as? Bool) ?? false

        var ipInfo: String?
        if let tags = dict["comment_tag"] as? [[String: Any]] {
            ipInfo = tags.first(where: { ($0["type"] as? String) == "ip_info" })?["text"] as? String
        }

        let replyAuthorDict = (dict["reply_to_author"] as? [String: Any])
        let replyMember = (replyAuthorDict?["member"] as? [String: Any]) ?? replyAuthorDict
        let replyName = replyMember?["name"] as? String

        let rawChildren = (dict["child_comments"] as? [[String: Any]]) ?? []
        let children = rawChildren.compactMap { parseComment(from: $0) }
        let childCount = max(children.count, intValue(dict["child_comment_count"]))

        return ZhihuComment(
            id: id,
            author: author,
            contentText: content,
            createdTime: created,
            likeCount: likes,
            isLiked: liked,
            ipInfo: ipInfo,
            replyToAuthorName: replyName,
            childComments: children,
            childCommentCount: childCount
        )
    }

    private static func stringID(_ raw: Any?) -> String {
        if let s = raw as? String { return s }
        if let n = raw as? NSNumber { return n.stringValue }
        return ""
    }

    private static func intValue(_ raw: Any?) -> Int {
        if let i = raw as? Int { return i }
        if let n = raw as? NSNumber { return n.intValue }
        if let s = raw as? String, let i = Int(s) { return i }
        return 0
    }

    private static func doubleValue(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d }
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String, let d = Double(s) { return d }
        return nil
    }
}

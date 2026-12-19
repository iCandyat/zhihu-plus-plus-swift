/*
 * Zhihu++ Swift - Free & Ad-Free Zhihu iOS client with Liquid Glass UI.
 * Copyright (C) 2024-2026, zly2006 <i@zly2006.me> and contributors.
 * SPDX-License-Identifier: AGPL-3.0-only
 */

import Foundation
import NaturalLanguage

/// AI 内容总结与智能抽词引擎：支持 OpenAI 兼容大模型接口（DeepSeek / Qwen / OpenAI 等），未配置 Key 时回退端侧 `NaturalLanguage` TextRank 摘要。
enum AISummaryService {
    struct SummaryResult: Hashable {
        let overview: String
        let keyPoints: [String]
        let keywords: [String]
        let poweredByLLM: Bool
    }

    static func summarize(
        title: String,
        plainText: String,
        endpoint: String,
        apiKey: String,
        modelName: String
    ) async -> SummaryResult {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let keywords = extractLocalKeywords(from: "\(title)\n\(plainText)", limit: 6)

        if !trimmedKey.isEmpty, let url = URL(string: endpoint.trimmingCharacters(in: .whitespacesAndNewlines)) {
            if let remote = try? await requestLLMSummary(
                title: title,
                plainText: plainText,
                url: url,
                apiKey: trimmedKey,
                modelName: modelName,
                fallbackKeywords: keywords
            ) {
                return remote
            }
        }

        return localExtractiveSummary(title: title, plainText: plainText, keywords: keywords)
    }

    private static func requestLLMSummary(
        title: String,
        plainText: String,
        url: URL,
        apiKey: String,
        modelName: String,
        fallbackKeywords: [String]
    ) async throws -> SummaryResult {
        let excerpt = String(plainText.prefix(6000))
        let prompt = """
        请用中文对以下知乎内容做结构化精炼总结。
        输出格式要求：
        第一段：一句话核心结论（不超过 70 字）。
        随后列出 3 到 4 条以 "- " 开头的核心论点或事实要点。

        标题：\(title)
        正文：
        \(excerpt)
        """

        let body: [String: Any] = [
            "model": modelName.isEmpty ? "gpt-4o-mini" : modelName,
            "temperature": 0.3,
            "messages": [
                ["role": "system", "content": "你是 Zhihu++ 内置的无广告客观阅读助手，擅长提炼长文核心观点、识别软文水文。"],
                ["role": "user", "content": prompt],
            ],
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String
        else {
            throw URLError(.cannotParseResponse)
        }

        let lines = content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var overview = ""
        var bullets: [String] = []
        for line in lines {
            if line.hasPrefix("- ") || line.hasPrefix("• ") || line.hasPrefix("* ") {
                bullets.append(String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces))
            } else if overview.isEmpty {
                overview = line.replacingOccurrences(of: "核心结论：", with: "")
            } else {
                bullets.append(line)
            }
        }

        if overview.isEmpty {
            overview = bullets.first ?? "已完成 AI 总结"
        }

        return SummaryResult(
            overview: overview,
            keyPoints: Array(bullets.prefix(5)),
            keywords: fallbackKeywords,
            poweredByLLM: true
        )
    }

    static func localExtractiveSummary(title: String, plainText: String, keywords: [String]) -> SummaryResult {
        let sentenceTokenizer = NLTokenizer(unit: .sentence)
        sentenceTokenizer.string = plainText
        var sentences: [String] = []
        sentenceTokenizer.enumerateTokens(in: plainText.startIndex..<plainText.endIndex) { range, _ in
            let s = plainText[range].trimmingCharacters(in: .whitespacesAndNewlines)
            if s.count >= 14 && s.count <= 160 {
                sentences.append(s)
            }
            return sentences.count < 80
        }

        if sentences.isEmpty {
            let short = String(plainText.prefix(140)).trimmingCharacters(in: .whitespacesAndNewlines)
            return SummaryResult(
                overview: short.isEmpty ? title : short,
                keyPoints: [],
                keywords: keywords,
                poweredByLLM: false
            )
        }

        let keywordSet = Set(keywords.map { $0.lowercased() })
        let scored = sentences.enumerated().map { index, sentence -> (Int, Double, String) in
            var score = 0.0
            for kw in keywordSet where sentence.lowercased().contains(kw) {
                score += 2.2
            }
            if index == 0 { score += 1.8 }
            if index == sentences.count - 1 { score += 1.1 }
            score += min(1.5, Double(sentence.count) / 70.0)
            return (index, score, sentence)
        }

        let topSentences = scored
            .sorted { $0.1 > $1.1 }
            .prefix(4)
            .sorted { $0.0 < $1.0 }
            .map(\.2)

        let overview = topSentences.first ?? title
        let points = Array(topSentences.dropFirst())

        return SummaryResult(
            overview: overview,
            keyPoints: points,
            keywords: keywords,
            poweredByLLM: false
        )
    }

    /// 使用 Apple `NLTokenizer` + 词频位置加权提取候选屏蔽词与主题词。
    static func extractLocalKeywords(from text: String, limit: Int = 8) -> [String] {
        let sample = String(text.prefix(12000))
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = sample

        let stopWords: Set<String> = [
            "我们", "你们", "他们", "这个", "那个", "就是", "一个", "可以", "没有", "因为",
            "所以", "如果", "但是", "还是", "已经", "自己", "什么", "怎么", "不是", "需要",
            "可能", "非常", "或者", "以及", "通过", "进行", "时候", "问题", "回答", "知乎",
        ]

        var counts: [String: Double] = [:]
        var position = 0
        tokenizer.enumerateTokens(in: sample.startIndex..<sample.endIndex) { range, _ in
            let token = String(sample[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            position += 1
            guard token.count >= 2, token.count <= 10 else { return true }
            guard !stopWords.contains(token) else { return true }
            guard token.rangeOfCharacter(from: .letters) != nil else { return true }
            let positionBoost = position < 40 ? 1.6 : 1.0
            counts[token, default: 0] += positionBoost
            return true
        }

        return counts
            .sorted { $0.value > $1.value }
            .prefix(limit)
            .map(\.key)
    }
}

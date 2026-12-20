/*
 * Zhihu++ Swift - Free & Ad-Free Zhihu iOS client with Liquid Glass UI.
 * Copyright (C) 2024-2026, zly2006 <i@zly2006.me> and contributors.
 * SPDX-License-Identifier: AGPL-3.0-only
 */

import Foundation

enum HTMLContentParser {
    struct Block: Identifiable, Hashable {
        enum Kind: Hashable {
            case heading(level: Int, text: String)
            case paragraph(String)
            case quote(String)
            case code(String)
            case image(url: URL, caption: String?)
            case divider
        }

        let id = UUID()
        let kind: Kind
    }

    static func stripTags(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        var text = raw
            .replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "</p>", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = decodeEntities(text)
        return text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    static func decodeEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&ldquo;", with: "“")
            .replacingOccurrences(of: "&rdquo;", with: "”")
            .replacingOccurrences(of: "&mdash;", with: "—")
            .replacingOccurrences(of: "&hellip;", with: "…")
    }

    static func parseBlocks(from html: String) -> [Block] {
        guard !html.isEmpty else { return [] }
        var cleaned = html
            .replacingOccurrences(of: "<noscript>[\\s\\S]*?</noscript>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "<style>[\\s\\S]*?</style>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "<script>[\\s\\S]*?</script>", with: "", options: .regularExpression)

        let tokenPattern = #"(?is)<figure\b[^>]*>.*?</figure>|<pre\b[^>]*>.*?</pre>|<blockquote\b[^>]*>.*?</blockquote>|<h([1-6])\b[^>]*>.*?</h\1>|<hr\s*/?>|<img\b[^>]*>|<p\b[^>]*>.*?</p>|<li\b[^>]*>.*?</li>"#
        guard let regex = try? NSRegularExpression(pattern: tokenPattern) else {
            return fallbackParagraphs(from: cleaned)
        }

        let nsString = cleaned as NSString
        let matches = regex.matches(in: cleaned, range: NSRange(location: 0, length: nsString.length))
        if matches.isEmpty {
            return fallbackParagraphs(from: cleaned)
        }

        var blocks: [Block] = []
        for match in matches {
            let chunk = nsString.substring(with: match.range)
            let lower = chunk.lowercased()

            if lower.hasPrefix("<hr") {
                blocks.append(Block(kind: .divider))
            } else if lower.hasPrefix("<figure") || lower.hasPrefix("<img") {
                if let url = extractBestImageURL(from: chunk) {
                    let caption = extractTagText(tag: "figcaption", from: chunk)
                    blocks.append(Block(kind: .image(url: url, caption: caption)))
                }
            } else if lower.hasPrefix("<pre") {
                let code = decodeEntities(
                    chunk
                        .replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
                        .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                ).trimmingCharacters(in: .newlines)
                if !code.isEmpty {
                    blocks.append(Block(kind: .code(code)))
                }
            } else if lower.hasPrefix("<blockquote") {
                let quote = stripTags(chunk)
                if !quote.isEmpty {
                    blocks.append(Block(kind: .quote(quote)))
                }
            } else if lower.hasPrefix("<h") {
                let levelChar = lower.dropFirst(2).first ?? "2"
                let level = Int(String(levelChar)) ?? 2
                let heading = stripTags(chunk)
                if !heading.isEmpty {
                    blocks.append(Block(kind: .heading(level: level, text: heading)))
                }
            } else if lower.hasPrefix("<li") {
                let item = stripTags(chunk)
                if !item.isEmpty {
                    blocks.append(Block(kind: .paragraph("• " + item)))
                }
            } else {
                if let imgURL = extractBestImageURL(from: chunk) {
                    blocks.append(Block(kind: .image(url: imgURL, caption: nil)))
                }
                let text = stripTags(chunk)
                if !text.isEmpty {
                    blocks.append(Block(kind: .paragraph(text)))
                }
            }
        }

        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return blocks.isEmpty ? fallbackParagraphs(from: cleaned) : blocks
    }

    /// 优先提取无水印原图 URL（`data-original-token` / `data-original` / `data-actualsrc`）。
    static func extractBestImageURL(from htmlChunk: String) -> URL? {
        if let token = extractAttribute("data-original-token", from: htmlChunk),
           token.hasPrefix("v2-")
        {
            if let url = URL(string: "https://pic1.zhimg.com/\(token)") {
                return url
            }
        }
        let candidates = [
            "data-original",
            "data-actualsrc",
            "data-default-watermark-src",
            "src",
        ]
        for attr in candidates {
            if let raw = extractAttribute(attr, from: htmlChunk),
               raw.hasPrefix("http"),
               let url = URL(string: raw)
            {
                return url
            }
        }
        return nil
    }

    private static func extractAttribute(_ name: String, from html: String) -> String? {
        let pattern = #"\#(name)\s*=\s*["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return nil
        }
        let ns = html as NSString
        guard let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1
        else {
            return nil
        }
        let value = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private static func extractTagText(tag: String, from html: String) -> String? {
        let pattern = #"(?is)<\#(tag)\b[^>]*>(.*?)</\#(tag)>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = html as NSString
        guard let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1
        else { return nil }
        let raw = ns.substring(with: match.range(at: 1))
        let stripped = stripTags(raw)
        return stripped.isEmpty ? nil : stripped
    }

    private static func fallbackParagraphs(from html: String) -> [Block] {
        stripTags(html)
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { Block(kind: .paragraph($0)) }
    }
}

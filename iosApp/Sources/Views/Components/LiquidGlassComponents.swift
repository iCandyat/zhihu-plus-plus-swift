/*
 * Zhihu++ Swift - Free & Ad-Free Zhihu iOS client with Liquid Glass UI.
 * Copyright (C) 2024-2026, zly2006 <i@zly2006.me> and contributors.
 * SPDX-License-Identifier: AGPL-3.0-only
 */

import SwiftUI

// MARK: - Liquid Glass Design Tokens & Reusable Surfaces (iOS 26 / 27.3+)

struct LiquidGlassTagPill: View {
    let text: String
    var systemImage: String?
    var tint: Color = .blue

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
            }
            Text(text)
                .font(.caption.weight(.medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .glassEffect(.regular.tint(tint.opacity(0.22)), in: .capsule)
    }
}

struct FeedCardRowView: View {
    let card: ZhihuFeedCard
    let accentColor: Color
    var onBlockAuthor: ((String) -> Void)?
    var onExtractKeywords: ((ZhihuFeedCard) -> Void)?
    var onToggleBookmark: ((ZhihuFeedCard) -> Void)?
    var isBookmarked: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if let rank = card.rank {
                    Text("\(rank)")
                        .font(.system(.subheadline, design: .rounded).weight(.heavy))
                        .foregroundStyle(rank <= 3 ? .white : .primary)
                        .frame(width: 26, height: 26)
                        .background(
                            rank == 1 ? Color.red :
                                (rank == 2 ? Color.orange :
                                    (rank == 3 ? Color.yellow.opacity(0.85) : Color.secondary.opacity(0.16))),
                            in: .rect(cornerRadius: 8)
                        )
                } else if let author = card.author {
                    AvatarView(urlString: author.avatarURL, size: 22)
                    Text(author.name)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let badge = author.badgeTitle {
                        Text(badge)
                            .font(.caption2)
                            .foregroundStyle(accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(accentColor.opacity(0.12), in: .capsule)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Text(card.route.badgeLabel)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(.quaternary.opacity(0.6), in: .capsule)
            }

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(card.title)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)

                    if !card.excerpt.isEmpty {
                        Text(card.excerpt)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                }

                if let thumb = card.thumbnailURL, let url = URL(string: thumb) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case let .success(image):
                            image
                                .resizable()
                                .scaledToFill()
                        default:
                            Rectangle()
                                .fill(.quaternary)
                                .overlay {
                                    Image(systemName: "photo")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                        }
                    }
                    .frame(width: 88, height: 66)
                    .clipShape(.rect(cornerRadius: 12))
                }
            }

            HStack(spacing: 12) {
                if let heat = card.heatText, !heat.isEmpty {
                    Label(heat, systemImage: "flame.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                } else {
                    Label("\(ZhihuFormatters.compactCount(card.voteupCount)) 赞同", systemImage: "hand.thumbsup")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Label("\(ZhihuFormatters.compactCount(card.commentCount)) 评论", systemImage: "bubble.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let created = card.createdTime {
                    Text(ZhihuFormatters.relativeTime(created))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                if isBookmarked {
                    Image(systemName: "bookmark.fill")
                        .font(.caption)
                        .foregroundStyle(accentColor)
                }
            }
        }
        .padding(15)
        .background(.regularMaterial, in: .rect(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(.white.opacity(0.14), lineWidth: 0.6)
        )
        .contextMenu {
            if let onToggleBookmark {
                Button {
                    onToggleBookmark(card)
                } label: {
                    Label(isBookmarked ? "取消本地收藏" : "加入本地收藏", systemImage: isBookmarked ? "bookmark.slash" : "bookmark")
                }
            }
            if let onExtractKeywords {
                Button {
                    onExtractKeywords(card)
                } label: {
                    Label("提取关键词屏蔽", systemImage: "sparkles.rectangle.stack")
                }
            }
            if let author = card.author, !author.name.isEmpty, let onBlockAuthor {
                Button(role: .destructive) {
                    onBlockAuthor(author.name)
                } label: {
                    Label("屏蔽作者「\(author.name)」", systemImage: "person.slash")
                }
            }
            if let shareURL = card.route.shareURL {
                ShareLink(item: shareURL) {
                    Label("分享直达链接", systemImage: "square.and.arrow.up")
                }
            }
        }
    }
}

struct AvatarView: View {
    let urlString: String
    var size: CGFloat = 32

    var body: some View {
        if let url = URL(string: urlString), !urlString.isEmpty {
            AsyncImage(url: url) { phase in
                switch phase {
                case let .success(image):
                    image.resizable().scaledToFill()
                default:
                    placeholder
                }
            }
            .frame(width: size, height: size)
            .clipShape(.circle)
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        Circle()
            .fill(.quaternary)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.46))
                    .foregroundStyle(.secondary)
            }
    }
}

/// 挂载于 `TabView.tabViewBottomAccessory` 的液态玻璃朗读迷你控制条。
struct SpeechAccessoryBar: View {
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    let speech: SpeechPlayerManager
    var onTapOpen: (ZhihuRoute) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.blue)
                .symbolEffect(.variableColor.iterative, isActive: speech.isPlaying)

            VStack(alignment: .leading, spacing: 2) {
                Text(speech.currentTitle)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                if placement != .inline {
                    ProgressView(value: speech.progress)
                        .progressViewStyle(.linear)
                        .tint(.blue)
                }
            }
            .contentShape(.rect)
            .onTapGesture {
                if let route = speech.currentRoute {
                    onTapOpen(route)
                }
            }

            Spacer(minLength: 4)

            Button {
                speech.togglePlayPause()
            } label: {
                Image(systemName: speech.isPlaying ? "pause.fill" : "play.fill")
                    .font(.subheadline.weight(.bold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)

            Button {
                speech.stop()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }
}

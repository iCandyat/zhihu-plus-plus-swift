/*
 * Zhihu++ Swift - Free & Ad-Free Zhihu iOS client with Liquid Glass UI.
 * Copyright (C) 2024-2026, zly2006 <i@zly2006.me> and contributors.
 * SPDX-License-Identifier: AGPL-3.0-only
 */

import CryptoKit
import Foundation

/// 知乎 `x-zse-96` v2 (`2.0_...`) 签名算法纯 Swift 实现（源自上游 `ZseSigner.kt` 与 `ZhihuFetchSignature.kt`）。
enum ZseSigner {
    static let webZse93 = "101_3_3.0"
    static let apiZse93 = "101_1_1.0"

    private static let zk: [UInt32] = [
        1170614578, 1024848638, 1413669199, 3951632832, 3528873006, 2921909214, 4151847688, 3997739139,
        1933479194, 3323781115, 3888513386, 460404854, 3747539722, 2403641034, 2615871395, 2119585428,
        2265697227, 2035090028, 2773447226, 4289380121, 4217216195, 2200601443, 3051914490, 1579901135,
        1321810770, 456816404, 2903323407, 4065664991, 330002838, 3506006750, 363569021, 2347096187,
    ]

    private static let zb: [UInt8] = [
        20, 223, 245, 7, 248, 2, 194, 209, 87, 6, 227, 253, 240, 128, 222, 91, 237, 9, 125, 157, 230,
        93, 252, 205, 90, 79, 144, 199, 159, 197, 186, 167, 39, 37, 156, 198, 38, 42, 43, 168, 217,
        153, 15, 103, 80, 189, 71, 191, 97, 84, 247, 95, 36, 69, 14, 35, 12, 171, 28, 114, 178, 148,
        86, 182, 32, 83, 158, 109, 22, 255, 94, 238, 151, 85, 77, 124, 254, 18, 4, 26, 123, 176, 232,
        193, 131, 172, 143, 142, 150, 30, 10, 146, 162, 62, 224, 218, 196, 229, 1, 192, 213, 27, 110,
        56, 231, 180, 138, 107, 242, 187, 54, 120, 19, 44, 117, 228, 215, 203, 53, 239, 251, 127, 81,
        11, 133, 96, 204, 132, 41, 115, 73, 55, 249, 147, 102, 48, 122, 145, 106, 118, 74, 190, 29, 16,
        174, 5, 177, 129, 63, 113, 99, 31, 161, 76, 246, 34, 211, 13, 60, 68, 207, 160, 65, 111, 82,
        165, 67, 169, 225, 57, 112, 244, 155, 51, 236, 200, 233, 58, 61, 47, 100, 137, 185, 64, 17, 70,
        234, 163, 219, 108, 170, 166, 59, 149, 52, 105, 24, 212, 78, 173, 45, 0, 116, 226, 119, 136,
        206, 135, 175, 195, 25, 92, 121, 208, 126, 139, 3, 75, 141, 21, 130, 98, 241, 40, 154, 66, 184,
        49, 181, 46, 243, 88, 101, 183, 8, 23, 72, 188, 104, 179, 210, 134, 250, 201, 164, 89, 216,
        202, 220, 50, 221, 152, 140, 33, 235, 214,
    ]

    private static let alphabet: [Character] = Array("6fpLRqJO8M/c3jnYxFkUVC4ZIG12SiH=5v0mXDazWBTsuw7QetbKdoPyAl+hN9rgE")
    private static let key16: [UInt8] = Array("059053f7d15e01d7".utf8)

    static func createZse96Header(
        zse93: String,
        url: URL,
        dc0: String?,
        body: String? = nil,
        seed: Int = Int.random(in: 0..<127)
    ) -> String {
        let fullString = url.absoluteString
        let pathname: String
        if let schemeRange = fullString.range(of: "//") {
            let afterScheme = fullString[schemeRange.upperBound...]
            if let slashIndex = afterScheme.firstIndex(of: "/") {
                pathname = String(afterScheme[slashIndex...])
            } else {
                pathname = "/"
            }
        } else {
            pathname = url.path.isEmpty ? "/" : url.path
        }

        var parts: [String] = [zse93, pathname]
        if let dc0, !dc0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append(dc0)
        }
        if let body, !body.isEmpty {
            parts.append(body)
        }
        let signSource = parts.joined(separator: "+")
        let md5 = md5Hex(signSource)
        return "2.0_\(encryptZseV4(input: md5, seed: seed))"
    }

    static func md5Hex(_ input: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func encryptZseV4(input: String, seed: Int = Int.random(in: 0..<127)) -> String {
        let clampedSeed = UInt8(clamping: max(0, min(126, seed)))
        var plain: [UInt8] = [clampedSeed, 0]
        plain.append(contentsOf: input.utf8)

        let pad = 16 - (plain.count % 16)
        plain.append(contentsOf: repeatElement(UInt8(pad), count: pad))

        var first = [UInt8](repeating: 0, count: 16)
        for i in 0..<16 {
            first[i] = plain[i] ^ key16[i] ^ 42
        }

        let c0 = rBlock(first)
        var cipher = [UInt8](repeating: 0, count: plain.count)
        cipher.replaceSubrange(0..<16, with: c0)

        if plain.count > 16 {
            let rest = xBlocks(Array(plain[16...]), iv0: c0)
            cipher.replaceSubrange(16..<plain.count, with: rest)
        }

        return customEncode(cipher)
    }

    @inline(__always)
    private static func rotateLeft(_ value: UInt32, by count: UInt32) -> UInt32 {
        (value << count) | (value >> (32 - count))
    }

    private static func readU32Be(_ bytes: [UInt8], offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }

    private static func writeU32Be(_ value: UInt32, into out: inout [UInt8], offset: Int) {
        out[offset] = UInt8((value >> 24) & 0xFF)
        out[offset + 1] = UInt8((value >> 16) & 0xFF)
        out[offset + 2] = UInt8((value >> 8) & 0xFF)
        out[offset + 3] = UInt8(value & 0xFF)
    }

    private static func gTransform(_ tt: UInt32) -> UInt32 {
        let te0 = Int((tt >> 24) & 0xFF)
        let te1 = Int((tt >> 16) & 0xFF)
        let te2 = Int((tt >> 8) & 0xFF)
        let te3 = Int(tt & 0xFF)
        let ti = (UInt32(zb[te0]) << 24)
            | (UInt32(zb[te1]) << 16)
            | (UInt32(zb[te2]) << 8)
            | UInt32(zb[te3])

        return ti ^ rotateLeft(ti, by: 2) ^ rotateLeft(ti, by: 10)
            ^ rotateLeft(ti, by: 18) ^ rotateLeft(ti, by: 24)
    }

    private static func rBlock(_ input16: [UInt8]) -> [UInt8] {
        var tr = [UInt32](repeating: 0, count: 36)
        tr[0] = readU32Be(input16, offset: 0)
        tr[1] = readU32Be(input16, offset: 4)
        tr[2] = readU32Be(input16, offset: 8)
        tr[3] = readU32Be(input16, offset: 12)

        for i in 0..<32 {
            let ta = gTransform(tr[i + 1] ^ tr[i + 2] ^ tr[i + 3] ^ zk[i])
            tr[i + 4] = tr[i] ^ ta
        }

        var output = [UInt8](repeating: 0, count: 16)
        writeU32Be(tr[35], into: &output, offset: 0)
        writeU32Be(tr[34], into: &output, offset: 4)
        writeU32Be(tr[33], into: &output, offset: 8)
        writeU32Be(tr[32], into: &output, offset: 12)
        return output
    }

    private static func xBlocks(_ data: [UInt8], iv0: [UInt8]) -> [UInt8] {
        var iv = iv0
        var out = [UInt8](repeating: 0, count: data.count)
        var offset = 0
        while offset < data.count {
            var mixed = [UInt8](repeating: 0, count: 16)
            for i in 0..<16 {
                mixed[i] = data[offset + i] ^ iv[i]
            }
            iv = rBlock(mixed)
            out.replaceSubrange(offset..<(offset + 16), with: iv)
            offset += 16
        }
        return out
    }

    private static func customEncode(_ bytesIn: [UInt8]) -> String {
        var bytes = bytesIn
        let rem = bytes.count % 3
        if rem != 0 {
            bytes.append(contentsOf: repeatElement(0, count: 3 - rem))
        }

        var out = String()
        out.reserveCapacity((bytes.count / 3) * 4)

        var i = 0
        var p = bytes.count - 1
        while p >= 2 {
            var v: UInt32 = 0

            let b0 = UInt32(bytes[p])
            let m0 = (UInt32(58) >> UInt32(8 * (i % 4))) & 0xFF
            i += 1
            v |= (b0 ^ m0) & 0xFF

            let b1 = UInt32(bytes[p - 1])
            let m1 = (UInt32(58) >> UInt32(8 * (i % 4))) & 0xFF
            i += 1
            v |= ((b1 ^ m1) & 0xFF) << 8

            let b2 = UInt32(bytes[p - 2])
            let m2 = (UInt32(58) >> UInt32(8 * (i % 4))) & 0xFF
            i += 1
            v |= ((b2 ^ m2) & 0xFF) << 16

            out.append(alphabet[Int(v & 63)])
            out.append(alphabet[Int((v >> 6) & 63)])
            out.append(alphabet[Int((v >> 12) & 63)])
            out.append(alphabet[Int((v >> 18) & 63)])

            p -= 3
        }

        return out
    }
}

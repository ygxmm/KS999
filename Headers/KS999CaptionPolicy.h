#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

// 与 NSAttributedString 一样，所有位置和长度均为 UTF-16 单位。
enum { KS999CapPlain, KS999CapKeep, KS999CapTag, KS999CapMention, KS999CapDrop };
static inline bool ks999_capHash(uint16_t c) { return c == '#' || c == 0xff03; }
static inline bool ks999_capAt(uint16_t c) { return c == '@' || c == 0xff20; }
static inline bool ks999_capBreak(uint16_t c) {
    return c == '\r' || c == '\n' || c == 0x2028 || c == 0x2029;
}
static inline bool ks999_capSpace(uint16_t c) {
    return c == ' ' || c == '\t' || c == 0xa0 || c == 0x3000 || c == 0x200b ||
        (c >= 0x2000 && c <= 0x200a) || ks999_capBreak(c);
}
static inline bool ks999_capClosing(uint16_t c) {
    switch (c) {
        case ',': case '.': case '!': case '?': case ':': case ';': case ')': case ']':
        case 0xff0c: case 0x3002: case 0xff01: case 0xff1f: case 0xff1a: case 0xff1b:
        case 0xff09: case 0x3001: case 0x300b: case 0x3011: case 0x201d: return true;
        default: return false;
    }
}

// 只整理删除处相接的空白。原有非相邻段落、附件及交互区间不重写。
static inline void ks999_capGaps(const uint16_t *s, uint8_t *map, size_t n) {
    for (size_t i = 0; i < n;) {
        size_t start = i, space = n, line = n;
        bool removed = false;
        while (i < n) {
            if (map[i] == KS999CapDrop) removed = true;
            else if (map[i] == KS999CapPlain && ks999_capSpace(s[i])) {
                if (ks999_capBreak(s[i]) && line == n) line = i;
                if (space == n || s[space] == 0x200b) space = i;
            } else break;
            ++i;
        }
        if (i == start) { ++i; continue; }
        if (!removed || space == n) continue;
        memset(map + start, KS999CapDrop, i - start);
        if (!start || i == n) continue;
        if (line != n) {
            map[line] = KS999CapPlain;
            if (s[line] == '\r' && line + 1 < i && s[line + 1] == '\n') map[line + 1] = KS999CapPlain;
        } else if (!ks999_capClosing(s[i])) map[space] = KS999CapPlain;
    }
}

// 借用本次原生富文本的完整话题、提及范围。无标注的邮箱、色值、网址、正文不猜词。
static inline bool ks999_planCaption(const uint16_t *s, uint8_t *map, size_t n) {
    if (!s || !map) return false;
    bool changed = false;
    for (size_t i = 0; i < n;) {
        size_t start = i;
        uint8_t role = map[i++];
        bool tag = role == KS999CapTag;
        if (!tag && role != KS999CapMention) continue;
        while (i < n && map[i] == role) ++i;
        bool prefix = tag ? ks999_capHash(s[start]) : ks999_capAt(s[start]);
        if (prefix && i == start + 1) continue; // 只有符号不能证明后面哪一段属于话题。
        if (!prefix && start && map[start-1] == KS999CapPlain &&
            (tag ? ks999_capHash(s[start-1]) : ks999_capAt(s[start-1]))) --start;
        if (tag && i < n && map[i] == KS999CapPlain && ks999_capHash(s[i]) &&
            (i + 1 == n || ks999_capSpace(s[i+1]) || ks999_capClosing(s[i+1]))) ++i;
        memset(map + start, KS999CapDrop, i - start);
        changed = true;
    }
    if (changed) ks999_capGaps(s, map, n);
    return changed;
}

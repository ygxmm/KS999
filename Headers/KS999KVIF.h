#ifndef KS999_KVIF_H
#define KS999_KVIF_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

// 仅判定能否尝试静图转换，不实现编码器。只接受已实测的 32 位盒、单个未保护 kvc7 图像。
// 文件和像素上限只用于转换分支；能直接写相册的原图、GIF 和视频不受影响。
#define KS999_KVIF_MAX_BYTES (32u * 1024u * 1024u)

typedef struct { const uint8_t *p; size_t n; } KS999KVBox;

static inline uint32_t ks999_kv32(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

// 只沿当前层的盒边界走，既不在压缩数据中搜字符串，也不把多轨、引用图或裁转参数当静图。
static inline bool ks999_kvBox(KS999KVBox parent, size_t skip, const char *name, KS999KVBox *body) {
    bool found = false;
    if (skip > parent.n) return false;
    for (unsigned boxes = 0; skip < parent.n; ++boxes) {
        if (boxes >= 256 || parent.n - skip < 8) return false;
        const uint8_t *box = parent.p + skip;
        size_t size = ks999_kv32(box);
        if (size < 8 || size > parent.n - skip) return false;
        const uint8_t *type = box + 4;
        if (!memcmp(type, "moov", 4) || !memcmp(type, "ipro", 4) || !memcmp(type, "iref", 4) ||
            !memcmp(type, "irot", 4) || !memcmp(type, "imir", 4) || !memcmp(type, "clap", 4)) return false;
        if (!memcmp(type, name, 4)) {
            if (found) return false;
            found = true;
            body->p = box + 8;
            body->n = size - 8;
        }
        skip += size;
    }
    return found;
}

static inline bool ks999_kvifStillSize(const uint8_t *bytes, size_t length, uint32_t *width, uint32_t *height) {
    if (!bytes || !width || !height || length < 16 || length > KS999_KVIF_MAX_BYTES) return false;
    KS999KVBox file = { bytes, length }, brand, meta, media, handler, primary, info, item, props, group, size;
    if (!ks999_kvBox(file, 0, "ftyp", &brand) || brand.p != bytes + 8 || brand.n < 8 || brand.n % 4 ||
        memcmp(brand.p, "kvif", 4) || !ks999_kvBox(file, 0, "mdat", &media) || !media.n ||
        !ks999_kvBox(file, 0, "meta", &meta) || meta.n < 4 || ks999_kv32(meta.p)) return false;
    if (!ks999_kvBox(meta, 4, "hdlr", &handler) || handler.n < 12 || memcmp(handler.p + 8, "pict", 4) ||
        !ks999_kvBox(meta, 4, "pitm", &primary) || primary.n != 6 || ks999_kv32(primary.p) ||
        !ks999_kvBox(meta, 4, "iinf", &info) || info.n < 6 || ks999_kv32(info.p) || info.p[4] || info.p[5] != 1 ||
        !ks999_kvBox(info, 6, "infe", &item) || item.n + 14 != info.n || item.n < 12 ||
        ks999_kv32(item.p) != 0x02000000u || memcmp(item.p + 4, primary.p + 4, 2) ||
        item.p[6] || item.p[7] || memcmp(item.p + 8, "kvc7", 4)) return false;
    if (!ks999_kvBox(meta, 4, "iprp", &props) || !ks999_kvBox(props, 0, "ipco", &group) ||
        !ks999_kvBox(group, 0, "ispe", &size) || size.n != 12 || ks999_kv32(size.p)) return false;
    const uint32_t w = ks999_kv32(size.p + 4), h = ks999_kv32(size.p + 8);
    if (!w || !h || w > 16384 || h > 16384 || (uint64_t)w * h > 16u * 1024u * 1024u) return false;
    *width = w;
    *height = h;
    return true;
}

#endif

#ifndef KS999_TIME_COLOR_CODE_H
#define KS999_TIME_COLOR_CODE_H

#include <stddef.h>
#include <stdint.h>

typedef struct {
    uint8_t rgba[4];
    char hex[10]; /* Canonical #RRGGBBAA plus NUL. */
} KS999TimeColorCode;

static inline int ks999_timeColorCodeWhitespace(unsigned char c) {
    return c == ' ' || (c >= '\t' && c <= '\r');
}

/* Bounded, locale-independent ASCII parser. Failure leaves *output unchanged.
 * Foundation additionally trims its Unicode whitespace/newline set at entry. */
static inline int ks999_timeColorCodeParse(const char *text, size_t length,
                                          KS999TimeColorCode *output) {
    if (!text || !output || length > (size_t)PTRDIFF_MAX) return 0;
    size_t begin = 0, end = length;
    while (begin < end && ks999_timeColorCodeWhitespace((unsigned char)text[begin])) ++begin;
    while (end > begin && ks999_timeColorCodeWhitespace((unsigned char)text[end - 1])) --end;
    if (begin < end && text[begin] == '#') ++begin;
    size_t digits = end - begin;
    if (digits != 6 && digits != 8) return 0;
    KS999TimeColorCode parsed = {{0, 0, 0, 255}, {0}};
    for (size_t i = 0; i < digits; ++i) {
        unsigned char c = (unsigned char)text[begin + i];
        unsigned int nibble;
        if (c >= '0' && c <= '9') nibble = c - '0';
        else if (c >= 'A' && c <= 'F') nibble = c - 'A' + 10;
        else if (c >= 'a' && c <= 'f') nibble = c - 'a' + 10;
        else return 0;
        if ((i & 1) == 0) parsed.rgba[i / 2] = (uint8_t)(nibble << 4);
        else parsed.rgba[i / 2] |= (uint8_t)nibble;
    }
    static const char hexDigits[] = "0123456789ABCDEF";
    parsed.hex[0] = '#';
    for (size_t i = 0; i < 4; ++i) {
        parsed.hex[1 + i * 2] = hexDigits[parsed.rgba[i] >> 4];
        parsed.hex[2 + i * 2] = hexDigits[parsed.rgba[i] & 15];
    }
    parsed.hex[9] = '\0';
    *output = parsed;
    return 1;
}

#endif

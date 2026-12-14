#pragma once

#include <math.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// Mirrors DYYY's recommendation time rule: values above 1e12 are milliseconds,
// then a valid positive timestamp expires only after N whole 86400-second days.
// Missing/invalid timestamps and future works are retained.
static inline bool ks999_featuredVideoExpired(uint32_t days, double timestamp, double nowSeconds) {
    if (days == 0 || days > (uint32_t)INT32_MAX || !isfinite(timestamp) || !isfinite(nowSeconds) || timestamp <= 0.0)
        return false;
    if (timestamp > 1.0e12) timestamp /= 1000.0;
    if (timestamp > nowSeconds) return false;
    return nowSeconds > timestamp + (double)days * 86400.0;
}

// Parse exactly length ASCII decimal bytes; on failure, leave outDays untouched.
static inline bool ks999_parseFeaturedDaysBytes(const unsigned char *bytes, size_t length, uint32_t *outDays) {
    if (bytes == NULL || length == 0 || outDays == NULL) return false;

    uint32_t value = 0;
    for (size_t i = 0; i < length; ++i) {
        const unsigned char byte = bytes[i];
        if (byte < (unsigned char)'0' || byte > (unsigned char)'9') return false;
        const uint32_t digit = (uint32_t)(byte - (unsigned char)'0');
        if (value > ((uint32_t)INT32_MAX - digit) / 10u) return false;
        value = value * 10u + digit;
    }

    *outDays = value;
    return true;
}

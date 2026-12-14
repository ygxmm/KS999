#include "KS999FeaturedVideoPolicy.h"
#include <assert.h>
#include <float.h>
#include <stdio.h>
#include <string.h>

static unsigned checks;

static void expect_expired(uint32_t days, double timestamp, double nowSeconds, bool expected) {
    const bool actual = ks999_featuredVideoExpired(days, timestamp, nowSeconds);
    if (actual != expected) {
        fprintf(stderr, "expiry case %u: days=%u timestamp=%.17g nowSeconds=%.17g expected=%d actual=%d\\n",
                checks, days, timestamp, nowSeconds, expected, actual);
    }
    assert(actual == expected);
    ++checks;
}

static void expect_parse(const unsigned char *bytes, size_t length, bool expected, uint32_t expectedDays) {
    uint32_t days = 123456u;
    const bool parsed = ks999_parseFeaturedDaysBytes(bytes, length, &days);
    assert(parsed == expected);
    if (expected) assert(days == expectedDays);
    else assert(days == 123456u);
    ++checks;
}

int main(void) {
    static const unsigned char zero[] = "0";
    static const unsigned char leadingZeroes[] = "0000000007";
    static const unsigned char maxDays[] = "2147483647";
    static const unsigned char overflow[] = "2147483648";
    static const unsigned char signs[] = "+1";
    static const unsigned char minus[] = "-1";
    static const unsigned char whitespace[] = " 1";
    static const unsigned char trailingWhitespace[] = "1\n";
    static const unsigned char embeddedNul[] = {'1', 0, '2'};
    static const unsigned char nonAsciiDigit[] = {0xD9, 0xA1};
    static const unsigned char explicitPrefix[] = {'1', '2', 'x'};
    uint32_t untouched = 77u;

    expect_parse(zero, 1, true, 0u);
    expect_parse(leadingZeroes, sizeof(leadingZeroes) - 1, true, 7u);
    expect_parse(maxDays, sizeof(maxDays) - 1, true, (uint32_t)INT32_MAX);
    expect_parse(overflow, sizeof(overflow) - 1, false, 0u);
    expect_parse(signs, sizeof(signs) - 1, false, 0u);
    expect_parse(minus, sizeof(minus) - 1, false, 0u);
    expect_parse(whitespace, sizeof(whitespace) - 1, false, 0u);
    expect_parse(trailingWhitespace, sizeof(trailingWhitespace) - 1, false, 0u);
    expect_parse(embeddedNul, sizeof(embeddedNul), false, 0u);
    expect_parse(nonAsciiDigit, sizeof(nonAsciiDigit), false, 0u);
    expect_parse(explicitPrefix, 2, true, 12u);
    expect_parse(explicitPrefix, sizeof(explicitPrefix), false, 0u);
    expect_parse(zero, 0, false, 0u);
    expect_parse(NULL, 1, false, 0u);
    assert(!ks999_parseFeaturedDaysBytes(zero, 1, NULL));
    ++checks;
    assert(!ks999_parseFeaturedDaysBytes(NULL, 1, &untouched) && untouched == 77u);
    ++checks;
    assert(!ks999_parseFeaturedDaysBytes(zero, 0, &untouched) && untouched == 77u);
    ++checks;

    const double now = 2000000000.0;
    const double nowMilliseconds = now * 1000.0;

    // Disabled and invalid day counts always preserve the item.
    expect_expired(0u, 946684800.0, now, false);
    expect_expired((uint32_t)INT32_MAX + 1u, 946684800.0, now, false);
    // Strict boundary: equality is retained; any positive excess expires.
    expect_expired(1u, now - 86400.0, now, false);
    expect_expired(1u, now - 86401.0, now, true);
    expect_expired(2u, now - 172800.0, now, false);
    expect_expired(2u, now - 172801.0, now, true);
    // Same exact-boundary behavior in milliseconds, including a one-ms excess.
    expect_expired(1u, nowMilliseconds - 86400000.0, now, false);
    expect_expired(1u, nowMilliseconds - 86400001.0, now, true);
    expect_expired(2u, nowMilliseconds - 172800000.0, now, false);
    expect_expired(2u, nowMilliseconds - 172800001.0, now, true);
    // Future values in either supported unit are retained.
    expect_expired(1u, now + 1.0, now, false);
    expect_expired(1u, nowMilliseconds + 1.0, now, false);
    // DYYY's exact heuristic converts only values strictly above 1e12.
    // A value equal to 1e12 remains seconds and therefore looks future here.
    expect_expired(1u, 1.0e12, 1000000000.0, false);
    expect_expired(1u, 1.0e12 + 1.0, 1000086400.002, true);
    expect_expired(1u, 1.0e12 + 1.0, 1000086400.0, false);
    // Positive, pre-2000 timestamps follow the same seconds/milliseconds heuristic;
    // zero, negative and non-finite values remain fail-open.
    expect_expired(1u, 946684800.0, 946771200.0, false);
    expect_expired(1u, 9999999999.0, 10000086399.0, false);
    expect_expired(1u, 946684800000.0, 946771200.0, false);
    expect_expired(2u, 9999999999999.0, 10000086400.0, false);
    expect_expired(1u, 0.0, now, false);
    expect_expired(1u, -1.0, now, false);
    expect_expired(1u, 10000000000.0, now, false);
    expect_expired(1u, 946684799999.0, now, false);
    expect_expired(1u, 10000000000000.0, now, false);
    expect_expired(1u, NAN, now, false);
    expect_expired(1u, INFINITY, now, false);
    expect_expired(1u, -INFINITY, now, false);
    expect_expired(1u, DBL_MAX, now, false);
    expect_expired(1u, 946684800.0, NAN, false);
    expect_expired(1u, 946684800.0, INFINITY, false);
    expect_expired(1u, 946684800.0, -INFINITY, false);
    // A finite, very large seconds clock has unambiguously passed valid items.
    expect_expired(1u, 946684800000.0, DBL_MAX, true);

    printf("featured video policy: %u assertions passed\n", checks);
    return 0;
}

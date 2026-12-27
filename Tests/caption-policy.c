// 直接执行生产策略。{} 为快手话题属性区间，[] 为提及，<> 为独立链接或附件。
#include "KS999CaptionPolicy.h"
#include <stdio.h>
#include <stdlib.h>

static unsigned checked;
static void verify(int line, const uint16_t *fixture, const uint16_t *expected) {
    uint16_t input[512];
    uint8_t map[512], role = KS999CapPlain;
    size_t n = 0, k = 0;
    for (; *fixture; ++fixture) {
        switch (*fixture) {
            case '{': role = KS999CapTag; continue;
            case '[': role = KS999CapMention; continue;
            case '<': role = KS999CapKeep; continue;
            case '}': case ']': case '>': role = KS999CapPlain; continue;
        }
        if (n >= sizeof(map)) abort();
        input[n] = *fixture;
        map[n++] = role;
    }
    if (role != KS999CapPlain) abort();
    bool changed = ks999_planCaption(input, map, n);
    for (size_t i = 0; i < n; i++) {
        if (map[i] == KS999CapDrop) continue;
        if (!expected[k] || expected[k++] != input[i]) goto fail;
    }
    if (expected[k] || changed != (k != n)) goto fail;
    ++checked;
    return;
fail:
    fprintf(stderr, "incorrect caption at line %d, output offset %zu\n", line, k);
    exit(1);
}
#define CHECK(a,b) verify(__LINE__, u##a, u##b)
int main(void) {
    CHECK("", "");
    CHECK("今天去看海 {#海边日落} [@小明] 真漂亮", "今天去看海 真漂亮");
    CHECK("{#海边日落}", "");
    CHECK(" {#猫咪} {#日常}\n[@小王] ", "");
    CHECK("{#周末} 今天有空 [@小雨] 吗？", "今天有空 吗？");
    CHECK("午后{#海边} {#散步}# [@小王]", "午后");
    CHECK("{＃日常} 生活 [＠小李]", "生活");
    CHECK("今天 {#旅行}{#日落}[@小明] 结束", "今天 结束");
    CHECK("正文 {#五一·出游} {#24-70mm} {#v1.2} {#café}。", "正文。");
    CHECK("可爱🥰{#小熊}，真的！", "可爱🥰，真的！");
    CHECK("{#A_B}\t{#2026} 正文  原有空格", "正文  原有空格");
    CHECK("第一行\r\n{#话题}\r\n第二行\n[@小王]", "第一行\r\n第二行");
    CHECK("# #️⃣ 和 @ 以及 C# 和 F#教程", "# #️⃣ 和 @ 以及 C# 和 F#教程");
    CHECK("a.b+cc@domain.cn https://site.io/p#abc {#标签}", "a.b+cc@domain.cn https://site.io/p#abc");
    CHECK("中文@示例.com https://示例.cn/章节#目录", "中文@示例.com https://示例.cn/章节#目录");
    CHECK("无改动  \n\n正文", "无改动  \n\n正文");
    CHECK("甲\u3000{#话题}\u3000乙", "甲\u3000乙");
    CHECK("{#标题#}，中间{#第二个}！", "，中间！");
    CHECK("前 {#整段 有空格和🫧} 后", "前 后");
    CHECK("色值 #ABCDEF [@小明]", "色值 #ABCDEF");
    CHECK("按 {#} 号键，或键入 [@]", "按 # 号键，或键入 @");
    CHECK("出发 {#春天 去看海#} 下一站", "出发 下一站");
    CHECK("甲 {#话题} 这段正文不能删 {#乙#} 结尾", "甲 这段正文不能删 结尾");
    CHECK("{#晚霞🌅#} 一起看", "一起看");
    CHECK("天气 {#标签}，重点 {#插曲} 一起", "天气，重点 一起");
    CHECK("#️⃣ {#话题}", "#️⃣");
    CHECK("前#{周末出游}后", "前后");
    CHECK("甲 @[小 王🥰] 乙", "甲 乙");
    CHECK("你好[小王]呀", "你好呀");
    CHECK("{\ufffc} [@小王]", "");
    CHECK("保留 <#搜索 @用户> {#删除}", "保留 #搜索 @用户");
    CHECK("比对 <@正文> {#话题}", "比对 @正文");
    CHECK("[@甲] <#A> {#A}", "#A");
    CHECK("{#苹果} <展开>", "展开");
    CHECK("保留原来的十个汉字呀{#一二三四五} {#一二三} {#一二三四} {#一二三四五六七}", "保留原来的十个汉字呀");
    CHECK("{#一二三四} {#二三四五} [@一二三四] [@一二三四五六七] [@一二三四五六七八]", "");
    CHECK("与{#普通}文本间隔[@作者]不穿插", "与文本间隔不穿插");
    CHECK("文案<\ufffc>", "文案\ufffc");
    printf("caption-policy: %u passed\n", checked);
}

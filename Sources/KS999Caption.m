#import "KS999Caption.h"
#import "KS999CaptionPolicy.h"
#import "KS999Config.h"
#import "KS999HotEntry.h"
#import <objc/message.h>
#import <substrate.h>

// 14.11.40 / 10149：KSSlideCaptionItemElement 的收起、展开控件及独立详情的
// expandCaptionLabel 均为此专用子类。不要修改 KSFeed 原文或 ViewModel 的共享缓存。
static Class captionLabel, topic, mention, decoratedTag;
static void (*originalCaption)(id, SEL, id);

// 新式按钮也用于非话题业务。只有明确带 # 的前缀、名称或展示内容才算话题。
static BOOL hashProperty(id value, SEL key) {
    if (!ks999_hotEntryMethodMatches(class_getInstanceMethod(object_getClass(value), key), @encode(id))) return NO;
    NSString *s = ((id (*)(id, SEL))objc_msgSend)(value, key);
    return [s isKindOfClass:NSString.class] && s.length && ks999_capHash([s characterAtIndex:0]);
}

static void markCaption(NSAttributedString *input, const unichar *s, uint8_t *map) {
    NSRange all = NSMakeRange(0, input.length);
    [input enumerateAttributesInRange:all options:NSAttributedStringEnumerationLongestEffectiveRangeNotRequired
                         usingBlock:^(NSDictionary *attrs, NSRange run, BOOL *stop) {
        BOOL protect = [attrs objectForKey:NSLinkAttributeName] || [attrs objectForKey:NSAttachmentAttributeName];
        for (NSString *key in attrs) {
            id value = [attrs objectForKey:key];
            // 首次绑定是原类，原生观察后重绑的对象可为 KVO 子类。只认语义继承，
            // 不用动态类名相等；同一段有多个属性键指向同一个对象，也只计一次。
            BOOL isTag = [value isKindOfClass:topic];
            if (isTag || [value isKindOfClass:mention]) {
                memset(map + run.location, isTag ? KS999CapTag : KS999CapMention, run.length);
                return;
            }
            if (decoratedTag && [value isKindOfClass:decoratedTag]) {
                NSRange span = run;
                [input attribute:key atIndex:run.location longestEffectiveRange:&span inRange:all];
                if ((span.location < all.length && ks999_capHash(s[span.location])) ||
                    hashProperty(value, sel_registerName("tagPrefix")) || hashProperty(value, sel_registerName("tagName"))) {
                    memset(map + run.location, KS999CapTag, run.length);
                    return;
                }
                protect = YES;
            }
        }
        if (protect) memset(map + run.location, KS999CapKeep, run.length);
    }];
}

static NSAttributedString *cleanCaption(NSAttributedString *input) {
    NSUInteger n = input.length;
    if (!n || n > 32768) return input;
    NSString *text = input.string;
    if (text.length != n) return input;
    NSMutableData *scratch = [NSMutableData dataWithLength:n * (sizeof(unichar) + 1)];
    unichar *s = scratch.mutableBytes;
    if (!s) return input;
    uint8_t *map = (uint8_t *)(s + n);
    [text getCharacters:s range:NSMakeRange(0, n)];
    markCaption(input, s, map);
    if (!ks999_planCaption(s, map, n)) return input;

    // 先在原文上确定整段范围，再从后往前只删副本；保留正文原有样式和点击属性。
    NSMutableAttributedString *result = [input mutableCopy];
    for (NSUInteger end = n; end;) {
        if (map[end - 1] != KS999CapDrop) { --end; continue; }
        NSUInteger start = end;
        do { --start; } while (start && map[start - 1] == KS999CapDrop);
        NSRange range = NSMakeRange(start, end - start);
        if (!NSEqualRanges(range, [text rangeOfComposedCharacterSequencesForRange:range])) return input;
        [result deleteCharactersInRange:range];
        end = start;
    }
    return result ?: input;
}

static void setCaption(id label, SEL cmd, id input) {
    id output = input;
    if (object_getClass(label) == captionLabel && NSThread.isMainThread && ks999_isCaptionCleanupEnabled()) {
        @try {
            if ([input isKindOfClass:NSAttributedString.class]) output = cleanCaption(input);
        } @catch (__unused NSException *exception) {
            output = input;
        }
        if (!ks999_isCaptionCleanupEnabled()) output = input;
    }
    originalCaption(label, cmd, output);
}

BOOL ks999_installCaptionHooks(void) {
    if (!NSThread.isMainThread) return NO;
    if (captionLabel) return originalCaption != NULL;
    Class cls = objc_lookUpClass("KSSlideCaptionRichLabel");
    Class base = objc_lookUpClass("KSRichLabel");
    if (!cls || !base || class_getSuperclass(cls) != base) return NO;
    SEL setter = @selector(setAttributedText:);
    Method method = class_getInstanceMethod(cls, setter);
    const char *types = method ? method_getTypeEncoding(method) : NULL;
    if (!types || strcmp(types, "v24@0:8@16") != 0) return NO;
    topic = objc_lookUpClass("KSRLTagAttribute");
    mention = objc_lookUpClass("KSRLAtAttribute");
    decoratedTag = objc_lookUpClass("KSRLNewTagAttribute");
    if (!topic || !mention) return NO;
    captionLabel = cls;
    // 只在文案子类安装继承方法的覆盖，不替换通用 KSRichLabel 的实现。
    MSHookMessageEx(cls, setter, (IMP)setCaption, (IMP *)&originalCaption);
    return originalCaption != NULL;
}

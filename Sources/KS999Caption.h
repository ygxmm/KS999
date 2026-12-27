#pragma once
#import <Foundation/Foundation.h>

// 安装失败只跳过文案清理，不参与原有模块就绪判断。
FOUNDATION_EXPORT BOOL ks999_installCaptionHooks(void);

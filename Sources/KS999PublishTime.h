#pragma once
#import <Foundation/Foundation.h>

// Idempotent, main-thread, ABI-gated installer; parent Main.xm calls it once.
// No constructor here. Unsupported runtime contracts leave native UI alone.
FOUNDATION_EXPORT BOOL ks999_installPublishTimeHooks(void);

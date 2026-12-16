#pragma once
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif
// Optional startup-only capability. It never gates the existing installers.
BOOL ks999_installStartupMuteHooks(void);
// Freeze this process's launch preference before any native mute manager init.
void ks999_prepareStartupMute(void);
void ks999_startupMuteBeginInitialization(void);
// Must be called once from @finally; accepts only a successfully returned instance.
void ks999_startupMuteEndInitialization(id manager, BOOL completed);
// Called before the native manual-open operation; never writes app audio state.
void ks999_noteStartupMuteManualOpen(void);
#ifdef __cplusplus
}
#endif

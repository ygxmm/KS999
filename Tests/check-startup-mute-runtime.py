from pathlib import Path
import re
import unittest
R=Path(__file__).resolve().parents[1]
M=(R/'Sources/KS999StartupMute.m').read_text()
H=(R/'Hooks/KS999StartupMuteHooks.xm').read_text()
A=(R/'Hooks/KS999Main.xm').read_text()
P=(R/'Headers/KS999StartupMutePolicy.h').read_text()
def body(s,sig):
 m=re.search(re.escape(sig)+r'[^;{]*\{',s)
 if not m: raise AssertionError('Missing '+sig)
 n=1;start=m.end()
 for t in re.finditer(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*[\s\S]*?\*/|[{}]',s[start:]):
  if t.group()=='{': n+=1
  elif t.group()=='}': n-=1
  if not n:return s[start:start+t.start()]
 raise AssertionError('Unclosed '+sig)
class StartupMuteRuntimeContracts(unittest.TestCase):
 def test_optional_module_is_prepared_and_registered_at_process_ctor(self):
  ctor=body(A,'%ctor')
  self.assertLess(ctor.index('ks999_prepareStartupMute();'),ctor.index('ks999_installStartupMuteHooks();'))
  installer=body(A,'static BOOL ks999_installHooks(')
  self.assertEqual(installer.count('ks999_installStartupMuteHooks();'),1)
  result=installer[installer.rindex('return installedHotEntry'):]
  self.assertNotIn('installedStartupMute',result)
 def test_single_native_initializer_and_manual_takeover_hook(self):
  self.assertEqual(H.count('%hook KS999KwaiStartupMuteManager'),1)
  self.assertEqual(H.count('- (id)init {'),1)
  init=body(H,'- (id)init')
  self.assertEqual(init.count('ks999_startupMuteBeginInitialization();'),1)
  self.assertEqual(init.count('ks999_startupMuteEndInitialization(result, completed);'),1)
  self.assertEqual(init.count('%orig'),1)
  self.assertLess(init.index('result = %orig;'),init.index('completed = YES;'))
  self.assertIn('return result;',init)
  self.assertNotIn('nativeInitialization',init)
  manual=body(H,'- (void)setMunualOpen:(BOOL)manual reason:(id)reason')
  self.assertLess(manual.index('if (manual) ks999_noteStartupMuteManualOpen();'),manual.index('%orig(manual, reason);'))
  self.assertEqual(manual.count('%orig'),1)
  self.assertNotRegex(H,r'\bplay\b|Volume|AudioSession')
 def test_fail_closed_exact_runtime_abi(self):
  installer=body(H,'BOOL ks999_installStartupMuteHooks(')
  self.assertEqual(installer.count('MSHook') ,0)

  abi=body(H,'static BOOL ks999_startupMuteMethod(')
  self.assertIn('class_getInstanceMethod(cls, sel)',abi)
  self.assertIn('method_getTypeEncoding(method)',abi)
  self.assertIn('Method method = cls ?',abi)
  for encoding in ('"@16@0:8"','"B16@0:8"','"v20@0:8B16"','"v28@0:8B16@20"'):
   self.assertIn(encoding,installer)
  self.assertLess(installer.index('return NO;'),installer.index('%init('))
 def test_one_native_post_init_write_only_if_not_already_muted(self):
  begin=body(M,'void ks999_startupMuteBeginInitialization(')
  end=body(M,'void ks999_startupMuteEndInitialization(')
  self.assertIn('ks999_startupMuteInitDepth++',begin)
  self.assertIn('if (!ks999_startupMuteInitDepth) return;',end)
  self.assertIn('ks999_startupMuteInitDepth--',end)
  self.assertIn('!ks999_startupMuteInitDepth && completed && manager',end)
  finish=body(M,'static void ks999_finishStartupMuteInitialization(')
  self.assertIn('read(manager, sel_registerName("shouldMute"))',finish)
  self.assertIn('if (!ks999_startupMuteClaim(',finish)
  self.assertIn('setShouldMute:',finish)
  self.assertEqual(finish.count('sel_registerName("setShouldMute:")'),1)
  self.assertIn('sel_registerName("munualOpen")',finish)
  self.assertEqual(finish.count('ks999_startupMuteManualOpen(state)'),1)
  self.assertIn('@synchronized (ks999_startupMuteLock())',finish)
 def test_disabled_start_has_no_ticket_and_no_audio_restore_path(self):
  prepare=body(M,'void ks999_prepareStartupMute(')
  self.assertIn('ks999_isStartupMuteEnabled()',prepare)
  self.assertIn('ks999_startupMuteInitialize(&ks999_startupMuteState',prepare)
  self.assertIn('bool nativeMuted',P)
  self.assertNotRegex(M,r'AVAudioSession|MPMusicPlayer|MPVolume|setSystemVolume|volumeSlider|setVolume:|setPlayerVolume:')
  self.assertNotRegex(M,r'\b(?:reset|rearm|retry)\b')
if __name__=='__main__': unittest.main()

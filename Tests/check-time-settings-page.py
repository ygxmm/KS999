#!/usr/bin/env python3
"""Focused source contracts and independent UI draft/navigation specification models.
Not an execution of Objective-C, NSUserDefaults or UIKit.
"""
from pathlib import Path
import gc
import re
import unittest
import weakref

R=Path(__file__).resolve().parents[1]
PAGE=(R/'Sources/KS999PublishTimeSettingsController.m').read_text()
MAIN=(R/'Sources/KS999SettingsController.m').read_text()

def body(s, signature):
    match=re.search(re.escape(signature)+r'[^;{]*\{', s)
    if not match: raise AssertionError(signature)
    start=match.end();level=1
    for t in re.finditer(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*[\s\S]*?\*/|[{}]',s[start:]):
        if t.group()=='{':level+=1
        if t.group()=='}':level-=1
        if level==0:return s[start:start+t.start()]
    raise AssertionError('unterminated function')

class PageContracts(unittest.TestCase):
    def test_single_owner_no_modal_or_overlay(self):
        for token in ('UIColorPicker', 'publishTimeColorPicker', 'publishTimeColorRow', '[UIWindow new]'):
            self.assertNotIn(token, PAGE+MAIN)
        # The publication-time page remains a pushed screen; the featured limit
        # editor alone owns its value prompt and a separate save-failure alert.
        self.assertNotIn('presentViewController:', PAGE)
        self.assertEqual(MAIN.count('presentViewController:'), 2)
        self.assertEqual(MAIN.count('ks999_openPublishTimeSettings(self,'),1)
        open_page=body(PAGE,'BOOL ks999_openPublishTimeSettings(')
        for guard in ('!NSThread.isMainThread', 'navigation.topViewController != owner',
                      'owner.viewIfLoaded.window != navigation.viewIfLoaded.window',
                      'navigation.transitionCoordinator', 'owner.transitionCoordinator',
                      'owner.presentedViewController', 'owner.isMovingFromParentViewController'):
            self.assertIn(guard,open_page)
        self.assertEqual(open_page.count('pushViewController:'),1)
    def test_source_save_readback_and_draft_preservation(self):
        save=body(PAGE,'- (void)ks999_saveCode:')
        self.assertEqual(save.count('ks999_setPublishTimeColorHex(draft)'),1)
        for guard in ('ks999_isCurrentPage','ks999_publishTimeColorForHex(draft)'):
            self.assertLess(save.index(guard),save.index('ks999_setPublishTimeColorHex(draft)'))
        self.assertLess(save.index('ks999_setPublishTimeColorHex(draft)'),save.index('ks999_refreshCommittedColor'))
        self.assertIn('self.codeField.text = self.committedHex',save)
        self.assertIn('self.draftDirty = YES;',body(PAGE,'- (void)ks999_codeChanged:'))
        refresh=body(PAGE,'- (void)ks999_refreshCommittedColor')
        self.assertIn('!self.draftDirty && !self.codeField.isFirstResponder',refresh)
        self.assertIn('ks999_publishTimeColorHex()',refresh)
        self.assertNotIn('ks999_set',refresh)
    def test_keyboard_and_observer_lifecycle(self):
        for token in ('UIKeyboardWillChangeFrameNotification','UIKeyboardWillHideNotification',
                      'UIKeyboardFrameEndUserInfoKey','CGRectIntersection','isfinite(overlap)',
                      'UIScrollViewKeyboardDismissModeInteractive','UIKeyboardTypeASCIICapable'):
            self.assertIn(token,PAGE)
        self.assertIn('[self.view endEditing:YES];',body(PAGE,'- (void)viewWillDisappear:'))
        self.assertIn('removeObserver:self',body(PAGE,'- (void)dealloc'))
        self.assertIn('context.isCancelled',body(PAGE,'- (void)viewWillDisappear:'))
        self.assertIn('KS999PublishTimeSettingsController.class',body(MAIN,'- (void)viewWillDisappear:'))
    def test_time_change_is_independent_from_color(self):
        changed=body(PAGE,'- (void)ks999_timeChanged:')
        self.assertIn('sender != self.timeSwitch',changed)
        self.assertIn('ks999_isCurrentPage',changed)
        self.assertEqual(changed.count('ks999_setPublishTimeEnabled(sender.isOn)'),1)
        self.assertNotIn('setPublishTimeColor',changed)
        self.assertNotIn('ks999_setPublishTimeEnabled',MAIN)

# Specification-only models use the same stated transaction/draft rules.
def code(s):
    v=s.strip().lstrip('#') if isinstance(s,str) else ''
    if not isinstance(s,str) or s.strip().startswith('##') or not re.fullmatch(r'[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?',v):return None
    return '#'+v.upper()+('FF' if len(v)==6 else '')
class Draft:
    def __init__(self):
        self.saved='#FFFFFFD9';self.text=self.saved;self.dirty=False;self.editing=False
        self.enabled=False;self.writes=0;self.notifications=0
    def notify(self):
        if not self.dirty and not self.editing:self.text=self.saved
    def edit(self,s):self.text=s;self.dirty=True
    def toggle(self):self.enabled=not self.enabled;self.notifications+=1;self.notify()
    def save(self,owned=True):
        if not owned:return False
        canonical=code(self.text)
        if canonical is None:return False
        self.saved=canonical;self.writes+=1;self.notifications+=1
        self.dirty=False;self.editing=False;self.notify();return True
class IndependentModels(unittest.TestCase):
    def test_switch_notification_keeps_unsaved_and_invalid_draft(self):
        m=Draft();m.edit('ff0000');m.toggle()
        self.assertEqual(m.text,'ff0000');self.assertEqual(m.saved,'#FFFFFFD9')
        m.edit('#invalid');m.toggle();self.assertEqual(m.text,'#invalid')
        self.assertFalse(m.save());self.assertEqual(m.saved,'#FFFFFFD9');self.assertEqual(m.writes,0)
    def test_commit_canonical_readback_and_reopen(self):
        m=Draft();m.edit('  ff000080\n');self.assertTrue(m.save())
        self.assertEqual(m.text,m.saved);self.assertEqual(m.saved,'#FF000080')
        self.assertEqual((m.writes,m.notifications),(1,1));self.assertFalse(m.enabled)
        reopened=Draft();reopened.saved=m.saved;reopened.notify()
        self.assertEqual(reopened.text,'#FF000080');self.assertEqual(reopened.writes,0)
    def test_stale_page_and_read_only_open_do_not_commit(self):
        m=Draft();m.notify();self.assertEqual((m.writes,m.notifications),(0,0))
        m.edit('#123456');self.assertFalse(m.save(owned=False))
        self.assertEqual(m.saved,'#FFFFFFD9');self.assertEqual(m.writes,0)
    def test_navigation_row_weak_activation_does_not_retain_page(self):
        class Page:pass
        page=Page();ref=weakref.ref(page);activate=lambda:ref() is not None
        self.assertTrue(activate());del page;gc.collect();self.assertFalse(activate())

if __name__=='__main__':unittest.main(verbosity=2)

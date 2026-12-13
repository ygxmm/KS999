"""Source wiring only: no Objective-C/UIKit execution."""
from pathlib import Path
import re,sys,unittest
P=Path(sys.argv.pop(1)) if len(sys.argv)>1 and not sys.argv[1].startswith('-') else Path(__file__).resolve().parents[1]
M=(P/'Hooks/KS999Main.xm').read_text(); V=(P/'Hooks/KS999ViewportHooks.xm').read_text()

def body(source, signature):
    start=source.index('{',source.index(signature));depth=0
    for t in re.finditer(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*[\s\S]*?\*/|[{}]',source[start:]):
        if t.group()=='{':depth+=1
        elif t.group()=='}':
            depth-=1
            if depth==0:return source[start+1:start+t.start()]
    raise AssertionError(signature)

class Integration(unittest.TestCase):
    def test_module_built_by_existing_wildcard(self):
        self.assertTrue((P/'Sources/KS999HomeTopBar.m').exists())
        self.assertTrue((P/'Sources/KS999HomeTopBar.h').exists())
        self.assertIn('$(wildcard Hooks/*.xm Sources/*.m)',(P/'Makefile').read_text())
    def test_optional_install_not_legacy_gate(self):
        b=body(M,'static BOOL ks999_installHooks(void)')
        self.assertEqual(b.count('ks999_installHomeTopBarHooks();'),1)
        self.assertLess(b.index('ks999_installHomeTopBarHooks();'),b.index('ks999_nativeSettingsAvailable()'))
        for ret in re.findall(r'\breturn\s+([^;]+);',b):self.assertNotIn('HomeTopBar',ret)
    def test_existing_native_callbacks_reused_after_orig(self):
        for signature,old in [('- (void)p_finishedSwitchVCTransitionWithSelectedIndex:', 'ks999_requestViewportForController(self);'),('- (void)viewDidAppear:(BOOL)animated','ks999_refreshFeaturedCommentBackdrops();'),('- (void)viewDidLayoutSubviews','ks999_refreshFeaturedCommentBackdrops();')]:
            b=body(V,signature)
            self.assertEqual(b.count('%orig;'),1)
            self.assertEqual(b.count('ks999_refreshHomeTopBarForController(self);'),1)
            self.assertLess(b.index(old),b.index('ks999_refreshHomeTopBarForController(self);'))
        self.assertEqual(V.count('ks999_refreshHomeTopBarForController(self);'),3)
    def test_no_duplicate_home_logos_hooks(self):
        hooks='\n'.join(p.read_text() for p in (P/'Hooks').glob('*.xm'))
        self.assertNotRegex(hooks,r'%hook\s+(?:KSCubeRFTopBarView|KSCubeBoxViewController|KS999HomeTopBar)\b')
        self.assertEqual(hooks.count('- (void)p_finishedSwitchVCTransitionWithSelectedIndex:'),1)
    def test_header_and_api_names_match(self):
        h=(P/'Sources/KS999HomeTopBar.h').read_text();s=(P/'Sources/KS999HomeTopBar.m').read_text()
        for name in ['ks999_installHomeTopBarHooks','ks999_refreshHomeTopBars','ks999_refreshHomeTopBarForController']:
            self.assertIn(name,h);self.assertIn(name,s)
        self.assertIn('#import "KS999HomeTopBar.h"',M)
        self.assertIn('#import "KS999HomeTopBar.h"',V)
    def test_public_functions_keep_c_linkage_for_logos(self):
        h=(P/'Sources/KS999HomeTopBar.h').read_text()
        for declaration in ('BOOL ks999_installHomeTopBarHooks(void);',
                            'void ks999_refreshHomeTopBars(void);',
                            'void ks999_refreshHomeTopBarForController(UIViewController *controller);'):
            self.assertIn('FOUNDATION_EXPORT '+declaration,h)
            self.assertNotRegex(h,r'(?m)^'+re.escape(declaration))
    def test_documented_scope_and_limitations(self):
        r=(P/'README.md').read_text()
        for word in ['精简首页频道','当前选中的频道','水平居中','排序按钮','不是正式二进制安装验收','独立默认关闭']:
            self.assertIn(word,r)
    def test_ctor_not_version_locked(self):
        b=body(M,'%ctor')
        self.assertNotIn('CFBundleVersion',b)
        self.assertIn('@"com.jiangjia.gif"',b)

if __name__=='__main__':unittest.main()

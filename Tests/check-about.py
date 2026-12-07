"""原生关于分组与离线许可的源码合同。"""
from pathlib import Path
import json,re,unittest
P=Path(__file__).resolve().parents[1]
A=(P/'Sources/KS999AboutController.m').read_text()
S=(P/'Sources/KS999SettingsController.m').read_text()
class AboutContracts(unittest.TestCase):
 def test_native_rows_same_style(self):
  for x in ('item.settingItemType = 2;','ks999_makeNativeSettingCell(item, nil)','cellHeightWithItem:item','@"关于"','@"关于插件"','@"开源声明"','cell.userInteractionEnabled = NO;','cell.accessibilityElementsHidden = YES;'):
   self.assertIn(x,A)
  self.assertIn('ks999_makeAboutGroup(',S)
  self.assertIn('[group addArrangedSubview:about];',S)
 def test_actual_plugin_version(self):
  self.assertIn('@KS999_STRINGIFY(KS999_PACKAGE_VERSION)',A)
  self.assertNotIn('CFBundleVersion',A)
  self.assertIn('-DKS999_PACKAGE_VERSION=$(THEOS_PACKAGE_BASE_VERSION)',(P/'Makefile').read_text())
 def test_correct_repository_and_credit(self):
  self.assertIn('https://github.com/ygxmm/KS999',A)
  self.assertIn('NSLinkAttributeName',A)
  self.assertIn('本插件代码由 AI 编写。',A)
  self.assertNotIn('HG999',A)
 def test_offline_license_exact(self):
  body=A.split('static NSString *const KS999LicenseText =',1)[1].split(';',1)[0]
  decoded=''.join(json.loads('"'+t+'"') for t in re.findall(r'@"((?:\\.|[^"\\])*)"',body))
  self.assertEqual(decoded,(P/'LICENSE').read_text())
 def test_safe_navigation_ownership_and_scrolling(self):
  for x in ('navigation.topViewController != self','navigation.transitionCoordinator','section > KS999AboutSectionLicense','navigation.topViewController isKindOfClass:KS999AboutController.class'):
   self.assertIn(x,S)
  for x in ('text.editable = NO;','text.selectable = YES;','text.adjustsFontForContentSizeCategory = YES;','self.view.safeAreaLayoutGuide','configureWithOpaqueBackground'):
   self.assertIn(x,A)
 def test_cross_level_pop_returns_original_navigation(self):
  for x in ('page.navigationOwner = self;','page.managedNavigation = navigation;','page.previousNavigationHidden = self.previousNavigationHidden;'):
   self.assertIn(x,S)
  for x in ('self.navigationController != navigation','navigation.viewControllers containsObject:owner','if (!context.isCancelled) finish();','!navigation.navigationBarHidden','setNavigationBarHidden:previousHidden animated:NO'):
   self.assertIn(x,A)
 def test_no_new_privacy_or_remote_code_dependency(self):
  for x in ('NSURLSession','WKWebView','NSUserDefaults','valueForKey:','object_setIvar','presentViewController:'):
   self.assertNotIn(x,A)
  self.assertEqual(A.count('forControlEvents:UIControlEventTouchUpInside'),1)
if __name__=='__main__':unittest.main()

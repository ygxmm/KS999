"""Source contracts only. Real UIKit rendering/transitions require device validation."""
from pathlib import Path
import hashlib, json, plistlib, re, sys, unittest

P = Path(sys.argv.pop(1)) if len(sys.argv) > 1 and not sys.argv[1].startswith('-') else Path(__file__).resolve().parents[1]
H = (P/'Hooks/KS999Main.xm').read_text()
E = (P/'Sources/KS999SettingsEntry.m').read_text()
C = (P/'Sources/KS999SettingsController.m').read_text()
S = '\n'.join(p.read_text() for d in ('Headers','Sources','Hooks') for p in (P/d).iterdir() if p.is_file())

def body(source, signature):
    start = source.index('{', source.index(signature))
    depth = 0
    for token in re.finditer(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*[\s\S]*?\*/|[{}]', source[start:]):
        if token.group() == '{':
            depth += 1
        elif token.group() == '}':
            depth -= 1
            if depth == 0:
                return source[start + 1:start + token.start()]
    raise AssertionError('Unterminated body: ' + signature)


class UIContracts(unittest.TestCase):
    def test_native_indices_untouched(self):
        for name in ('numberOfRowsInSection', 'cellForRowAtIndexPath', 'heightForRowAtIndexPath', 'didSelectRowAtIndexPath'):
            self.assertNotIn(name,H)
        for old in ('ks999_originalRow','ks999_settingsOriginalIndex','ks999_settingsRowCount','ks999_isSettingsRow','originalCount'):
            self.assertNotIn(old,S)
        self.assertFalse((P/'Headers/KS999RowPolicy.h').exists())

    def test_unique_scoped_hooks(self):
        current=None; hooks=[]
        hook_files = '\n'.join(path.read_text() for path in sorted((P/'Hooks').glob('*.xm')))
        for line in hook_files.splitlines():
            if line.startswith('%hook '): current=line.split()[1]
            elif line == '%end': current=None
            elif current and re.match(r'^[+-] \(',line):
                parts=re.findall(r'([A-Za-z_][A-Za-z0-9_]*):',line)
                sel=':'.join(parts)+':' if parts else re.search(r'\)\s*(\w+)',line).group(1)
                hooks.append((current,sel))
        expected={('KS999KwaiSettingsHome',s) for s in ('viewDidLoad','viewDidLayoutSubviews','refreshImage')}
        expected |= {('KS999KwaiSplashAdService', selector) for selector in (
            'splashEnableWithLaunchType:', 'hotLaunchTask', 'getSplashInfoTaskWithType:',
        )}
        expected |= {('KS999KwaiCubeBottomBar', selector) for selector in (
            'didMoveToWindow', 'layoutSubviews',
            'updateBarColorWithPageProgress:pageConfig:isChildConfig:',
            'updateBarAppearanceWithPageProgress:pageConfig:changeToDark:',
        )}
        expected |= {('KSProfileSideBarContentView','setData:'),('KSProfileSideBarViewController','didClickItem:'),('KSProfileSideBarViewController','didSelectActionWithItem:')}
        expected.update({
            ('KS999KwaiLivePreview', 'viewWillAppear:'),
            ('KS999KwaiLivePreview', 'viewDidLayoutSubviews'),
            ('KS999KwaiLivePreview', 'viewDidDisappear:'),
            ('KS999KwaiLivePreviewV2Layout', 'layoutWithAnimation'),
            ('KS999KwaiFeaturedModelFilter', 'featuredFilter:'),
            ('KS999KwaiFeaturedModelFilter', 'thanosFilter:'),
            ('KS999KwaiFeaturedModelFilter', 'followSlideFilter:'),
            ('KS999KwaiBasePageModel', 'updateModelOutput:'),
            ('KS999KwaiBrowseAdListFilter', 'filterOutput:'),
            ('KS999KwaiProfileAdModel', 'filterFeeds:'),
            ('KS999KwaiFollowAdModel', 'validFeedsWithObjects:'),
            ('KS999KwaiLocalAdModel', 'validFeedsWithObjects:'),
            ('KS999KwaiCubeBox','p_finishedSwitchVCTransitionWithSelectedIndex:'),
            ('KS999KwaiCubeRootAppearance','viewDidAppear:'),
            ('KS999KwaiCubeRootAppearance','viewDidLayoutSubviews'),
            ('KS999KwaiAdDetail','viewDidLayoutSubviews'),
            ('KS999KwaiAdDetail','_layoutComponents'),
            ('KS999KwaiAdDetail','viewDidDisappear:'),
            ('KS999KwaiFriendsContainer','pageIndexChangedFrom:to:'),
            ('KS999KwaiMallPage','getBottomOffset'),
            ('KS999KwaiMallRoot','p_layoutRootForHost:'),
            ('KS999KwaiMallContainer','viewDidLayoutSubviews'),
            ('KS999KwaiControlManager','iterateToUpdateViewFrames'),
            ('KS999KwaiControlManager','updateLayoutWithItems:majorDirection:mapTable:'),
            ('KS999KwaiControlContext','superInsets'),
            ('KS999KwaiNearby','viewDidLayoutSubviews'),
            ('KS999KwaiLocalLife','uiManagerDidPerformMounting:'),
            ('KS999KwaiLocalLife','viewDidLayoutSubviews'),
            ('KS999KwaiVideoBrowse','viewDidLayoutSubviews'),
            ('KS999KwaiVideoBrowse','viewDidDisappear:'),
            ('KS999KwaiPhotoComponent','_resetComponentFrameForSimplifyAdaption'),
            ('KS999KwaiFollowPhotoHelper','photoLayoutConfigWith:andViewModel:'),
            ('KS999KwaiDetailBottom','_updateContentSubViewsWithFeed:'),
            ('KS999KwaiDetailBottom','layoutContentView'),
            ('KS999KwaiDetailBottomCommentClose','setIsShowingSlideCommentView:'),
            ('KS999KwaiCommentInputContainer','layoutSubviews'),
            ('KS999KwaiCommentInput','layoutSubviews'),
            ('KS999KwaiCommentInput','refreshBackgroundAndSeparatorColorsForTraitCollection:isVideoDarkStyle:'),
            ('KS999KwaiFeaturedDetail','viewDidLayoutSubviews'),
            ('KS999KwaiFeaturedCommentDetail','setIsVideoZoomingModeUsed:'),
            ('KS999KwaiFollowDetail','p_applyFixedColorViewBackgroundWithReason:'),
            ('KS999KwaiDetailGradient','_updateGradientViewHeight'),
            ('KS999KwaiQuicksilver','createPhotoLayoutInfoBy:'),
            ('KS999HotEntryProvider','getModel'),
            ('KS999KwaiQuicksilver','setupBottomBar'),
            ('KS999KwaiVideoTable','scrollViewDidEndDragging:willDecelerate:'),
            ('KS999KwaiVideoTable','scrollViewDidEndDecelerating:'),
            ('KS999KwaiVideoTable','scrollViewDidEndScrollingAnimation:'),
        })
        self.assertCountEqual(hooks, expected)

    def test_viewport_refresh_has_one_owner(self):
        code = (P/'Sources/KS999Viewports.m').read_text()
        bar = (P/'Sources/KS999BottomBar.m').read_text()
        self.assertIn('ks999_installViewportHooks()', H)
        self.assertIn('ks999_requestViewportUpdate(bar);', bar)
        self.assertIn('state.bar = bar;', code)
        self.assertIn('state.mallHost == host && window && host.window == window', code)
        self.assertIn('state.queued || state.updating', code)
        for page in ('mall', 'nearby', 'localLife', 'feature', 'msg'):
            self.assertRegex(code, r'ks999_matchesPage\([^\n]*@"' + page + '"\)')
        self.assertNotRegex(code, r'\.(?:clipsToBounds|contentOffset|contentSize|safeAreaInsets)\s*=(?!=)')

    def test_original_lifecycle_precedes_one_entry(self):
        self.assertEqual(H.count('ks999_updateSettingsEntry(self);'),3)
        for sel in ('viewDidLoad','viewDidLayoutSubviews','refreshImage'):
            self.assertIn('- (void)'+sel+' {\n    %orig;\n    ks999_updateSettingsEntry(self);',H)
        self.assertNotIn('ks999_updateSettingsGeometry',S)

    def test_native_card_not_self_drawn_button(self):
        self.assertIn('ks999_makeNativeSettingRow(item,',E)
        for forbidden in ('UIButton','UIAction','KSBaseSettingViewController','swiftcall','object_setIvar','writePointer','setValue:'):
            self.assertNotIn(forbidden,S)
        self.assertIn('table.tableHeaderView = state.header;',E)

    def test_exact_owner_and_unique_table(self):
        self.assertIn('table.dataSource != (id)owner || table.delegate != (id)owner',E)
        self.assertIn('owner.viewIfLoaded.subviews',E)
        self.assertIn('if (result) return nil;',E)
        self.assertIn('if (!NSThread.isMainThread) return;',E)

    def test_preserves_foreign_header(self):
        self.assertIn('if (table.tableHeaderView || !ks999_nativeSettingsAvailable()) return;',E)
        self.assertIn('if (table.tableHeaderView && table.tableHeaderView != state.header) return;',E)
        self.assertIn('if (state.table.tableHeaderView == state.header) state.table.tableHeaderView = nil;',E)
        self.assertEqual(E.count('table.tableHeaderView = state.header;'),1)
        self.assertNotRegex(E,r'table\.(dataSource|delegate)\s*=(?!=)')

    def test_replacement_and_reentrancy(self):
        self.assertIn('if (state.updating) return;',E)
        self.assertIn('state && (!table || state.table != table)',E)
        self.assertIn('state.header.owner = nil;',E)
        self.assertIn('@finally {\n        state.updating = NO;',E)

    def test_size_changes_only(self):
        self.assertIn('!isfinite(rowHeight) || rowHeight <= 0 || !isfinite(width) || width <= 0',E)
        self.assertIn('!CGRectEqualToRect(state.header.frame, frame)',E)
        self.assertIn('table.tableHeaderView != state.header || heightChanged',E)
        self.assertNotIn('setContentOffset',E); self.assertNotIn('reloadData',E)

    def test_activation_current_identity(self):
        self.assertIn('self.table.tableHeaderView == self',E)
        self.assertIn('self.table.superview == self.owner.viewIfLoaded',E)
        self.assertIn('self.table.dataSource == (id)self.owner',E)
        self.assertIn('self.table.delegate == (id)self.owner',E)
        self.assertIn('- (BOOL)accessibilityActivate',E)
        self.assertIn('header.table = table;',E)
        self.assertIn('header.isAccessibilityElement = YES;',E)
        self.assertIn('row.accessibilityElementsHidden = YES;',E)

    def test_opaque_root_not_scroll_root(self):
        self.assertRegex(C, r'@interface\s+KS999SettingsController\s*:\s*UIViewController\s*(?:<\s*UIColorPickerViewControllerDelegate\s*>\s*)?\n')
        self.assertIn('self.view.backgroundColor = background;', C)
        self.assertIn('self.view.opaque = YES;', C)
        self.assertIn('self.scrollView.backgroundColor = background;', C)
        self.assertIn('self.scrollView.opaque = YES;', C)
        self.assertIn('CGColorGetAlpha(resolved.CGColor) < 1', C)

    def test_item_local_navigation_appearances(self):
        self.assertIn('[appearance configureWithOpaqueBackground];',C)
        for name in ('standardAppearance','scrollEdgeAppearance','compactAppearance'):
            self.assertIn('self.navigationItem.'+name+' = appearance;',C)
            self.assertNotRegex(C,r'navigationBar\.'+name+r'\s*=')
        self.assertIn('setCompactScrollEdgeAppearance:',C)
        self.assertIn('respondsToSelector:compactScrollEdge',C)
        self.assertIn('objc_msgSend',C)
        self.assertNotIn('setBackgroundImage',C)
        self.assertNotIn('appearanceWhenContained',C)
        self.assertIn('hasDifferentColorAppearanceComparedToTraitCollection',C)

    def test_one_safe_area_adjustment(self):
        for edge in ('top', 'bottom', 'leading', 'trailing'):
            self.assertIn(f'scroll.{edge}Anchor constraintEqualToAnchor:safe.{edge}Anchor', C)
            self.assertIn(f'group.{edge}Anchor constraintEqualToAnchor:content.{edge}Anchor', C)
        self.assertIn('group.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor', C)
        self.assertIn('UIScrollViewContentInsetAdjustmentNever', C)
        self.assertIn('self.extendedLayoutIncludesOpaqueBars = YES;', C)
        self.assertNotIn('setContentOffset', C)

    def test_settings_viewport_has_one_layout_owner(self):
        rows = ('splash', 'bottomBar', 'featuredAdFilter', 'commentInputHidden', 'hotEntryHidden', 'publishTime')
        expected = [f'self.{row}Cell' for row in rows[:-1]]
        self.assertRegex(C, r'arrayWithArray:@\[\s*heading,\s*' +
                         r'\s*,\s*'.join(re.escape(cell) for cell in expected) + r'\s*\]')
        self.assertIn('initWithArrangedSubviews:rows', C)
        optional_layout = body(C, 'if (self.publishTimeCell && self.publishTimeColorRow')
        self.assertIn('[rows addObject:self.publishTimeCell];', optional_layout)
        self.assertIn('[rows addObject:self.publishTimeColorRow];', optional_layout)
        self.assertIn('group.axis = UILayoutConstraintAxisVertical;', C)
        for old in ('UITableViewDataSource', 'UITableViewDelegate', 'UITableViewStylePlain',
                    'viewForHeaderInSection:', 'cellForRowAtIndexPath:', 'estimatedSectionHeaderHeight',
                    'KS999NativeSettingRow', 'ks999_makeNativeSettingRow('):
            self.assertNotIn(old, C)
        for cell, height in ((row + 'Cell', row + 'Height') for row in rows):
            self.assertIn(f'self.{cell}.translatesAutoresizingMaskIntoConstraints = NO;', C)
            self.assertIn(f'[self.{cell}.heightAnchor constraintEqualToConstant:self.{height}]', C)
            self.assertIn(f'{cell}.rightSwitch.accessibilityLabel', C)

    def test_six_persisted_function_rows_and_color_share_one_native_card(self):
        opening = C.split('void ks999_openSettings(', 1)[1]
        optional = body(C, 'static BOOL ks999_addOptionalPublishTimeSettings(')
        self.assertEqual(opening.count('ks999_makeNativeSettingCell('), 5)
        self.assertEqual(optional.count('ks999_makeNativeSettingCell('), 2)
        rows = ('splash', 'bottomBar', 'featuredAdFilter', 'commentInputHidden', 'hotEntryHidden', 'publishTime')
        for row, getter in zip(rows, ('SplashAdRemoval', 'BottomBarTransparent', 'FeaturedAdFilter', 'CommentInputHidden', 'HotEntryHidden', 'PublishTime')):
            source = optional if row == 'publishTime' else opening
            self.assertIn(f'{row}Item.currentValue = @(ks999_is{getter}Enabled());', source)
            self.assertIn(f'{row}Cell.delegate = page;', source)
            self.assertIn(f'{row}Item.firstInCard = {"YES" if row == "splash" else "NO"};', source)
            if row != 'hotEntryHidden':
                self.assertIn(f'{row}Item.lastInCard = NO;', source)
                self.assertIn(f'{row}Item.cardShowsSeparator = YES;', source)
        self.assertIn('splashCell.delegate = page;', C)
        self.assertIn('bottomBarCell.delegate = page;', C)
        self.assertIn('splashItem.currentValue = @(ks999_isSplashAdRemovalEnabled());', C)
        self.assertIn('bottomBarItem.currentValue = @(ks999_isBottomBarTransparentEnabled());', C)
        self.assertIn('splashItem.firstInCard = YES;', C)
        self.assertIn('splashItem.lastInCard = NO;', C)
        self.assertIn('splashItem.cardShowsSeparator = YES;', C)
        self.assertIn('bottomBarItem.firstInCard = NO;', C)
        self.assertIn('bottomBarItem.lastInCard = NO;', C)
        self.assertIn('bottomBarItem.cardShowsSeparator = YES;', C)
        self.assertIn('featuredAdFilterItem.lastInCard = NO;', C)
        self.assertIn('featuredAdFilterItem.cardShowsSeparator = YES;', C)
        self.assertIn('commentInputHiddenItem.lastInCard = NO;', C)
        self.assertIn('commentInputHiddenItem.cardShowsSeparator = YES;', C)
        self.assertIn('hotEntryHiddenItem.firstInCard = NO;', C)
        self.assertIn('hotEntryHiddenItem.lastInCard = !hasPublishTimeSettings;', C)
        self.assertIn('hotEntryHiddenItem.cardShowsSeparator = hasPublishTimeSettings;', C)
        self.assertIn('publishTimeColorItem.firstInCard = NO;', optional)
        self.assertIn('publishTimeColorItem.lastInCard = YES;', optional)
        self.assertIn('publishTimeColorItem.cardShowsSeparator = NO;', optional)
        self.assertIn('publishTimeColorItem.settingItemType = 2;', optional)
        self.assertIn('publishTimeColorCell.baseSettingItem != publishTimeColorItem', optional)
        for row in rows:
            if row == 'publishTime':
                self.assertLess(optional.index(f'ks999_validNativeSwitchCell({row}Cell, {row}Item)'),
                                optional.index('page.publishTimeCell ='))
                self.assertLess(opening.index('ks999_addOptionalPublishTimeSettings(page)'),
                                opening.index('[navigation pushViewController:page animated:YES];'))
            else:
                self.assertLess(opening.index(f'ks999_validNativeSwitchCell({row}Cell, {row}Item)'),
                                opening.index('[navigation pushViewController:page animated:YES];'))
        self.assertIn('cell.baseSettingItem == item && [cell.rightSwitch isKindOfClass:UISwitch.class]', C)
        self.assertIn('sender != cell.rightSwitch', C)
        self.assertIn('cell == self.splashCell && [item.settingKey isEqualToString:KS999SplashAdRemovalKey]', C)
        self.assertIn('cell == self.bottomBarCell && [item.settingKey isEqualToString:KS999BottomBarTransparentKey]', C)
        self.assertNotIn('启用插件', C)
        self.assertNotIn('KS999EnabledRowKey', C)
        self.assertNotIn('ks999_isEnabled', S)
        self.assertNotIn('ks999_setEnabled', S)

    def test_navigation_ownership_and_no_modal(self):
        self.assertIn('self.navigationController == self.managedNavigation',C)
        self.assertIn('[navigation setNavigationBarHidden:previousHidden animated:animated];',C)
        self.assertIn('context.isCancelled',C)
        self.assertIn('Keep the original snapshot for a later, completed pop.',C)
        self.assertIn('navigation.topViewController == strongSelf',C)
        self.assertIn('navigation.topViewController != owner',C)
        self.assertIn('navigation.transitionCoordinator',C)
        opening = body(C, 'void ks999_openSettings(')
        about = body(C, '- (BOOL)ks999_openAboutSection:(KS999AboutSection)section {')
        self.assertNotIn('presentViewController:', opening + about + E)
        self.assertIn('[navigation pushViewController:page animated:YES];', opening)
        self.assertIn('[navigation pushViewController:page animated:YES];', about)
        picker = body(C, '- (void)ks999_openPublishTimeColor:')
        # Exactly one permitted modal, isolated behind UIKit/ownership guards.
        self.assertEqual(C.count('presentViewController:'), 1)
        for guard in ('!NSThread.isMainThread', 'sender != self.publishTimeColorRow', '!sender.enabled',
                      '!self.viewIfLoaded.window', '!sender.window', 'sender.nativeCell.baseSettingItem != sender.item',
                      '[sender.item.settingKey isEqualToString:KS999PublishTimeColorKey]',
                      'navigation.topViewController != self', 'navigation.transitionCoordinator', 'self.transitionCoordinator',
                      'self.presentedViewController', 'self.publishTimeColorPicker', 'self.isBeingDismissed',
                      'self.isMovingFromParentViewController', '@available(iOS 14.0, *)'):
            self.assertLess(picker.index(guard), picker.index('presentViewController:'))
        for setup in ('UIColorPickerViewController *picker = [UIColorPickerViewController new];',
                      'picker.supportsAlpha = YES;', 'picker.selectedColor = ks999_publishTimeColor();',
                      'picker.delegate = self;', 'self.publishTimeColorPicker = picker;',
                      '[self presentViewController:picker animated:YES completion:nil];'):
            self.assertIn(setup, picker)
        ownership = body(C, '- (BOOL)ks999_ownsPublishTimePicker:')
        for token in ('NSThread.isMainThread', 'picker == self.publishTimeColorPicker', 'picker.delegate == self',
                      'self.presentedViewController == picker', 'picker.presentingViewController == self',
                      'self.navigationController.topViewController == self', '!self.isBeingDismissed',
                      '!self.isMovingFromParentViewController'):
            self.assertIn(token, ownership)
        select = body(C, '- (void)colorPickerViewControllerDidSelectColor:')
        self.assertLess(select.index('ks999_ownsPublishTimePicker:picker'), select.index('ks999_setPublishTimeColor('))
        self.assertNotIn('dispatch_after',C)

    def test_original_native_style_sampling(self):
        self.assertIn('@"通用设置"',E)
        self.assertIn('@"gifSettingModule.KSSettingHomeCardNormalCell"',E)
        self.assertIn('state.item.image = image.image;',E)
        self.assertIn('[state.row.nativeCell updateUIWithItem:state.item];',E)

    def test_splash_ad_switch_default_off_and_persistence(self):
        config=(P/'Sources/KS999Config.m').read_text()
        self.assertIn('KS999SplashAdRemovalKey = @"com.ygxmm.ks999.remove_splash_ads"',config)
        self.assertIn('NSUserDefaults.standardUserDefaults boolForKey:KS999SplashAdRemovalKey',config)
        self.assertIn('setBool:enabled forKey:KS999SplashAdRemovalKey',config)
        self.assertNotIn('registerDefaults',config)
        self.assertIn('ks999_systemIcon(@"nosign")',C)
        self.assertNotIn('默认关闭',E+C)
        self.assertNotIn('com.ygxmm.ks999.enabled',S)

    def test_commercial_splash_has_admission_and_completed_no_ad_tasks(self):
        self.assertIn('+ (BOOL)splashEnableWithLaunchType:(unsigned long long)launchType', H)
        self.assertIn('%hook KS999KwaiSplashAdService', H)
        self.assertIn('if (ks999_isSplashAdRemovalEnabled()) return NO;\n    return %orig(launchType);', H)
        self.assertIn('objc_lookUpClass("KSSplashAdService")', H)
        self.assertIn('class_getClassMethod(splash, @selector(splashEnableWithLaunchType:))', H)
        self.assertIn('class_getClassMethod(splash, @selector(hotLaunchTask))', H)
        self.assertIn('class_getInstanceMethod(splash, @selector(getSplashInfoTaskWithType:))', H)
        self.assertEqual(H.count('%init(KS999SplashAdEntry, KS999KwaiSplashAdService = splash);'), 1)
        self.assertIn('if (!ks999_isSplashAdRemovalEnabled()) return nil;', H)
        self.assertIn('return [taskClass taskWithResult:nil];', H)
        for signature, original in (
            ('+ (id)hotLaunchTask', '%orig'),
            ('- (id)getSplashInfoTaskWithType:(unsigned long long)launchType', '%orig(launchType)'),
        ):
            self.assertIn(f'{signature} {{\n    id task = ks999_emptyCommercialSplashTask();\n'
                          f'    if (task) return task;\n    return {original};\n}}', H)
        for broad in ('KSSplashDataManager', 'KSSplashContainer', 'KSSplashView',
                      'KSLaunchSplashViewController', 'KSBirthdaySplashService', 'cleanAdCacheAndIndexWithIds:'):
            self.assertNotIn(broad, H)

    def test_commercial_splash_registration_does_not_wait_for_settings_ui(self):
        ctor = H.split('%ctor {', 1)[1]
        install = H.split('static BOOL ks999_installHooks(void) {', 1)[1]
        self.assertLess(ctor.index('@"com.jiangjia.gif"'), ctor.index('ks999_installSplashHooks();'))
        self.assertLess(ctor.index('ks999_installSplashHooks();'), ctor.index('dispatch_async('))
        self.assertLess(install.index('ks999_installSplashHooks();'), install.index('ks999_nativeSettingsAvailable()'))

    def test_cube_bottom_bar_toggle_is_persistent_and_restores_native_request(self):
        config=(P/'Sources/KS999Config.m').read_text()
        bar=(P/'Sources/KS999BottomBar.m').read_text()
        self.assertIn('KS999BottomBarTransparentKey = @"com.ygxmm.ks999.bottom_bar_transparent"',config)
        self.assertIn('NSUserDefaults.standardUserDefaults boolForKey:KS999BottomBarTransparentKey',config)
        self.assertIn('setBool:enabled forKey:KS999BottomBarTransparentKey',config)
        self.assertIn('dispatch_once', config)
        self.assertIn('atomic_load(&ks999_bottomBarPreferenceCache)', config)
        self.assertIn('if (nativeUpdate) {', bar)
        self.assertIn('ks999_restoreBackground(bar, state);\n            nativeUpdate();', bar)
        self.assertIn('if (state && owned && ks999_isBottomBarTransparentEnabled()) ks999_hideBackground', bar)
        self.assertIn('if (view.superview != bar) continue;', bar)
        self.assertIn('if (layer.hidden && ![previous containsObject:layer]) continue;', bar)
        self.assertIn('for (CALayer *layer in state.hiddenBackgroundLayers) {', bar)
        self.assertIn('if (layer.superlayer == bar.layer && layer.hidden) layer.hidden = NO;', bar)
        self.assertIn('ks999_refreshCubeBottomBars();', C)
        self.assertIn('[NSHashTable weakObjectsHashTable]', bar)
        self.assertNotIn('UIApplication', bar)
        self.assertNotIn('setTranslucent:', H)
        self.assertNotIn('setAlpha:', H)
        self.assertNotIn('setHidden:', H)

    def test_four_home_pages_share_targeted_cube_bottom_bar(self):
        self.assertIn('%hook KS999KwaiCubeBottomBar',H)
        self.assertIn('objc_lookUpClass("KSCubeRFBottomBarView")',H)
        self.assertIn('@selector(updateBarColorWithPageProgress:pageConfig:isChildConfig:)',H)
        self.assertEqual(H.count('ks999_updateCubeBottomBar(self, ^{ %orig; });'), 4)
        bar = (P/'Sources/KS999BottomBar.m').read_text()
        self.assertIn('root.boxBarView != bar', bar)
        self.assertIn('rootView.window == bar.window', bar)
        self.assertIn('bar.backgroundView, bar.bgImageContentView, bar.blurMaskView, bar.shadowView', bar)
        self.assertNotIn('KSBTabBar',H)
        self.assertNotIn('bar.items',bar)
        self.assertIn('bottomBarItem.image = ks999_systemIcon(@"menubar.rectangle");',C)

    def test_group_title_is_above_the_card(self):
        self.assertIn('header.groupTitle = ks999_makeSettingsGroupTitle(@"插件");', E)
        self.assertIn('self.groupTitle.frame = CGRectMake(left, 0,', E)
        self.assertIn('self.row.frame = CGRectMake(0, titleHeight + KS999HeadingSpacing', E)
        self.assertIn('ceil(state.header.groupTitle.font.lineHeight)', E)
        self.assertEqual(C.count('ks999_makeSettingsGroupTitle(@"通用")'), 1)
        self.assertNotIn('subtitleLabel', E)
        self.assertNotIn('item.subtitle', E + C)

    def test_target_bundle_and_package_version(self):
        self.assertIn('@"com.jiangjia.gif"', H)
        self.assertEqual(plistlib.loads((P/'KS999.plist').read_bytes()),{'Filter':{'Bundles':['com.jiangjia.gif']}})
        self.assertRegex((P/'control').read_text(), r'(?m)^Version: 5\.2\.0(?:-[1-9][0-9]*)?$')

    def test_constructor_has_no_global_app_build_gate(self):
        ctor = H.split('%ctor {', 1)[1]
        guard = 'if (![bundle.bundleIdentifier isEqualToString:@"com.jiangjia.gif"]) return;'
        self.assertIn(guard, ctor)
        self.assertNotRegex(ctor, r'CFBundle(?:Version|ShortVersionString)|objectForInfoDictionaryKey:')
        for installer in ('ks999_installSplashHooks', 'ks999_installBottomBarHooks',
                          'ks999_installViewportHooks', 'ks999_installFeaturedAdHooks',
                          'ks999_installLivePreviewHooks', 'ks999_installFollowDetailHooks',
                          'ks999_installQuicksilverHooks'):
            self.assertLess(ctor.index(guard), ctor.index(installer + '();'))
        self.assertLess(ctor.index(guard), ctor.index('dispatch_async('))

    def test_display_name_keeps_package_and_preference_identity(self):
        title = '视频全屏+底栏透明'
        control = (P/'control').read_text()
        self.assertIn('Package: com.ygxmm.ks999\n', control)
        self.assertIn('Name: KS999\n', control)
        for feature in ('开屏广告过滤', '精选广告过滤', '视频全屏', '底栏透明', '动态文字', '精选直播控件适配'):
            self.assertIn(feature, control)
        self.assertEqual(json.loads((P/'tweak.json').read_text())['display_name'], title)
        self.assertIn(f'KS999DisplayName = @"{title}";', C)
        self.assertIn('ks999_makeNativeSetting(KS999DisplayName, KS999BottomBarTransparentKey, YES)', C)
        self.assertIn('page.title = KS999DisplayName;', C)
        self.assertIn('ks999_makeNativeSetting(@"KS999", @"com.ygxmm.ks999.settings", NO)', E)
        self.assertIn('header.accessibilityLabel = @"KS999";', E)
        sidebar = (P/'Sources/KS999SidebarEntry.m').read_text()
        self.assertIn('entry.entranceName = @"KS999";', sidebar)
        for entry in (E, sidebar):
            self.assertNotIn('KS999DisplayName', entry)

    def test_mall_and_controls_use_scoped_native_transactions(self):
        code = (P/'Sources/KS999Viewports.m').read_text()
        hooks = (P/'Hooks/KS999ViewportHooks.xm').read_text()
        self.assertIn('ks999_runMallRootLayout(self, host, ^{ %orig(host); });', hooks)
        self.assertIn('ks999_runPlayerControlsLayout(self, ^{ %orig; });', hooks)
        for old in ('mallAttempts', 'ks999_restoreMallOffset', 'ks999_layoutMall'):
            self.assertNotIn(old, code)
        for contract in ('page != ks999_mallLayoutPage',
                         'ks999_mallLayoutPage = previousPage;',
                         'ks999_playerLayoutContext = previousContext;',
                         'context == ks999_playerLayoutContext', 'owner.tableView != table',
                         'ks999_playerBottomInset(nativeInsets.bottom,',
                         'ks999_resizeFeed(owner, table, fullSize);'):
            self.assertIn(contract, code)
        self.assertNotIn('setSuperInsets:', code)
        self.assertNotIn('setSlideVCSize:', code)

    def test_single_item_and_full_layout_share_the_existing_inset_scope(self):
        hooks = (P/'Hooks/KS999ViewportHooks.xm').read_text()
        code = (P/'Sources/KS999Viewports.m').read_text()
        manager = hooks.split('%hook KS999KwaiControlManager', 1)[1].split('%end', 1)[0]
        self.assertIn('- (void)updateLayoutWithItems:(id)items majorDirection:(unsigned long long)direction mapTable:(id)mapTable {\n'
                      '    ks999_runPlayerControlsLayout(self, ^{ %orig(items, direction, mapTable); });\n}', manager)
        self.assertEqual(manager.count('ks999_runPlayerControlsLayout('), 2)
        install = hooks.split('if (feed && !controls) {', 1)[1].split('if (feed && !adControls)', 1)[0]
        self.assertLess(install.index('"v40@0:8@16Q24@32"'), install.index('%init('))
        scope = code.split('void ks999_runPlayerControlsLayout(', 1)[1].split('void ks999_restoreAdPlayerControls(', 1)[0]
        self.assertIn('manager == ks999_playerLayoutManager && context && context == ks999_playerLayoutContext', scope)
        self.assertIn('ks999_playerLayoutManager = record ? manager : nil;', scope)
        self.assertIn('@finally {\n        ks999_playerLayoutManager = previousManager;', scope)
        self.assertEqual(code.count('nativeInsets.bottom = ks999_playerBottomInset('), 1)

    def test_cold_root_reconciles_bar_after_layout_without_waiting_for_settings(self):
        ctor = H.split('%ctor {', 1)[1]
        install = H.split('static BOOL ks999_installHooks(void) {', 1)[1]
        for call in ('ks999_installBottomBarHooks();', 'ks999_installViewportHooks();'):
            self.assertLess(ctor.index(call), ctor.index('dispatch_async('))
            self.assertLess(install.index(call), install.index('ks999_nativeSettingsAvailable()'))
        self.assertEqual(H.count('%init(KS999CubeBottomBarEntry,'), 1)
        hooks = (P/'Hooks/KS999ViewportHooks.xm').read_text()
        root_hook = hooks.split('%hook KS999KwaiCubeRootAppearance', 1)[1].split('%end', 1)[0]
        self.assertEqual(root_hook.count('ks999_refreshRootBottomBar(self);'), 2)
        self.assertIn('- (void)viewDidLayoutSubviews', root_hook)
        bar = (P/'Sources/KS999BottomBar.m').read_text()
        self.assertIn('ks999_updateCubeBottomBar((KS999KwaiCubeBottomBar *)bar, nil);', bar)
        self.assertIn('if (color) {\n        state.nativeBackgroundColor = color;', bar)

    def test_ad_control_anchor_is_instance_bound_and_restorable(self):
        code = (P/'Sources/KS999Viewports.m').read_text()
        hooks = (P/'Hooks/KS999ViewportHooks.xm').read_text()
        self.assertEqual(hooks.count('ks999_updateAdPlayerControls(self);'), 2)
        self.assertIn('ks999_restoreAdPlayerControls(self);', hooks)
        for contract in ('"KSAdBottomComponent"', '"KSAdDetailLayoutManager"',
                         'constraint.firstItem != anchor || constraint.secondItem != container',
                         'constraint.firstAttribute != NSLayoutAttributeBottom',
                         'constraint.secondAttribute != NSLayoutAttributeBottom',
                         'state.viewport != record || state.constraint != constraint',
                         'constraint.constant == state.appliedConstant',
                         'constraint.constant = state.nativeConstant;',
                         'for (UIViewController *detail in record.adDetails.allObjects)',
                         'ks999_isClass(host, "KSUIEventInterceptView")'):
            self.assertIn(contract, code)
        self.assertIn('[manager iterateToUpdateViewFrames];', code)
        self.assertNotRegex(code, r'\b(?:player|photo)\.(?:frame|bounds|transform)\s*=')

if __name__ == '__main__': unittest.main(verbosity=2)

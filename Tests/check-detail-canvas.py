"""媒体画布与两项底部表现源码合同；不替代目标App图文/动图和UI视觉回归。"""
from pathlib import Path
import re,sys,unittest
P=Path(sys.argv.pop(1)) if len(sys.argv)>1 and not sys.argv[1].startswith('-') else Path(__file__).resolve().parents[1]
def read(n):
 p=P/n
 return p.read_text() if p.is_file() else ''
S=read('Sources/KS999DetailCanvas.m');H=read('Hooks/KS999FollowDetailHooks.xm');C=read('Sources/KS999Config.m')
def part(a,b):return S.partition(a)[2].partition(b)[0]
class CanvasContracts(unittest.TestCase):

 def test_native_bottom_backdrop_cleared_with_exact_rect(self):
  b=part('static BOOL ks999_detailDarkBackdrop(', 'void ks999_updateDetailBottom(')
  for x in ('CGColorGetAlpha(cg)','CGColorGetNumberOfComponents(cg)','ks999_detailRect(view.frame,rect)',
            'property.nativeColor = view.backgroundColor','view.backgroundColor = UIColor.clearColor',
            'ks999_detailRestoreShade(detail.viewIfLoaded)','if (![view.backgroundColor isEqual:UIColor.clearColor])'):
   self.assertIn(x,b)
  self.assertIn('p_applyFixedColorViewBackgroundWithReason:',H)
  self.assertEqual(H.count('ks999_reconcileDetailShade(self);'),1)
  self.assertEqual(S.count('void ks999_reconcileDetailShade('),1)
  self.assertEqual(S.count('void ks999_restoreDetailShades('),1)
 def test_old_writer_replaced_not_stacked(self):
  self.assertFalse((P/'Sources/KS999FollowDetail.m').exists())
  self.assertFalse((P/'Headers/KS999FollowDetailPolicy.h').exists())
  self.assertIn('KS999DetailCanvasPolicy.h',S)
  self.assertEqual(S.count('void ks999_runFollowPhotoLayout('),1)
 def test_ownership_not_business_number(self):
  b=part('static BOOL ks999_detailPageContext(', 'static BOOL ks999_detailPageReady(')
  for x in ('ctx.containerVC!=page','ctx.layoutConfig!=page.layoutConfig','manager.context!=ctx','manager.delegate!=page','page.containerFactory.factoryContext!=ctx'):
   self.assertIn(x,b)
  self.assertNotRegex(b,r'bizType|useIntent|FollowDetailContainerFactory')
 def test_current_binding_bidirectional(self):
  b=part('static KS999DetailBinding *ks999_detailBinding(', '// 控件仅作只读快照')
  for x in ('detail.parentViewController!=page','[cell.grootViewItem viewController]!=detail','[cell.grootViewItem layoutConfig]!=page.layoutConfig','[photo viewModel]!=detail.viewModel','[detail.viewModel feed]!=photo.feed','target != cell','anchor.window != host.window','cell.window != host.window','host.window!=page.viewIfLoaded.window','media.window!=host.window','player.window!=host.window'):
   self.assertIn(x,b)
 def test_media_not_forced_fill(self):
  self.assertNotIn('.isFullScreenAdapted',S)
  self.assertNotRegex(S,r'(?:playerSize|needOverspread|photoSkipCrop|photoFrameStyle|imageDisplayContentMode|scalingMode)\s*=')
  self.assertNotIn('isVideo || album);',read('Headers/KS999DetailCanvasPolicy.h'))
  self.assertEqual(S.count('input.feedBottomBarHeight=0;'),1)
 def test_album_uses_feed_and_owned_surface(self):
  b=part('static BOOL ks999_detailOrdinaryMedia(', 'static KS999DetailBinding *ks999_detailBinding(')
  for x in ('feed.isVideo || feed.isImage || feed.isLivePhoto || album','!feed.isPanoramicVideo && ![feed kIsAd]'):
   self.assertIn(x,b)
  self.assertNotRegex(b,r'isGif|isAnimated|photoType\s*==')
 def test_originals_once_and_no_global_hook(self):
  self.assertEqual(H.count('%orig'),10)
  self.assertNotIn('%hook UIView',H)
  self.assertNotIn('%hook CALayer',H)
  self.assertNotIn('- (UIColor *)_backgroundViewBackgroundColorForFeed:',H)
 def test_scoped_input_and_finally(self):
  for x in ('BOOL sameArguments=b && config==b.config && model==b.model;','id result=nativeBuilder();','ks999_detailCanvasTakeInput(&consumed,sameArguments,eligible)','@finally { ks999_detailScope=previous; }','scope.normalized=YES;'):
   self.assertIn(x,S)
  self.assertEqual(S.count('id result=nativeBuilder();'),1)
 def test_candidate_cell_exact_page_geometry(self):
  b=part('static KS999DetailBinding *ks999_detailBinding(', '// 控件仅作只读快照')
  for x in ('const uint64_t currentIndex = pager.currentIndex;',
            '[host convertRect:host.bounds toView:table]',
            '[anchor convertRect:anchor.bounds toView:table]',
            '!ks999_detailRect(hostRect,cellRect)',
            '!ks999_detailSize(hostRect.size,viewport.size)',
            '!ks999_detailSize(anchorRect.size,viewport.size)',
            'ks999_detailCanvasNear(hostRect.origin.x,viewport.origin.x)',
            'ks999_detailCanvasNear(anchorRect.origin.x,viewport.origin.x)',
            '.anchorIndex = anchor.index', '.hostTop = hostRect.origin.y',
            '.anchorTop = anchorRect.origin.y', '.tableTop = viewport.origin.y',
            '[pager respondsToSelector:@selector(isDispatchingLifeCycle)]', 'pager.isDispatchingLifeCycle',
            'if (!ks999_detailCanvasCanPrepareCell(geometry)) return nil;'):
   self.assertIn(x,b)
  self.assertEqual(S.count('ks999_detailCanvasCanPrepareCell('),1)
 def test_current_anchor_and_target_are_unique_table_members(self):
  selector=part('static KS999KwaiFeaturedCell *ks999_detailUniquePagingCell(', 'static KS999DetailBinding *ks999_detailBinding(')
  for x in ('for (KS999KwaiFeaturedCell *candidate in cells)',
            'ks999_detailClass(candidate,"KSTBrowseTableViewCell")',
            'candidate.superview != table', 'candidate.index != index',
            'if (match) return nil;', 'match = candidate;', 'return match;'):
   self.assertIn(x,selector)
  binding=part('static KS999DetailBinding *ks999_detailBinding(', '// 控件仅作只读快照')
  for x in ('[table cellsOnTableView]', 'ks999_detailUniquePagingCell(cells,table,currentIndex)',
            'index == currentIndex ? anchor : ks999_detailUniquePagingCell(cells,table,index)',
            'if (!anchor || target != cell || anchor.window != host.window || cell.window != host.window) return nil;'):
   self.assertIn(x,binding)
  detail=part('static KS999KwaiFollowDetail *ks999_detailCurrentDetail(', 'static BOOL ks999_detailInputIdle(')
  self.assertIn('ks999_detailUniquePagingCell(cells,table,table.currentIndex)',detail)
 def test_media_canvas_retained_only_for_same_paging_binding(self):
  b=part('static KS999DetailBinding *ks999_detailResolveLayoutBinding(', 'static void ks999_detailForgetMediaState(')
  for x in ('old && old.photo==photo && ks999_detailSame(old)','ks999_detailOwnsMedia(previous)','ks999_detailPageReady(old.page)','ks999_detailPagingInFlight(old)','ks999_detailCellMatchesPagingTarget(old)','ks999_detailLayoutAction(facts)','rejected && ks999_detailSame(rejected)'):
   self.assertIn(x,b)
  b=part('void ks999_runFollowPhotoLayout(', 'id ks999_buildFollowPhotoConfig(')
  self.assertIn('ks999_detailResolveLayoutBinding(value,current,old,',b)
  self.assertIn('scope.binding=b;ks999_detailScope=scope;',b)
  self.assertEqual(b.count('@try { nativeLayout(); }'),1)
  self.assertIn('ks999_detailOwnsMedia(old)) return;',b)
  self.assertIn('if (!ks999_detailControlsEqual(controls))',b)
  self.assertIn('ks999_detailNativeReset(value);return;',b)
  update=part('void ks999_updateFollowDetail(', 'void ks999_updateFollowBrowse(')
  self.assertIn('ks999_detailResolveLayoutBinding(photo,nil,old,enabled,&action)',update)
 def test_retained_binding_does_not_bypass_media_modes_or_new_windows(self):
  b=part('static BOOL ks999_detailCellMatchesPagingTarget(', 'static KS999DetailBinding *ks999_detailResolveLayoutBinding(')
  for x in ('ks999_detailMediaModeAllowed(b.photo,b.detail)','ks999_detailOrdinaryMedia(b.photo,b.media)','b.host.window!=b.window','b.media.window!=b.window','b.table.window!=b.window','distance>1','ks999_detailCanvasNear(b.bottom,b.config.bottomTabBarHeight)','ks999_detailUniquePagingCell(cells,b.table,index)!=b.cell','fabs(rect.origin.y-b.table.bounds.origin.y)<=b.fullSize.height+.5'):
   self.assertIn(x,b)
  flight=part('static BOOL ks999_detailPagingInFlight(', 'static BOOL ks999_detailCellMatchesPagingTarget(')
  self.assertNotIn('isDispatchingLifeCycle',flight)
 def test_ui_not_written_and_world_geometry_checked(self):
  # 两项精确例外分别由独立合同核验：启动临时输入、原生拥有者唯一渐变矩形写者。
  quick=part('if (ks999_quicksilverPhotoScopeActive())', 'if (!ks999_detailClass(result,')
  self.assertIn('ks999_planQuicksilverPhotoInput(config,model,result,&target)',quick)
  self.assertIn('input.slideVCSize=target;',quick)
  self.assertEqual(S.count('input.slideVCSize=target;'),1)
  self.assertEqual(S.count('view.frame = frame;'),1)
  writer=part('static void ks999_detailSetGradientFrame(', 'static void ks999_detailRestoreGradient(')
  self.assertIn('view.frame = frame;',writer)
  unchanged=S.replace('input.slideVCSize=target;','/* 启动临时输入唯一例外 */',1).replace('view.frame = frame;','/* 唯一渐变矩形写者 */',1)
  for pattern in (r'\b(?:v|view|node|input|fake|bg|table|b\.(?:host|media|player|pagesView)|g\.view)\.(?:frame|bounds|contentOffset|contentSize|transform|browseVCSize|slideVCSize)\s*=',r'setFrame:|setBounds:|setContentOffset:|dispatch_after|NSTimer'):
   self.assertNotRegex(unchanged,pattern)
  for x in ('g.windowFrame=[v convertRect:v.bounds toView:b.window]','g.view.window!=g.window','ks999_detailRect(g.view.bounds,g.bounds)','[g.view convertRect:g.view.bounds toView:g.window],g.windowFrame','[node isKindOfClass:UILabel.class]','[node isKindOfClass:UIControl.class]'):
   self.assertIn(x,S)
 def test_ui_failure_withdraws_not_repositions(self):
  b=part('void ks999_runFollowPhotoLayout(', 'id ks999_buildFollowPhotoConfig(')
  self.assertIn('if (!ks999_detailControlsEqual(controls))',b)
  self.assertIn('ks999_detailNativeReset(value);return;',b)
  self.assertIn('ks999_detailRejectedKey,b',b)
  self.assertNotIn('controls.frame',b)
 def test_control_snapshot_budget_accepts_the_observed_102_view_card(self):
  # Source-level regression: it does not execute Objective-C or UIKit.
  body=part('static NSArray *ks999_detailControls(', 'static BOOL ks999_detailControlsEqual(')
  budget=re.search(r'if \(views\.count>(\d+)\) return nil;',body)
  self.assertIsNotNone(budget)
  limit=int(budget.group(1))
  self.assertGreaterEqual(limit,102, 'the observed current card was rejected before fullscreen normalization')
  self.assertLessEqual(limit,512, 'snapshot work must remain bounded')
  for count in (99,100,101,102,103,512):
   with self.subTest(views=count): self.assertFalse(count>limit)
  self.assertTrue(513>limit)
  self.assertIn('while (pending.count && inspected++<512)',body)
  self.assertIn('if (pending.count) return nil;',body)
  self.assertIn('if (v.window!=b.window) return nil;',body)
  self.assertIn('if (v==b.media || v==b.player || v==b.pagesView) continue;',body)
  apply=part('void ks999_runFollowPhotoLayout(', 'id ks999_buildFollowPhotoConfig(')
  self.assertIn('NSArray *controls=b?ks999_detailControls(b):nil;',apply)
  self.assertIn('scope=(b && controls)?[KS999DetailScope new]:nil;',apply)
  self.assertIn('if (!ks999_detailControlsEqual(controls))',apply)
 def test_same_info_and_geometry_before_restore(self):
  b=part('static BOOL ks999_detailOwnsMedia(', 'void ks999_runFollowPhotoLayout(')
  for x in ('b.photo.photoLayoutInfo==s.info','s.photoFrame','s.mediaFrame','s.playerFrame','s.pagesFrame','BOOL restore=ks999_detailOwnsMedia(s)','if (restore) ks999_detailNativeReset(photo)'):
   self.assertIn(x,b)
 def test_bottom_transparency_is_page_owned_not_media_owned(self):
  b=part('static void ks999_detailReconcileBar(', 'static void ks999_detailBarsForPage(')
  self.assertIn('ks999_detailPageContext(page)',b)
  self.assertIn('ks999_detailBottomOwnedByPage(page,c)',b)
  self.assertNotIn('ks999_detailCurrentDetail(page)',b)
  self.assertNotIn('ks999_detailBinding(',b)
  update=part('void ks999_updateFollowBrowse(', 'void ks999_restoreFollowBrowse(')
  self.assertIn('ks999_detailPageContext(page)',update)
  self.assertIn('ks999_detailBarsForPage(page);',update)
 def test_separate_preferences_and_priority(self):
  self.assertIn('KS999CommentInputHiddenKey = @"com.ygxmm.ks999.hide_comment_input_bar"',C)
  b=part('static void ks999_detailReconcileBar(', 'static void ks999_detailBarsForPage(')
  self.assertIn('ks999_detailBarMode(YES,YES,ks999_isCommentInputHiddenEnabled()',b)
  self.assertIn('ks999_isBottomBarTransparentEnabled(),exclusive)',b)
  self.assertIn('BOOL hide=mode==KS999DetailBarHidden, clear=mode==KS999DetailBarTransparent',b)
 def test_actual_component_not_proxy_service(self):
  b=part('static KS999KwaiDetailBottom *ks999_detailBottomForInput(', 'static BOOL ks999_detailBarSame(')
  self.assertIn('components.count>512',b)
  self.assertIn('candidate.factoryContext!=page.factoryContext',b)
  self.assertIn('candidate.fakeInputView!=input',b)
  self.assertIn('if (match) return nil;',b)
  self.assertNotRegex(S,r'\b(?:serviceBus|moduleManager|allServicesDict)\b|NSProxy\s*\*')
 def test_three_background_layers_and_exclusive_hide(self):
  for x in ('fake.contentBackgroundView','fake.underlineView','bg.subviews.count==1 && bg.subviews.firstObject==input','s.input!=input || s.fake!=fake','p.view!=targets[i]','p.parent!=[(UIView *)targets[i] superview]'):
   self.assertIn(x,S)
  self.assertNotIn('removeFromSuperview',S)
  self.assertNotIn('deleteComment',S)
 def test_foreign_value_yields_and_restore_only_applied(self):
  for x in ('p.colorYielded=YES','p.hiddenYielded=YES','p.colorOwned && !p.colorYielded','p.hiddenOwned && !p.hiddenYielded','ks999_detailEqualColor(v.backgroundColor,UIColor.clearColor)','v.superview!=p.parent'):
   self.assertIn(x,S)
 def test_native_color_and_layout_are_different_events(self):
  self.assertIn('ks999_updateDetailBottom(self, YES',H)
  self.assertIn('ks999_updateDetailBottom(self, NO',H)
  # 9ecba2c 真机验证语义：原生赋色事务先还属性、再恢复整栏，最后由唯一
  # 协调路径重清；普通布局不得清掉让权记录。v57 忽略 nativeColors 会永久让权。
  self.assertEqual(S.count('if (nativeColors) ks999_detailRestoreProperties(s);'),2)
  self.assertEqual(S.count('else if (nativeUpdate) ks999_detailPrepareNativeHidden(s);'),2)
  self.assertEqual(S.count('if (nativeColors) ks999_detailRestoreBar('),2)
  self.assertEqual(S.count('@finally { ks999_detailBarNativeDepth--;s.updating=NO; }'),2)
  for head,tail in (('void ks999_updateDetailBottom(','void ks999_updateDetailInput('),
                    ('void ks999_updateDetailInput(','void ks999_updateFollowDetail(')):
   body=part(head,tail);transaction=body[body.index('@try {'):]
   order=[transaction.index(x) for x in ('if (nativeColors) ks999_detailRestoreProperties(s);',
           'if (nativeUpdate) nativeUpdate();','if (nativeColors) ks999_detailRestoreBar(')]
   self.assertEqual(order,sorted(order))
   self.assertLess(order[-1],transaction.index('ks999_detailReconcileBar(component);'))
 def test_scrub_shade_can_reach_only_the_owner_in_the_component_table(self):
  # 10129: the direct factory slot was nil, but manager.components had 144 entries.
  selector=part('static KS999KwaiDetailBottom *ks999_detailDragBottom(', 'static BOOL ks999_detailAllowsCleanScreenDrag(')
  for token in ('page.containerFactory.bottomViewComponent','page.componentManager.components',
                'components.count>512','ks999_detailDragOwnerMatches(', 'if (match) return nil;'):
   self.assertIn(token,selector)
  gate=part('static BOOL ks999_detailAllowsCleanScreenDrag(', 'static BOOL ks999_detailBarSame(')
  self.assertLess(gate.index('[detail kmpIsDragPlayProgress]'),gate.index('ks999_detailDragBottom(page,detail)'))
  self.assertNotIn('method_getImplementation(',gate)
  self.assertNotRegex(gate,r'facts\.(?:same\w*|uniqueCurrentCard)\s*=\s*true')
 def test_clean_screen_drag_exception_single_shared_and_host_tested(self):
  gate=part('static BOOL ks999_detailDragOwnerMatches(', 'static BOOL ks999_detailBarSame(')
  for x in ('facts.cleanScreenMode=detail.isInZoomInCleanScreenMode;',
            'ks999_detailPageContext(page)','ks999_detailDragOwnerMatches(component,page,detail)',
            'component.currentViewController==page','component.detailViewController==detail',
            'component.isShowingSlideCommentView','component.currentFeed==feed',
            '@selector(kmpIsDragPlayProgress)','@selector(kmpIsBeginLongPressSpeed)',
            'strcmp(method_getTypeEncoding(dragGetter),"B16@0:8")',
            'strcmp(method_getTypeEncoding(speedGetter),"B16@0:8")',
            'ks999_detailUniquePagingCell(cells,table,table.currentIndex)==cell',
            'facts.scrolling=table.dragging || table.decelerating || table.isRepositioning || table.isFastAnimation',
            'facts.sameModel=[photo viewModel]==detail.viewModel && [detail.viewModel feed]==feed',
            'facts.sameWindow=window && host.window==window && input.window==window && media.window==window',
            'ks999_detailCleanScreenDragAllowed(facts)'):
   self.assertIn(x,gate)
  self.assertEqual(S.count('ks999_detailAllowsCleanScreenDrag('),3)
  self.assertEqual(S.count('ks999_detailCleanScreenDragAllowed('),1)
  shade=part('static BOOL ks999_detailShadeExit(','static BOOL ks999_detailShadeClearable(')
  self.assertIn('if ([detail isInCommentVideoZoomingMode]) return YES;',shade)
  self.assertIn('if (detail.isInZoomInCleanScreenMode && !ks999_detailAllowsCleanScreenDrag(detail,nil,page)) return YES;',shade)
  self.assertIn('(!detail.isInZoomInCleanScreenMode || ks999_detailAllowsCleanScreenDrag(detail,c,page))',
                part('static BOOL ks999_detailInputIdle(','static void ks999_detailReconcileBar('))
  policy=read('Headers/KS999DetailPresentationPolicy.h')
  self.assertIn('KS999DetailCleanScreenFacts',policy)
  self.assertIn('ks999_detailCleanScreenDragAllowed(KS999DetailCleanScreenFacts f)',policy)
  self.assertIn('ks999_detailCleanScreenDragAllowed',read('Tests/detail-presentation-policy.c'))
  self.assertEqual(H.count('%orig'),10)
  for x in ('dispatch_after','NSTimer','%hook UIView','%hook CALayer'):
   self.assertNotIn(x,S+H)
 def test_comment_and_voice_excluded(self):
  idle=part('static BOOL ks999_detailInputIdle(', 'static void ks999_detailReconcileBar(')
  for x in ('!c.isShowingSlideCommentView','!fake.isCommentPanelScene','!fake.isVoiceInputState',
            '!detail.updatingContentLayout','![detail isInCommentVideoZoomingMode]',
            '![detail isVideoZoomingModeUsed]','!detail.isInZoomInCleanScreenMode'):
   self.assertIn(x,idle)
  self.assertNotIn('c.commentPanelOpenning',idle)
 def test_restore_background_even_if_input_binding_changes(self):
  b=part('static KS999DetailBarRestoreFacts ks999_detailBarRestoreFacts(', 'static void ks999_detailRestoreBar(')
  self.assertIn('p.outerBackground ? c.backgroundView==v : c.backgroundView==s.background',b)
  self.assertIn('BOOL inputBinding=context && c.backgroundView==s.background && c.fakeInputView==s.input &&',b)
  self.assertIn('s.input && s.input.superview==s.background',b)
  self.assertNotIn('c.fakeInputView==s.input',b.split('BOOL component=',1)[1].split(';',1)[0])
  restore=part('static void ks999_detailRestoreProperties(', 'static void ks999_detailPrepareNativeHidden(')
  self.assertNotIn('ks999_detailBarSame(s)',restore)
  self.assertEqual(restore.count('ks999_detailCanRestoreBarProperty('),2)
  self.assertIn('p.outerBackground || property,p.outerBackground',b)

  b=part('static BOOL ks999_detailBarSame(', 'static void ks999_detailRestoreProperties(')
  for x in ('s.context.containerVC==s.page','c.factoryContext==s.context','c.fakeInputView==s.input','c.backgroundView==s.input.superview','s.fake.superview==s.input','s.input.window==s.window'):
   self.assertIn(x,b)
 def test_existing_exit_and_refresh_reused(self):
  self.assertIn('ks999_restoreFollowBrowse(self);',read('Hooks/KS999ViewportHooks.xm'))
  self.assertIn('ks999_refreshFollowDetails();',read('Sources/KS999BottomBar.m'))
  self.assertIn('ks999_detailPhotos.allObjects',S)
  self.assertIn('ks999_detailBars.allObjects',S)
if __name__=='__main__':unittest.main()

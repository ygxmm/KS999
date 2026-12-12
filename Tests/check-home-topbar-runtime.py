#!/usr/bin/env python3
"""Source contracts and an explicit independent model. NOT Objective-C/UIKit execution."""
from pathlib import Path
import re,sys,unittest
from dataclasses import dataclass,field
P=Path(sys.argv.pop(1)) if len(sys.argv)>1 and not sys.argv[1].startswith('-') else Path(__file__).resolve().parents[1]
S=(P/'Sources/KS999HomeTopBar.m').read_text()
def body(name):
    m=re.search(r'\b'+re.escape(name)+r'\([^;{}]*\)\s*\{',S)
    if not m:raise AssertionError(name)
    start=m.end();depth=1
    for t in re.finditer(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*[\s\S]*?\*/|[{}]',S[start:]):
        if t.group()=='{':depth+=1
        elif t.group()=='}':
            depth-=1
            if not depth:return S[start:start+t.start()]
    raise AssertionError('unclosed '+name)
class SourceContracts(unittest.TestCase):
    def test_scoped_hooks_and_complete_abi_gate(self):
        install=body('ks999_installHomeTopBarHooks')
        self.assertEqual(install.count('MSHookMessageEx('),7)
        self.assertLess(install.index('HTABI(UIView.class'),install.index('MSHookMessageEx('))
        self.assertIn('"leftButtons","rightButtons"',install)
        self.assertNotRegex(S,r'MSHookMessageEx\((?:UIView|UIScrollView)\.class')
        for x in ['NSTimer','CADisplayLink','dispatch_after','CFBundleVersion','Process.id']:self.assertNotIn(x,S)
    def test_separate_tracking_from_existing_gate_lease(self):
        self.assertNotIn('tracking',body('HTVisible'))
        self.assertIn('tracking',body('HTIdle'));self.assertIn('HTIdle(p)',body('HTCapture'))
        gate=body('HTGate');self.assertEqual(gate.count('HTOrigGate('),1)
        self.assertIn('gesture != p.pan',gate);self.assertIn('object_getClass(self)',gate)
        self.assertNotIn('HTIdle',gate);self.assertNotIn('HTCommit',gate)
        self.assertIn('return NO;',gate)
    def test_reordered_restore_independent_of_selected_index(self):
        lease=body('HTLease');self.assertIn('matches == 1',lease);self.assertNotIn('r.index',lease)
        self.assertIn('page == r.page',lease);self.assertIn('view.superview != r.parent',lease)
        self.assertNotRegex(lease,r'selectedVC|window|SimplifiedEnabled')
        self.assertIn('items[index] == p.current.view',body('HTSelection'))
    def test_foreign_baseline_is_not_public_recapture_authority(self):
        ret=body('HTReturnPlan');self.assertIn('r.blockedTransform',ret);self.assertIn('r.blockedHidden',ret)
        self.assertIn('state.needsNative = YES',ret)
        self.assertIn('HTCommit(state,NO)',body('HTReconcile'))
        self.assertIn('state.needsNative && !nativeBoundary',body('HTCommit'))
    def test_barriers_are_resource_scoped(self):
        b=body('HTBarriersAllow')
        self.assertIn('if (!overlap) continue',b);self.assertIn('fresh.view == v',b)
        self.assertIn('!nativeBoundary || !HTIdentity(v)',b)
        self.assertNotIn('quarantine',S);self.assertIn('HTPrune(state)',b)
    def test_restore_compare_lease_and_independent_resources(self):
        b=body('HTReturnPlan');self.assertIn('CGAffineTransformEqualToTransform(now,r.applied)',b)
        self.assertIn('HTLease(p,r) && v.hidden',b)
        self.assertIn('@catch',b);self.assertIn('r.blockedTransform',b)
        self.assertIn('state.plan = nil',body('HTReturn'))
    def test_mutation_reentry_invalidates_commit(self):
        b=body('HTBegin');self.assertIn('state.mutationDepth',b);self.assertIn('state.revision++',b)
        self.assertIn('state.revision == revision',body('HTCanCommit'))
        commit=body('HTCommit');self.assertIn('state.mutationDepth++',commit)
        self.assertIn('@finally { state.mutationDepth--; }',commit)
        self.assertIn('state.needsNative = YES; HTReturn(state)',commit)
        self.assertIn('!state.nativeFailed',body('HTEnd'))
    def test_return_revision_checked_after_every_native_getter_and_setter(self):
        b=body('HTReturnPlan')
        self.assertGreaterEqual(b.count('HTReturnRevision(state,revision)'),7)
        for setter in ['v.transform = CGAffineTransformIdentity;', 'v.hidden = r.hiddenBaseline;']:
            self.assertRegex(b,re.escape(setter)+r'\s*if \(!HTReturnRevision\(state,revision\)\) return;')
        self.assertIn('NSUInteger revision = state.revision;',body('HTReturn'))
        self.assertIn('HTReturnPlan(state,old,revision)',body('HTReturn'))
        self.assertIn('HTBlockOutstanding(state)',body('HTBegin'))
        self.assertIn('HTBlockPlan(state.plan)',body('HTBlockOutstanding'))
        self.assertIn('r.blockedHidden |= r.ownsHidden;',body('HTBlockPlan'))
        self.assertIn('r.blockedTransform |= r.ownsTransform;',body('HTBlockPlan'))
    def test_native_orig_once_and_outer_only(self):
        for n in ['HTResize','HTUpdate']:
            b=body(n);self.assertEqual(len(re.findall(r'HTOrig\w+\(',b)),1)
            self.assertIn('@finally',b)
        self.assertIn('ORIGINAL(self,cmd); completed = YES;',S)
        self.assertIn('state.depth == 1',body('HTEnd'))
        self.assertIn('HTCommit(state,YES)',body('HTEnd'))
    def test_protected_snapshots_are_real_weak_guards(self):
        for n in ['HTGuard','HTGuardValid','HTButtonGuards','HTCaptureGuards','HTProtected']:body(n)
        b=body('HTCaptureGuards')
        self.assertIn('p.rootScroll',b);self.assertIn('g.view == r.view',b)
        self.assertIn('HTProtected(p)',body('HTCanCommit'))
        self.assertIn('HTProtected(p)',body('HTLive'))
        self.assertIn('p.protectedBaseline = guards',b)
        self.assertNotRegex(S,r'@property\([^)]*strong[^)]*\)\s*(?:UIView|UIScrollView|UIWindow|UIViewController|UIPanGestureRecognizer)\s*\*')
    def test_no_old_writers_or_geometry_setters(self):
        # g is KS999HTGuard: these are snapshot assignments, not UIView setters.
        code=S.replace(body('HTGuard'),'')
        self.assertNotRegex(code,r'\.(?:frame|bounds|center|alpha|contentOffset|contentInset|scrollEnabled|enabled)\s*=(?!=)')
        self.assertNotRegex(S,r'setFrame:|setCenter:|setContentOffset:|removeFromSuperview|setSelectedIndex:')
        commit=body('HTCommit');self.assertIn('r != p.current && r != p.line',commit)
        self.assertIn('CGAffineTransformMakeTranslation(p.delta,0)',body('HTCapture'))
    def test_bounded_refresh_and_no_view_loading(self):
        self.assertIn('pass < 2',body('HTRefresh'));self.assertIn('depth > 12',body('HTWalk'))
        self.assertIn('seen.count >= 128',body('HTWalk'));self.assertIn('viewIfLoaded',body('HTWalk'))
        self.assertIn('UIWindowScene',body('ks999_refreshHomeTopBars'))
        self.assertNotIn('UIApplication.sharedApplication.windows',S)
    def test_no_stale_scaffolding(self):
        for x in ['state.committing','skipTail','quarantine','unresolved','&p->_index']:self.assertNotIn(x,S)

# Independent event model, deliberately not a parser/emulator of the Objective-C runtime.
@dataclass(eq=False)
class View:
    page:int
    parent:str='titles'
    hidden:bool=False
    tx:float=0
    x:float=0
    writes:int=0
@dataclass
class Resource:
    view:View
    page:int
    parent:str
    role:str
    hidden:bool
    owned_h:bool=False
    owned_t:bool=False
    blocked_h:bool=False
    blocked_t:bool=False
    applied:float=0
@dataclass
class Plan:
    resources:list
    selected:View
    line:View
    index:int
    owner:object
    delta:float
    applied:bool=False

class Model:
    def __init__(self):
        self.items=[View(i,x=i*53+26.5) for i in range(5)]
        self.index=1;self.line=View(100,x=self.items[1].x);self.edit=View(101)
        self.owner=object();self.enabled=True;self.visible=True;self.tracking=False
        self.plan=None;self.deferred=[];self.needs=False;self.rev=0;self.mut=0;self.depth=0;self.busy=False;self.failed=False
        self.orig=0;self.onwrite=None;self.protected=0;self.commits=0
    def res(self,p):return p.resources
    def lease(self,p,r):
        if p.owner is not self.owner or r.view.parent!=r.parent or r.view.page!=r.page:return False
        return sum(v is r.view for v in self.items)==1 if r.role=='item' else (self.line if r.role=='line' else self.edit) is r.view
    def select(self,p):return p.index==self.index and self.items[self.index] is p.selected
    def live(self,p):
        return p and p.applied and p.owner is self.owner and self.visible and self.select(p) and all(self.lease(p,r) and (r.view.tx==r.applied and not r.view.hidden if r.role=='line' or r.view is p.selected else r.view.hidden) for r in p.resources)
    def put(self,v,key,value):
        setattr(v,key,value);v.writes+=1
        if self.onwrite:self.onwrite(self,v,key)
    def outstanding(self,p):return any(r.owned_h or r.owned_t or r.blocked_h or r.blocked_t for r in p.resources)
    def block_outstanding(self):
        plans=self.deferred+([self.plan] if self.plan else [])
        for p in plans:
            for r in p.resources:r.blocked_h|=r.owned_h;r.blocked_t|=r.owned_t
        self.needs=True
    def restore(self):
        if self.plan and self.plan not in self.deferred:self.deferred.append(self.plan)
        self.plan=None;self.mut+=1;rev=self.rev
        try:
            for p in self.deferred:
                for r in p.resources:
                    if rev!=self.rev:self.block_outstanding();return
                    if (not r.owned_h or r.blocked_h) and (not r.owned_t or r.blocked_t):continue
                    if not self.lease(p,r):r.blocked_h|=r.owned_h;r.blocked_t|=r.owned_t;self.needs=True;continue
                    try:
                        if r.owned_t and not r.blocked_t:
                            if r.view.tx==r.applied:
                                self.put(r.view,'tx',0)
                                if rev!=self.rev:self.block_outstanding();return
                                if self.lease(p,r) and r.view.tx==0:r.owned_t=False
                                else:r.blocked_t=True;self.needs=True
                            else:r.owned_t=False;r.blocked_t=True;self.needs=True
                        if r.owned_h and not r.blocked_h:
                            if self.lease(p,r) and r.view.hidden:
                                self.put(r.view,'hidden',r.hidden)
                                if rev!=self.rev:self.block_outstanding();return
                                if self.lease(p,r) and r.view.hidden==r.hidden:r.owned_h=False
                                else:r.blocked_h=True;self.needs=True
                            else:r.owned_h=False;r.blocked_h=True;self.needs=True
                    except RuntimeError:r.blocked_t|=r.owned_t;r.blocked_h|=r.owned_h;self.needs=True
            self.deferred=[p for p in self.deferred if self.outstanding(p)]
        finally:self.mut-=1
    def capture(self):
        if not self.enabled or not self.visible or self.tracking or not 0<=self.index<len(self.items):return None
        current=self.items[self.index]
        if current.hidden or self.line.hidden or current.tx or self.line.tx or len({v.page for v in self.items})!=len(self.items):return None
        if self.line.x!=current.x:return None
        rs=[Resource(v,v.page,v.parent,'item',v.hidden) for v in self.items]
        rs += [Resource(self.line,self.line.page,self.line.parent,'line',self.line.hidden),Resource(self.edit,self.edit.page,self.edit.parent,'edit',self.edit.hidden)]
        return Plan(rs,current,self.line,self.index,self.owner,145.5-current.x)
    def barriers(self,p,native):
        views=[r.view for r in p.resources]
        for old in self.deferred:
            for r in old.resources:
                if r.view not in views:continue
                if r.owned_t or r.blocked_t:
                    if not native or r.view.tx:return False
                    r.owned_t=r.blocked_t=False
                if r.owned_h or r.blocked_h:
                    if not native or r.view.hidden!=r.hidden:return False
                    r.owned_h=r.blocked_h=False
        self.deferred=[old for old in self.deferred if self.outstanding(old)]
        return True
    def can(self,p,rev,guard):
        return self.plan is p and rev==self.rev and not self.needs and self.enabled and self.visible and self.select(p) and self.protected==guard
    def commit(self,native=False):
        if self.needs and not native:return
        rev=self.rev;p=self.capture()
        if not p or not self.barriers(p,native) or rev!=self.rev:return
        if native:self.needs=False
        self.plan=p;self.mut+=1;guard=self.protected
        try:
            for r in p.resources:
                if not self.can(p,rev,guard) or not self.lease(p,r):raise RuntimeError('abort')
                if r.view is not p.selected and r.role!='line' and not r.view.hidden:
                    r.owned_h=True;self.put(r.view,'hidden',True)
                    if not self.can(p,rev,guard) or not self.lease(p,r) or not r.view.hidden:raise RuntimeError('abort')
            for r in p.resources:
                if r.view is p.selected or r.role=='line':
                    if not self.can(p,rev,guard) or r.view.tx:raise RuntimeError('abort')
                    r.owned_t=True;r.applied=p.delta;self.put(r.view,'tx',p.delta)
                    if not self.can(p,rev,guard) or not self.lease(p,r) or r.view.tx!=p.delta:raise RuntimeError('abort')
            p.applied=True
            if not self.can(p,rev,guard) or not self.live(p):raise RuntimeError('abort')
            self.commits+=1
        except RuntimeError:self.needs=True;self.restore()
        finally:self.mut-=1
    def refresh(self):
        if self.depth or self.busy or self.mut:return
        self.busy=True
        try:
            if self.enabled and self.live(self.plan):return
            if self.plan and self.enabled and self.visible and self.select(self.plan):self.needs=True
            self.restore()
            if self.enabled:self.commit()
        finally:self.busy=False
    def native(self,fn=lambda m:None,fail=False):
        token=True
        if self.mut or (self.busy and not self.depth):self.rev+=1;self.block_outstanding();token=False
        else:
            self.depth+=1
            if self.depth==1:self.busy=True;self.failed=False;self.restore()
        self.orig+=1
        try:
            fn(self)
            if fail:raise RuntimeError('native')
        except RuntimeError:
            if token:self.failed=True
        finally:
            if token:
                try:
                    if self.depth==1:
                        if not self.failed and self.enabled:self.commit(True)
                        elif self.failed:self.needs=True
                        if not self.enabled:self.restore()
                finally:
                    self.depth-=1
                    if not self.depth:self.busy=False
    def gate(self,original=True,receiver='inner',pan='channel'):
        return not (original and self.enabled and receiver=='inner' and pan=='channel' and not self.depth and not self.busy and not self.mut and not self.needs and self.live(self.plan)) if original else False
    def clean(self):return not any(v.hidden or v.tx for v in self.items+[self.line,self.edit])

class ExplicitStateModel(unittest.TestCase):
    def test_default_off_no_writes_and_gate_passthrough(self):
        m=Model();m.enabled=False;m.refresh();m.native()
        self.assertTrue(m.clean());self.assertIsNone(m.plan);self.assertTrue(m.gate())
    def test_current_and_line_center_other_items_hidden(self):
        m=Model();m.refresh();self.assertTrue(m.live(m.plan))
        self.assertFalse(m.items[1].hidden);self.assertFalse(m.line.hidden)
        self.assertEqual(m.items[1].x+m.items[1].tx,145.5);self.assertEqual(m.line.x+m.line.tx,145.5)
        self.assertTrue(all(v.hidden for i,v in enumerate(m.items) if i!=1));self.assertTrue(m.edit.hidden)
    def test_tracking_existing_gate_remains_effective(self):
        m=Model();m.refresh();m.tracking=True;m.refresh();self.assertFalse(m.gate());self.assertTrue(m.live(m.plan))
    def test_tracking_cannot_create_new_plan(self):
        m=Model();m.tracking=True;m.refresh();self.assertIsNone(m.plan);self.assertTrue(m.gate())
    def test_root_otherpan_and_orig_false_remain_native(self):
        m=Model();m.refresh();self.assertTrue(m.gate(receiver='root'));self.assertTrue(m.gate(pan='gallery'));self.assertFalse(m.gate(False))
    def test_close_returns_five_hidden_and_two_transforms(self):
        m=Model();m.refresh();m.enabled=False;m.refresh();self.assertTrue(m.clean());self.assertIsNone(m.plan)
    def test_offscreen_restore_ignores_visibility(self):
        m=Model();m.refresh();m.visible=False;m.refresh();self.assertTrue(m.clean())
    def test_selection_change_native_recaptures_new_current(self):
        m=Model();m.refresh()
        def switch(x):x.index=2;x.line.x=x.items[2].x
        m.native(switch);self.assertTrue(m.live(m.plan));self.assertFalse(m.items[2].hidden);self.assertTrue(m.items[1].hidden)
    def test_reorder_still_restores_physical_member(self):
        m=Model();m.refresh();old=m.items[1];m.items[1],m.items[2]=m.items[2],m.items[1];m.index=2
        m.enabled=False;m.refresh();self.assertFalse(old.hidden);self.assertEqual(old.tx,0);self.assertTrue(m.clean())
    def test_replaced_line_tombstone_not_global_veto(self):
        m=Model();m.refresh();old=m.line;m.line=View(100,x=m.items[1].x);m.native()
        self.assertTrue(m.live(m.plan));self.assertNotEqual(old.tx,0)
        m.enabled=False;m.refresh();self.assertTrue(m.clean());self.assertNotEqual(old.tx,0)
    def test_foreign_baseline_not_reclaimed_by_public_refresh(self):
        m=Model();m.refresh();m.items[1].tx=0;m.refresh()
        self.assertIsNone(m.plan);self.assertEqual(m.items[1].tx,0);self.assertTrue(m.needs)
        m.native();self.assertTrue(m.live(m.plan))
    def test_foreign_hidden_baseline_not_reclaimed(self):
        m=Model();m.refresh();m.items[0].hidden=False;m.refresh()
        self.assertFalse(m.items[0].hidden);self.assertIsNone(m.plan)
        m.native();self.assertTrue(m.live(m.plan))
    def test_foreign_matrix_not_overwritten_even_if_later_equals_old(self):
        m=Model();m.refresh();dx=m.plan.delta;m.items[1].tx=9;m.refresh();self.assertEqual(m.items[1].tx,9)
        m.items[1].tx=dx;m.refresh();self.assertEqual(m.items[1].tx,dx);self.assertIsNone(m.plan)
        m.native(lambda x:setattr(x.items[1],'tx',0));self.assertTrue(m.live(m.plan))
    def test_parent_transfer_never_gets_old_baseline(self):
        m=Model();m.refresh();v=m.items[0];v.parent='foreign';m.enabled=False;m.refresh();self.assertTrue(v.hidden)
    def test_page_rebind_not_old_restore(self):
        m=Model();m.refresh();v=m.items[0];v.page=77;m.enabled=False;m.refresh();self.assertTrue(v.hidden)
    def test_native_layout_does_not_accumulate_translation(self):
        m=Model();m.refresh()
        for _ in range(4):m.native()
        self.assertEqual(m.items[1].tx,66);self.assertEqual(m.line.tx,66);self.assertEqual(m.orig,4)
    def test_nested_native_orig_each_once(self):
        m=Model();m.refresh();before=m.commits;m.native(lambda x:x.native())
        self.assertEqual(m.orig,2);self.assertEqual(m.commits,before+1);self.assertTrue(m.live(m.plan))
    def test_commit_native_reentry_defers_lost_resource_without_retry_loop(self):
        m=Model();calls=[]
        def once(x,v,k):
            if not calls:calls.append(1);x.native()
        m.onwrite=once;m.refresh()
        self.assertTrue(m.needs);self.assertIsNone(m.plan)
        self.assertEqual(m.orig,1);self.assertEqual(sum(v.writes for v in m.items+[m.line,m.edit]),1)
        self.assertTrue(m.items[0].hidden)
        self.assertTrue(any(r.blocked_h for p in m.deferred for r in p.resources))
        # Reentry revoked our authority. Only a later completed native baseline
        # may resolve the uncertain property; do not force the old baseline now.
        m.onwrite=None;m.native(lambda x:setattr(x.items[0],'hidden',False))
        self.assertTrue(m.live(m.plan))
    def test_last_pref_off_during_setter_no_residue(self):
        m=Model();calls=[]
        def once(x,v,k):
            if not calls:calls.append(1);x.enabled=False;x.refresh()
        m.onwrite=once;m.refresh();self.assertTrue(m.clean());self.assertIsNone(m.plan)
    def test_partial_setter_exception_independent_resources_restored(self):
        m=Model();calls=[]
        def once(x,v,k):
            if not calls:calls.append(1);raise RuntimeError('setter')
        m.onwrite=once;m.refresh();self.assertTrue(m.clean());self.assertIsNone(m.plan)
    def test_protected_geometry_change_aborts_commit(self):
        m=Model();calls=[]
        def once(x,v,k):
            if not calls:calls.append(1);x.protected=9
        m.onwrite=once;m.refresh();self.assertTrue(m.clean());self.assertEqual(m.protected,9)
    def test_two_tops_do_not_share_transaction_state(self):
        a,b=Model(),Model();a.refresh();b.refresh();a.enabled=False;a.refresh()
        self.assertTrue(a.clean());self.assertTrue(b.live(b.plan));self.assertFalse(b.gate())
    def test_failed_native_never_grants_new_capture(self):
        m=Model();m.refresh();m.native(fail=True);self.assertTrue(m.clean());self.assertIsNone(m.plan)
        m.refresh();self.assertIsNone(m.plan);m.native();self.assertTrue(m.live(m.plan))
    def test_return_reentry_keeps_native_hidden_last_write_when_off(self):
        m=Model();m.refresh();m.enabled=False;seen=[]
        def once(x,v,k):
            if not seen:
                seen.append(True)
                x.native(lambda n:setattr(n.items[2],'hidden',True))
        m.onwrite=once;m.refresh()
        self.assertTrue(seen);self.assertTrue(m.items[2].hidden)
        writes=m.items[2].writes;m.refresh()
        self.assertEqual(m.items[2].writes,writes)
        self.assertIsNone(m.plan);self.assertTrue(m.needs)
    def test_return_reentry_keeps_native_transform_last_write_when_off(self):
        m=Model();m.refresh();m.enabled=False;seen=[];applied=m.line.tx
        def once(x,v,k):
            if not seen:
                seen.append(True)
                x.native(lambda n:setattr(n.line,'tx',applied))
        m.onwrite=once;m.refresh()
        self.assertEqual(m.line.tx,applied)
        writes=m.line.writes;m.refresh();self.assertEqual(m.line.writes,writes)
    def test_commit_reentry_cannot_restore_over_new_native_value(self):
        m=Model();seen=[]
        def once(x,v,k):
            if not seen:
                seen.append(True)
                def native(n):n.enabled=False;v.hidden=True
                x.native(native)
        m.onwrite=once;m.refresh()
        self.assertFalse(m.enabled);self.assertTrue(m.items[0].hidden)
        self.assertIsNone(m.plan);self.assertTrue(m.needs)
    def test_invalid_initial_selection_no_write(self):
        m=Model();m.index=8;m.refresh();self.assertTrue(m.clean());self.assertIsNone(m.plan)

if __name__=='__main__':unittest.main()

#if os(macOS)
import AppKit
import MetalKit

@MainActor
protocol PrismOpticalView: AnyObject {
    var prismSupport: PrismControlSupport { get }
    func prismSurfaces() -> [PrismSurface]
}

@MainActor
final class PrismControlSupport {
    weak var owner:NSView?
    let id=UUID(),secondaryID=UUID()
    var profile:String
    var radius:CGFloat
    var material:Float=0
    private var pointerMonitor:Any?

    var position=PrismSpring()
    var jelly=PrismJellyMotion()
    var continuous=false
    var continuousPhase:Double=0
    private var lastPointer:CGPoint?
    private var lastPointerTime:Double=0
    var hasOpticalParent:Bool {
        var current=owner?.superview
        while let ancestor=current,ancestor !== scene {
            if let panel=ancestor as? PrismPanel,panel.isOpticalCarrier{return true}
            current=ancestor.superview
        }
        return false
    }
    private var surfaceOnly:Bool {profile == "field" || profile == "panel" || profile == "card" || profile == "progress"}
    private var isAccentKnob:Bool {owner is PrismSwitch || owner is PrismSlider}
    func end() {
        stopPointerObservation()
        guard jelly.release() else{return}
        if scene?.reducedMotion == true {jelly.cancel()}
        updateContentPose();scene?.wake(self);invalidate()
    }
    /// Used by keyboard/accessibility activation without a pointer tracking cycle.
    func activate() {
        if jelly.isHeld {end()}
        else if !jelly.isActive {begin();end()}
    }
    func setPosition(_ value:Double,animated:Bool=true) {
        if animated,let scene,!scene.reducedMotion,isVisible {
            let changed=position.target != value;position.target=value
            if changed && jelly.kind != .button {jelly.pulseSelection()}
            scene.wake(self)
        } else {position.snap(to:value)}
        invalidate()
    }
    @discardableResult func advance(_ dt:Double,reduced:Bool)->Bool {
        if reduced {cancelMotion();return false}
        if continuous || (profile == "progress" && !position.isResting) {
            continuousPhase=PrismMotion.wrap(continuousPhase+min(dt,0.06),period:continuous ? PrismMotion.cycle : 1.1)
        }
        let b:Bool
        if profile == "progress" {b=position.advanceProgress(by:dt)}
        else if jelly.kind == .toggle {b=position.advanceReference(by:dt,stiffness:410,damping:24)}
        else if jelly.kind == .selection {b=position.advanceReference(by:dt,stiffness:315,damping:18)}
        else {b=position.advance(by:dt)}
        let a=jelly.advance(by:dt,externalPositionVelocity:reflectionTravelVelocity,
                            reflectionPixels:jelly.kind == .toggle ? 140 : 850)
        updateContentPose();invalidateContent()
        return a || b || (continuous && isVisible)
    }
    func cancelMotion() {
        stopPointerObservation();jelly.cancel();position.snap(to:position.target);updateContentPose();invalidateContent()
    }
    private var reflectionTravelVelocity:Double {
        if jelly.kind == .toggle {return position.velocity*20}
        if jelly.kind == .selection,let control=owner as? PrismSegmentedControl {
            return position.velocity*Double(control.bounds.width)/Double(max(1,control.segmentCount))
        }
        return 0
    }
    private func visualPose(_ rect:CGRect)->(CGFloat,CGFloat,CGFloat,CGFloat,Float) {
        if jelly.kind == .toggle {
            let stretch=(min(0.20,abs(position.velocity)*20*0.0013)+max(0,min(1,jelly.press.value))*0.09)*jelly.elasticity
            return (CGFloat(1+stretch),CGFloat(1/sqrt(1+stretch)),0,0,Float(stretch*2))
        }
        if jelly.kind == .selection {
            let speed=min(0.36,abs(position.velocity)*Double(rect.width+6)*0.00048)*jelly.elasticity
            return (CGFloat(1+speed),CGFloat(1/sqrt(1+speed)),0,0,Float(min(1,speed*2.4)))
        }
        return (CGFloat(jelly.scaleX),CGFloat(jelly.scaleY),CGFloat(jelly.offsetX),CGFloat(jelly.offsetY),Float(jelly.stretch))
    }
    private func applyMotion(to surface:inout PrismSurface,animated:Bool) {
        guard animated,scene?.reducedMotion != true else{return}
        if !jelly.isActive && !jelly.isHeld && (jelly.kind == .button || position.isResting) {return}
        let pose=visualPose(surface.rect)
        let cx=surface.rect.midX+pose.2,cy=surface.rect.midY+pose.3
        surface.rect=CGRect(x:cx-surface.rect.width*pose.0/2,y:cy-surface.rect.height*pose.1/2,
                            width:surface.rect.width*pose.0,height:surface.rect.height*pose.1)
        surface.radius *= min(pose.0,pose.1)
        surface.press=Float(jelly.press.value);surface.impulse=Float(jelly.wave.value)
        surface.phase=Float(jelly.phase);surface.stretch=pose.4
        surface.touch=SIMD2(Float(jelly.pointX),Float(jelly.pointY))
        surface.velocity=SIMD2(Float(jelly.flowX.value),Float(jelly.flowY.value))
        surface.tilt=SIMD2(Float(jelly.reflectionX.value),Float(jelly.reflectionY.value))
        if jelly.kind == .toggle {surface.velocity.x=Float(max(-2,min(2,position.velocity*20/160)))}
        if jelly.kind == .selection {surface.velocity.x=Float(max(-2,min(2,position.velocity*Double(surface.rect.width)/850)))}
    }

    init(_ owner:NSView,profile:String="control",radius:CGFloat=18,kind:PrismJellyMotion.Kind = .button) {
        self.owner=owner;self.profile=profile;self.radius=radius;jelly.kind=kind
    }
    var scene:PrismSceneView? {
        var view=owner?.superview
        while let current=view {if let scene=current as? PrismSceneView{return scene};view=current.superview};return nil
    }
    var isVisible:Bool {guard let owner,owner.window != nil else{return false};return !owner.isHiddenOrHasHiddenAncestor && !owner.visibleRect.isEmpty}
    func invalidateContent(){owner?.needsDisplay=true}
    func invalidate(){invalidateContent();scene?.invalidate()}
    func begin(_ point:NSPoint?=nil) {
        guard let owner else{return}
        if jelly.isHeld {return}
        let point=point ?? NSPoint(x:owner.bounds.midX,y:owner.bounds.midY)
        let normalizedY=point.y/max(1,owner.bounds.height)
        jelly.begin(pointX:Double(point.x/max(1,owner.bounds.width)),pointY:Double(owner.isFlipped ? normalizedY : 1-normalizedY),
                    nested:hasOpticalParent && !isAccentKnob,surfaceOnly:surfaceOnly,field:profile == "field")
        lastPointer=point;lastPointerTime=ProcessInfo.processInfo.systemUptime
        if scene?.reducedMotion == true {jelly.cancel();invalidate();return}
        pointerMonitor=NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDragged]) { [weak self] event in
            guard let self,let view=self.owner,event.window === view.window else{return event}
            self.move(view.convert(event.locationInWindow,from:nil));return event
        }
        scene?.wake(self);updateContentPose();invalidate()
    }
    func move(_ point:NSPoint) {
        guard let owner,jelly.isHeld else{return}
        let now=ProcessInfo.processInfo.systemUptime,dt=max(0.008,now-lastPointerTime),last=lastPointer ?? point
        let y=point.y/max(1,owner.bounds.height)
        jelly.move(pointX:Double(point.x/max(1,owner.bounds.width)),pointY:Double(owner.isFlipped ? y : 1-y),
                   velocityX:Double(point.x-last.x)/(dt*1000),velocityY:Double(point.y-last.y)*(owner.isFlipped ? 1 : -1)/(dt*1000))
        lastPointer=point;lastPointerTime=now;scene?.wake(self)
    }
    private func stopPointerObservation(){if let pointerMonitor{NSEvent.removeMonitor(pointerMonitor)};pointerMonitor=nil}
    private func updateContentPose(){owner?.needsDisplay=true}
    /// Match the optical visual pose while leaving the NSControl frame intact.
    func drawContent(_ body:()->Void) {
        guard let owner,let context=NSGraphicsContext.current?.cgContext else{body();return}
        context.saveGState()
        context.translateBy(x:owner.bounds.midX+CGFloat(jelly.offsetX),y:owner.bounds.midY+CGFloat(jelly.offsetY)*(owner.isFlipped ? 1 : -1))
        context.scaleBy(x:CGFloat(jelly.scaleX),y:CGFloat(jelly.scaleY))
        context.translateBy(x:-owner.bounds.midX,y:-owner.bounds.midY)
        body();context.restoreGState()
    }
    func surface(_ local:CGRect?=nil,profile:String?=nil,radius:CGFloat?=nil,animated:Bool=true)->PrismSurface? {
        guard let owner,let scene,isVisible else{return nil}
        let rect=owner.convert(local ?? owner.bounds.insetBy(dx:3,dy:3),to:scene)
        // Optical lobes may extend beyond the native hit frame; only ancestor
        // clipping should cut them. NSClipView.visibleRect preserves scrolling.
        let clip=owner.superview.map{$0.convert($0.visibleRect,to:scene)}?.intersection(scene.bounds) ?? scene.bounds
        guard !clip.isNull,!clip.isEmpty else{return nil}
        var result=PrismSurface(id:id,rect:rect,clip:clip,radius:radius ?? self.radius,profile:profile ?? self.profile)
        result.material=material;result.opacity=Float(owner.alphaValue)
        if let control=owner as? NSControl,!control.isEnabled {result.opacity *= 0.46}
        var ancestor=owner.superview
        while let current=ancestor,current !== scene {
            result.opacity *= Float(current.alphaValue)
            if result.carrier == nil,let panel=current as? PrismPanel,panel.isOpticalCarrier {result.carrier=panel.prismSupport.id}
            ancestor=current.superview
        }
        if hasOpticalParent && result.profile == "button-text" {result.profile="button-text-light"}
        if hasOpticalParent && result.profile == "button-icon" {result.profile="button-icon-light"}
        if hasOpticalParent && jelly.kind == .selection {result.profile="light"}
        applyMotion(to:&result,animated:animated)
        return result
    }
}

/// A real NSView container: controls are ordinary AppKit responders above one Metal layer.
@MainActor
public final class PrismSceneView:NSView {
    public let contentView=PrismLayoutView()
    private let metalView:MTKView
    private let renderer:PrismRenderer
    private var timer:Timer?
    private var active:[ObjectIdentifier:PrismControlSupport]=[:]
    private var lastTick=ProcessInfo.processInfo.systemUptime
    private var queued=false
    private var scrollObserver:NSObjectProtocol?
    private var windowObservers:[NSObjectProtocol]=[]
    private var errorLabel:NSTextField?
    public var onRenderError:((Error)->Void)?
    public var maximumPixelRatio:CGFloat=1.7 { didSet{resizeDrawable();invalidate()} }
    public var reducedMotion:Bool=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        didSet { if reducedMotion { stopMotion() };invalidate() }
    }
    public var background:PrismBackground {
        get{renderer.background}
        set{renderer.background=newValue;updateAppearance();invalidate()}
    }
    public var material:PrismMaterial {get{renderer.material}set{renderer.material=newValue;invalidate()}}
    public override var isFlipped:Bool{true}
    public var rendererDescription:String {"Metal · \(renderer.rendererName)"}
    public var renderError:Error? {renderer.lastError}
    public var renderingStats:[String:Any] {
        var stats=renderer.performanceStats;stats["animationTimerActive"]=timer != nil;return stats
    }
    public init(frame:NSRect = .zero,background:PrismBackground = .paper) throws {
        guard let device=MTLCreateSystemDefaultDevice() else {throw PrismGlassError.unsupported("No Metal-capable device")}
        renderer=try PrismRenderer(device:device)
        metalView=MTKView(frame:frame,device:device)
        super.init(frame:frame)
        renderer.background=background
        metalView.colorPixelFormat = .bgra8Unorm;metalView.framebufferOnly=true
        metalView.autoResizeDrawable=false;metalView.isPaused=true;metalView.enableSetNeedsDisplay=true
        metalView.delegate=renderer
        addSubview(metalView);addSubview(contentView)
        renderer.provideSurfaces={ [weak self] in self?.collectSurfaces() ?? [] }
        renderer.onError={ [weak self] error in self?.show(error) }
        scrollObserver=NotificationCenter.default.addObserver(forName:NSView.boundsDidChangeNotification,object:nil,queue:.main) { [weak self] notification in
            guard notification.object is NSClipView else{return}
            Task { @MainActor in self?.invalidate() }
        }
        for name in [NSWindow.didDeminiaturizeNotification,NSWindow.didBecomeKeyNotification] {
            windowObservers.append(NotificationCenter.default.addObserver(forName:name,object:nil,queue:.main) { [weak self] notification in
                Task { @MainActor in
                    guard let self,let window=notification.object as? NSWindow,window === self.window else{return}
                    self.invalidate()
                }
            })
        }
        updateAppearance()
    }
    public required init?(coder:NSCoder){return nil}
    deinit { timer?.invalidate();if let scrollObserver{NotificationCenter.default.removeObserver(scrollObserver)};for observer in windowObservers{NotificationCenter.default.removeObserver(observer)} }
    public override func layout() {
        super.layout();metalView.frame=bounds;contentView.frame=bounds;resizeDrawable();invalidate()
        errorLabel?.frame=CGRect(x:20,y:20,width:max(0,bounds.width-40),height:100)
    }
    public override func viewDidMoveToWindow(){super.viewDidMoveToWindow();resizeDrawable();invalidate()}
    public override func viewDidChangeBackingProperties(){super.viewDidChangeBackingProperties();resizeDrawable();invalidate()}
    public override func viewDidHide(){super.viewDidHide();stopMotion()}
    public override func viewDidUnhide(){super.viewDidUnhide();invalidate()}
    private func resizeDrawable() {
        let d=min(max(0.7,maximumPixelRatio),window?.backingScaleFactor ?? 2)
        let size=CGSize(width:max(1,ceil(bounds.width*d)),height:max(1,ceil(bounds.height*d)))
        if metalView.drawableSize != size { metalView.drawableSize=size }
    }
    private func updateAppearance() {
        appearance=NSAppearance(named:renderer.background.isDark || (renderer.background == .custom && renderer.customDark) ? .darkAqua : .aqua)
        contentView.needsDisplay=true
    }
    /// Supply the actual map/photo backing the controls; no window capture or web renderer is involved.
    public func setBackdrop(_ image:CGImage,dark:Bool=false) {
        renderer.customImage=image;renderer.customDark=dark;background = .custom
    }
    public func invalidate() {
        guard !queued else{return};queued=true
        DispatchQueue.main.async { [weak self] in
            guard let self else{return};self.queued=false
            guard self.window != nil,!self.isHiddenOrHasHiddenAncestor else{return}
            self.resizeDrawable();self.metalView.setNeedsDisplay(self.metalView.bounds)
            self.resumeVisibleIndicators(in:self.contentView)
        }
    }
    func wake(_ support:PrismControlSupport) {
        guard !reducedMotion,support.isVisible else{return}
        active[ObjectIdentifier(support)]=support
        if timer == nil {
            lastTick=ProcessInfo.processInfo.systemUptime
            let timer=Timer(timeInterval:1/60.0,repeats:true) { [weak self] _ in
                Task { @MainActor in self?.tick() }
            }
            self.timer=timer;RunLoop.main.add(timer,forMode:.common)
        }
    }
    private func tick() {
        guard window?.isVisible == true,!isHiddenOrHasHiddenAncestor else {stopMotion();return}
        let now=ProcessInfo.processInfo.systemUptime,dt=now-lastTick;lastTick=now
        active=active.filter { _,support in { if !support.isVisible { support.cancelMotion();return false };return support.advance(dt,reduced:reducedMotion) }() }
        metalView.setNeedsDisplay(metalView.bounds)
        if active.isEmpty{timer?.invalidate();timer=nil}
    }
    private func stopMotion() {
        timer?.invalidate();timer=nil
        for support in active.values {support.cancelMotion()}
        active.removeAll()
        // A held, settled control is intentionally absent from the animation
        // map. Clear it too when hiding or enabling reduced motion.
        func cancelAll(_ view:NSView) {
            if let optical=view as? PrismOpticalView {optical.prismSupport.cancelMotion()}
            for child in view.subviews {cancelAll(child)}
        }
        cancelAll(contentView)
    }
    private func resumeVisibleIndicators(in view:NSView) {
        guard !view.isHiddenOrHasHiddenAncestor,!view.visibleRect.isEmpty else{return}
        if let optical=view as? PrismOpticalView,optical.prismSupport.continuous {wake(optical.prismSupport)}
        for child in view.subviews {resumeVisibleIndicators(in:child)}
    }
    private func collectSurfaces()->[PrismSurface] {
        var result:[PrismSurface]=[]
        func collect(_ view:NSView) {
            guard !view.isHiddenOrHasHiddenAncestor,!view.visibleRect.isEmpty else{return}
            if let optical=view as? PrismOpticalView {result.append(contentsOf:optical.prismSurfaces())}
            for child in view.subviews {collect(child)}
        }
        collect(contentView);return result
    }
    private func show(_ error:Error) {
        stopMotion()
        if errorLabel == nil {
            let label=NSTextField(wrappingLabelWithString:"")
            label.textColor = .systemRed;label.backgroundColor = .windowBackgroundColor;label.drawsBackground=true
            addSubview(label);errorLabel=label;needsLayout=true
        }
        errorLabel?.stringValue="液态玻璃渲染失败\n\(error.localizedDescription)"
        onRenderError?(error)
    }
    /// Exports the optical/background layers. Native text is intentionally excluded from this shader diagnostic.
    public func opticalSnapshot() throws -> CGImage {try renderer.snapshot()}
}

/// Convenient top-left layout container for native controls.
@MainActor
public class PrismLayoutView:NSView {
    public override var isFlipped:Bool{true}
    public var onLayout:((PrismLayoutView)->Void)?
    public override func layout(){super.layout();onLayout?(self)}
}

@MainActor
public class PrismPanel:PrismLayoutView,PrismOpticalView {
    lazy var prismSupport=PrismControlSupport(self,profile:"panel",radius:26)
    public var cornerRadius:CGFloat=26 {didSet{prismSupport.radius=cornerRadius;prismSupport.invalidate()}}
    public var isOpticalCarrier=true {didSet{prismSupport.invalidate()}}
    public var isVeil=false {didSet{prismSupport.invalidate()}}
    public var materialProfile:String="panel" {didSet{prismSupport.profile=materialProfile;prismSupport.invalidate()}}
    public override func layout(){super.layout();prismSupport.invalidate()}
    public override func viewDidMoveToWindow(){super.viewDidMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface] {
        guard var s=prismSupport.surface() else{return[]}
        s.captureCarrier=isOpticalCarrier;s.veil=isVeil ? 1 : 0
        return[s]
    }
}
#endif

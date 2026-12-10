#if os(iOS)
import UIKit
import MetalKit

@MainActor
protocol PrismOpticalView:AnyObject {
    var prismSupport:PrismControlSupport{get}
    func prismSurfaces()->[PrismSurface]
}

@MainActor
final class PrismControlSupport {
    weak var owner:UIView?
    let id=UUID(),secondaryID=UUID()
    var profile:String
    var radius:CGFloat
    var material:Float=0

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
            return position.velocity*Double(control.bounds.width)/Double(max(1,control.numberOfSegments))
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

    init(_ owner:UIView,profile:String="control",radius:CGFloat=18,kind:PrismJellyMotion.Kind = .button) {
        self.owner=owner;self.profile=profile;self.radius=radius;jelly.kind=kind
    }
    var scene:PrismSceneView? {
        var view=owner?.superview
        while let current=view {if let scene=current as? PrismSceneView{return scene};view=current.superview};return nil
    }
    var isVisible:Bool {
        guard let owner,let scene,owner.window != nil,!owner.isHidden,owner.alpha>0 else{return false}
        var rect=owner.convert(owner.bounds,to:scene),p=owner.superview
        while let current=p,current !== scene {
            if current.isHidden || current.alpha<=0{return false}
            if current.clipsToBounds{rect=rect.intersection(current.convert(current.bounds,to:scene))};p=current.superview
        }
        return !rect.intersection(scene.bounds).isEmpty && !rect.isNull
    }
    func invalidateContent(){owner?.setNeedsDisplay()}
    func invalidate(){invalidateContent();scene?.invalidate()}
    func begin(_ point:CGPoint?=nil) {
        guard let owner,!jelly.isHeld else{return}
        let point=point ?? CGPoint(x:owner.bounds.midX,y:owner.bounds.midY)
        jelly.begin(pointX:Double(point.x/max(1,owner.bounds.width)),pointY:Double(point.y/max(1,owner.bounds.height)),
                    nested:hasOpticalParent && !isAccentKnob,surfaceOnly:surfaceOnly,field:profile == "field")
        lastPointer=point;lastPointerTime=CACurrentMediaTime()
        if scene?.reducedMotion == true {jelly.cancel();invalidate();return}
        scene?.wake(self);updateContentPose();invalidate()
    }
    func move(_ point:CGPoint) {
        guard let owner,jelly.isHeld else{return}
        let now=CACurrentMediaTime(),dt=max(0.008,now-lastPointerTime),last=lastPointer ?? point
        jelly.move(pointX:Double(point.x/max(1,owner.bounds.width)),pointY:Double(point.y/max(1,owner.bounds.height)),
                   velocityX:Double(point.x-last.x)/(dt*1000),velocityY:Double(point.y-last.y)/(dt*1000))
        lastPointer=point;lastPointerTime=now;scene?.wake(self)
    }
    private func stopPointerObservation(){}
    func reapplyContentPose() { updateContentPose() }
    private func updateContentPose() {
        guard let button=owner as? PrismButton else{return}
        let sx=CGFloat(jelly.scaleX),sy=CGFloat(jelly.scaleY),dx=CGFloat(jelly.offsetX),dy=CGFloat(jelly.offsetY)
        // Transform only native text/image presentation. UIView bounds and hit
        // testing remain unchanged, and editable controls never receive it.
        let parts:[UIView?]=[button.titleLabel,button.imageView]
        for child in parts.compactMap({$0}) {
            let tx=dx+(child.center.x-button.bounds.midX)*(sx-1)
            let ty=dy+(child.center.y-button.bounds.midY)*(sy-1)
            child.transform=CGAffineTransform(a:sx,b:0,c:0,d:sy,tx:tx,ty:ty)
        }
    }
    func surface(_ local:CGRect?=nil,profile:String?=nil,radius:CGFloat?=nil,animated:Bool=true)->PrismSurface? {
        guard let owner,let scene,isVisible else{return nil}
        let rect=owner.convert(local ?? owner.bounds.insetBy(dx:3,dy:3),to:scene)
        var clip=scene.bounds,p=owner.superview,carrier:UUID?,opacity=owner.alpha
        while let current=p,current !== scene {
            if current.clipsToBounds{clip=clip.intersection(current.convert(current.bounds,to:scene))}
            opacity *= current.alpha
            if carrier == nil,let panel=current as? PrismPanel,panel.isOpticalCarrier{carrier=panel.prismSupport.id}
            p=current.superview
        }
        guard !clip.isNull,!clip.isEmpty else{return nil}
        var s=PrismSurface(id:id,rect:rect,clip:clip,radius:radius ?? self.radius,profile:profile ?? self.profile)
        s.material=material;s.carrier=carrier;s.opacity=Float(opacity)
        if let control=owner as? UIControl,!control.isEnabled{s.opacity*=0.46}
        if hasOpticalParent && s.profile == "button-text"{s.profile="button-text-light"}
        if hasOpticalParent && s.profile == "button-icon"{s.profile="button-icon-light"}
        if hasOpticalParent && jelly.kind == .selection {s.profile="light"}
        applyMotion(to:&s,animated:animated);return s
    }
}

@MainActor
private final class PrismDisplayLinkTarget:NSObject {
    weak var scene:PrismSceneView?
    init(_ scene:PrismSceneView){self.scene=scene}
    @objc func fire(_ link:CADisplayLink){scene?.tick()}
}

@MainActor
public final class PrismSceneView:UIView {
    public let contentView=PrismLayoutView()
    private let metalView:MTKView
    private let renderer:PrismRenderer
    private var displayLink:CADisplayLink?
    private lazy var displayTarget=PrismDisplayLinkTarget(self)
    private var activationObserver:NSObjectProtocol?
    private var active:[ObjectIdentifier:PrismControlSupport]=[:]
    private var lastTime:CFTimeInterval=0
    private var queued=false
    private var errorLabel:UILabel?
    public var onRenderError:((Error)->Void)?
    /// Opt-in transparent overlay for native camera/map hosts. Only optical controls are drawn.
    public var rendersBackdrop:Bool {
        get { renderer.rendersBackdrop }
        set {
            renderer.rendersBackdrop=newValue
            isOpaque=newValue;metalView.isOpaque=newValue
            backgroundColor = .clear;metalView.backgroundColor = .clear
            invalidate()
        }
    }
    public var maximumPixelRatio:CGFloat=1.7{didSet{setNeedsLayout();invalidate()}}
    public var reducedMotion=UIAccessibility.isReduceMotionEnabled{didSet{if reducedMotion{stopMotion()};invalidate()}}
    public var background:PrismBackground{get{renderer.background}set{renderer.background=newValue;overrideUserInterfaceStyle=newValue.isDark ? .dark : .light;invalidate()}}
    public var material:PrismMaterial{get{renderer.material}set{renderer.material=newValue;invalidate()}}
    public var rendererDescription:String{"Metal · \(renderer.rendererName)"}
    public var renderError:Error?{renderer.lastError}
    public var renderingStats:[String:Any]{
        var stats=renderer.performanceStats;stats["animationTimerActive"]=displayLink != nil;return stats
    }
    public init(frame:CGRect = .zero,background:PrismBackground = .paper)throws{
        guard let device=MTLCreateSystemDefaultDevice()else{throw PrismGlassError.unsupported("No Metal device")}
        renderer=try PrismRenderer(device:device);metalView=MTKView(frame:frame,device:device)
        super.init(frame:frame);renderer.background=background
        metalView.colorPixelFormat = .bgra8Unorm;metalView.framebufferOnly=true;metalView.autoResizeDrawable=false
        metalView.isPaused=true;metalView.enableSetNeedsDisplay=true;metalView.isUserInteractionEnabled=false;metalView.delegate=renderer
        addSubview(metalView);addSubview(contentView);overrideUserInterfaceStyle=background.isDark ? .dark : .light
        renderer.provideSurfaces={ [weak self] in self?.collect() ?? [] }
        renderer.onError={ [weak self] error in self?.show(error) }
        activationObserver=NotificationCenter.default.addObserver(forName:UIApplication.didBecomeActiveNotification,object:nil,queue:.main){[weak self] _ in
            Task { @MainActor in self?.invalidate() }
        }
    }
    public required init?(coder:NSCoder){return nil}
    deinit{displayLink?.invalidate();if let activationObserver{NotificationCenter.default.removeObserver(activationObserver)}}
    public override func layoutSubviews(){super.layoutSubviews();metalView.frame=bounds;contentView.frame=bounds
        let d=min(max(0.7,maximumPixelRatio),window?.screen.scale ?? UIScreen.main.scale)
        let size=CGSize(width:max(1,ceil(bounds.width*d)),height:max(1,ceil(bounds.height*d)))
        if metalView.drawableSize != size{metalView.drawableSize=size};errorLabel?.frame=bounds.insetBy(dx:20,dy:20);invalidate()
    }
    public override func didMoveToWindow(){super.didMoveToWindow();if window == nil{stopMotion()}else{invalidate()}}
    public func setBackdrop(_ image:CGImage,dark:Bool=false){renderer.customImage=image;renderer.customDark=dark;background = .custom;overrideUserInterfaceStyle=dark ? .dark : .light}
    /// Supplies an aspect-matched thumbnail without CPU repainting, watermarks or tint overlays.
    /// This affects glass optics only; the host still owns and displays its native live preview.
    public func setOpticalBackdrop(_ image:CGImage,dark:Bool=true){renderer.usesDirectCustomImage=true;setBackdrop(image,dark:dark)}
    public func invalidate(){guard !queued else{return};queued=true;DispatchQueue.main.async{[weak self] in
        guard let self else{return};self.queued=false;guard self.window != nil,!self.isHidden else{return}
        self.metalView.setNeedsDisplay();self.resume(in:self.contentView)
    }}
    /// Call from an existing scrollViewDidScroll implementation after scrolling native content.
    public func contentDidScroll(){invalidate()}
    func wake(_ support:PrismControlSupport){guard !reducedMotion,support.isVisible else{return};active[ObjectIdentifier(support)]=support
        if displayLink == nil{lastTime=CACurrentMediaTime();let link=CADisplayLink(target:displayTarget,selector:#selector(PrismDisplayLinkTarget.fire(_:)));link.preferredFramesPerSecond=60;link.add(to:.main,forMode:.common);displayLink=link}
    }
    fileprivate func tick(){guard window != nil,!isHidden,UIApplication.shared.applicationState == .active else{stopMotion();return}
        let now=CACurrentMediaTime(),dt=now-lastTime;lastTime=now
        active=active.filter{_,s in { if !s.isVisible { s.cancelMotion();return false };return s.advance(dt,reduced:reducedMotion) }()};metalView.setNeedsDisplay()
        if active.isEmpty{displayLink?.invalidate();displayLink=nil}
    }
    private func stopMotion(){
        displayLink?.invalidate();displayLink=nil;for s in active.values{s.cancelMotion()};active.removeAll()
        func cancelAll(_ view:UIView) {
            if let optical=view as? PrismOpticalView {optical.prismSupport.cancelMotion()}
            for child in view.subviews {cancelAll(child)}
        }
        cancelAll(contentView)
    }
    private func resume(in view:UIView){guard !view.isHidden else{return};if let optical=view as? PrismOpticalView,optical.prismSupport.continuous{wake(optical.prismSupport)};for child in view.subviews{resume(in:child)}}
    private func collect()->[PrismSurface]{var result:[PrismSurface]=[];func walk(_ view:UIView){guard !view.isHidden,view.alpha>0 else{return};if let v=view as? PrismOpticalView{result.append(contentsOf:v.prismSurfaces())};for child in view.subviews{walk(child)}};walk(contentView);return result}
    private func show(_ error:Error){
        stopMotion()
        if let onRenderError {
            onRenderError(error)
            return
        }
        if errorLabel == nil{let label=UILabel();label.numberOfLines=0;label.textColor = .systemRed;label.backgroundColor = .systemBackground;addSubview(label);errorLabel=label;setNeedsLayout()}
        errorLabel?.text="液态玻璃渲染失败\n\(error.localizedDescription)"
    }
    public func opticalSnapshot()throws->CGImage{try renderer.snapshot()}
}

@MainActor
public class PrismLayoutView:UIView {
    public var onLayout:((PrismLayoutView)->Void)?
    public override func layoutSubviews(){super.layoutSubviews();onLayout?(self)}
}

@MainActor
public class PrismPanel:PrismLayoutView,PrismOpticalView {
    lazy var prismSupport=PrismControlSupport(self,profile:"panel",radius:26)
    public var cornerRadius:CGFloat=26{didSet{prismSupport.radius=cornerRadius;prismSupport.invalidate()}}
    public var isOpticalCarrier=true{didSet{prismSupport.invalidate()}}
    public var isVeil=false{didSet{prismSupport.invalidate()}}
    public var materialProfile="panel"{didSet{prismSupport.profile=materialProfile;prismSupport.invalidate()}}
    public override func layoutSubviews(){super.layoutSubviews();prismSupport.invalidate()}
    public override func didMoveToWindow(){super.didMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface]{guard var s=prismSupport.surface()else{return[]};s.captureCarrier=isOpticalCarrier;s.veil=isVeil ? 1 : 0;return[s]}
}

@MainActor
public class PrismButton:UIButton,PrismOpticalView {
    public override var isEnabled:Bool{didSet{if !isEnabled { prismSupport.cancelMotion() };prismSupport.invalidate()}}
    lazy var prismSupport=PrismControlSupport(self,profile:"button-text",radius:14)
    public var onPress:(()->Void)?
    public var cornerRadius:CGFloat=14{didSet{prismSupport.radius=cornerRadius;prismSupport.invalidate()}}
    /// Changes glass thickness without changing the native layout or hit target.
    public var volume:Float=1{didSet{prismSupport.invalidate()}}
    public var materialProfile="button-text"{didSet{prismSupport.profile=materialProfile;prismSupport.invalidate()}}
    public init(_ title:String,action:(()->Void)?=nil){super.init(frame:.zero);setTitle(title,for:.normal);setTitleColor(.label,for:.normal);setTitleColor(.tertiaryLabel,for:.disabled);titleLabel?.font = .systemFont(ofSize:14,weight:.medium);titleLabel?.lineBreakMode = .byClipping;onPress=action
        addTarget(self,action:#selector(down),for:.touchDown);addTarget(self,action:#selector(up),for:[.touchUpInside,.touchUpOutside,.touchCancel]);addTarget(self,action:#selector(fired),for:.touchUpInside)
    }
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:CGSize{CGSize(width:max(70,super.intrinsicContentSize.width+28),height:42)}
    public override func beginTracking(_ touch:UITouch,with event:UIEvent?)->Bool {
        guard isEnabled else{return false};prismSupport.begin(touch.location(in:self))
        let accepted=super.beginTracking(touch,with:event);if !accepted{prismSupport.cancelMotion()};return accepted
    }
    public override func continueTracking(_ touch:UITouch,with event:UIEvent?)->Bool {
        prismSupport.move(touch.location(in:self));return super.continueTracking(touch,with:event)
    }
    public override func cancelTracking(with event:UIEvent?) {super.cancelTracking(with:event);prismSupport.cancelMotion()}
    @objc private func down(){prismSupport.begin()}
    @objc private func up(){prismSupport.end()}
    @objc private func fired(){prismSupport.activate();onPress?()}
    public override func layoutSubviews(){
        titleLabel?.transform = .identity
        imageView?.transform = .identity
        super.layoutSubviews()
        prismSupport.reapplyContentPose()
        prismSupport.invalidate()
    }
    public override func didMoveToWindow(){super.didMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface]{
        guard var s=prismSupport.surface()else{return[]}
        s.cornerIntegration=s.profile == "button-close" ? 0 : s.profile.contains("icon") ? 0.20 : 0.28;s.shapePower=SIMD2(2,2)
        s.depthScale=volume.isFinite ? min(1.5,max(0.5,volume)) : 1
        return[s]
    }
}

@MainActor
public final class PrismSwitch:UIControl,PrismOpticalView {
    public override var isEnabled:Bool{didSet{if !isEnabled { prismSupport.cancelMotion() };prismSupport.invalidate()}}
    lazy var prismSupport=PrismControlSupport(self,profile:"control",radius:15,kind:.toggle)
    public var onChange:((Bool)->Void)?
    public var isOn:Bool=false{didSet{prismSupport.setPosition(isOn ? 1 : 0);accessibilityValue=isOn ? "On" : "Off"}}
    public init(on:Bool=false,label:String="Switch"){super.init(frame:.zero);isAccessibilityElement=true;accessibilityLabel=label;accessibilityTraits = .button;isOn=on;accessibilityValue=on ? "On" : "Off";prismSupport.position.snap(to:on ? 1 : 0)}
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:CGSize{CGSize(width:56,height:32)}
    public override func beginTracking(_ touch:UITouch,with event:UIEvent?)->Bool{guard isEnabled else{return false};prismSupport.begin(touch.location(in:self));return true}
    public override func continueTracking(_ touch:UITouch,with event:UIEvent?)->Bool{prismSupport.move(touch.location(in:self));return true}
    public override func endTracking(_ touch:UITouch?,with event:UIEvent?){prismSupport.end();if let touch,bounds.contains(touch.location(in:self)){toggle()}}
    public override func cancelTracking(with event:UIEvent?){prismSupport.cancelMotion()}
    public override func accessibilityActivate()->Bool{guard isEnabled else{return false};toggle();return true}
    private func toggle(){isOn.toggle();sendActions(for:.valueChanged);onChange?(isOn)}
    public override func layoutSubviews(){super.layoutSubviews();prismSupport.invalidate()}
    public override func didMoveToWindow(){super.didMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface]{let r=CGRect(x:(bounds.width-49)/2,y:(bounds.height-29)/2,width:49,height:29);guard var track=prismSupport.surface(r,radius:r.height/2,animated:false)else{return[]}
        track.press=0;track.impulse=0;track.phase=0;track.track=1;track.substrateRect=track.rect;track.substrateShape=SIMD2(Float(r.height/2),Float(r.width*CGFloat(prismSupport.position.value)))
        let d:CGFloat=23,x=r.minX+3+CGFloat(max(-0.05,min(1.05,prismSupport.position.value)))*20
        guard var knob=prismSupport.surface(CGRect(x:x,y:r.minY+3,width:d,height:d),radius:d/2)else{return[track]}
        knob.id=prismSupport.secondaryID;knob.substrateRect=track.rect;knob.substrateShape=track.substrateShape;knob.substrateTrack=track.substrateTrack;knob.substrateFill=track.substrateFill;knob.active=Float(max(0,min(1,prismSupport.position.value)));return[track,knob]
    }
}

@MainActor
public class PrismCheckBox:UIButton,PrismOpticalView {
    public override var isEnabled:Bool{didSet{if !isEnabled { prismSupport.cancelMotion() };prismSupport.invalidate()}}
    lazy var prismSupport=PrismControlSupport(self,profile:"control",radius:6)
    public var onChange:((Bool)->Void)?
    public var isChecked:Bool{get{isSelected}set{isSelected=newValue;prismSupport.setPosition(newValue ? 1 : 0);accessibilityValue=newValue ? "Checked" : "Unchecked"}}
    public init(_ title:String,checked:Bool=false){super.init(frame:.zero);setTitle(title,for:.normal);setTitleColor(.label,for:.normal);titleLabel?.font = .systemFont(ofSize:14);contentHorizontalAlignment = .left;contentEdgeInsets=UIEdgeInsets(top:0,left:30,bottom:0,right:0);isSelected=checked;prismSupport.position.snap(to:checked ? 1 : 0);addTarget(self,action:#selector(changed),for:.touchUpInside);addTarget(self,action:#selector(choiceDown),for:.touchDown);addTarget(self,action:#selector(choiceUp),for:[.touchUpOutside,.touchCancel]);accessibilityValue=checked ? "Checked" : "Unchecked"}
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:CGSize{CGSize(width:super.intrinsicContentSize.width+30,height:36)}
    public override func beginTracking(_ touch:UITouch,with event:UIEvent?)->Bool {
        guard isEnabled else{return false};prismSupport.begin(touch.location(in:self));return super.beginTracking(touch,with:event)
    }
    public override func continueTracking(_ touch:UITouch,with event:UIEvent?)->Bool {
        prismSupport.move(touch.location(in:self));return super.continueTracking(touch,with:event)
    }
    public override func cancelTracking(with event:UIEvent?) {super.cancelTracking(with:event);prismSupport.cancelMotion()}
    @objc private func choiceDown(){prismSupport.begin()}
    @objc private func choiceUp(){prismSupport.end()}
    @objc private func changed(){isChecked.toggle();prismSupport.end();sendActions(for:.valueChanged);onChange?(isChecked)}
    public override func draw(_ rect:CGRect){super.draw(rect);if isChecked{let y=(bounds.height-20)/2;let p=UIBezierPath();p.move(to:CGPoint(x:5,y:y+10));p.addLine(to:CGPoint(x:9,y:y+14));p.addLine(to:CGPoint(x:16,y:y+6));p.lineWidth=1.8;p.lineCapStyle = .round;p.lineJoinStyle = .round;UIColor.label.setStroke();p.stroke()}}
    public override func layoutSubviews(){super.layoutSubviews();prismSupport.invalidate()}
    public override func didMoveToWindow(){super.didMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface]{guard var s=prismSupport.surface(CGRect(x:0,y:(bounds.height-20)/2,width:20,height:20))else{return[]};s.shapePower=SIMD2(2.6,2.6);s.compactEdge=1;s.active=Float(max(0,min(1,prismSupport.position.value)));if s.carrier != nil{s.profile="interior-choice"};return[s]}
}

@MainActor
private func prismTransparentImage(size:CGSize = CGSize(width:2,height:2))->UIImage{UIGraphicsImageRenderer(size:size).image{_ in}}

@MainActor
public final class PrismSlider:UISlider,PrismOpticalView {
    public override var value:Float{didSet{prismSupport.invalidate()}}
    public override var isEnabled:Bool{didSet{if !isEnabled { prismSupport.cancelMotion() };prismSupport.invalidate()}}
    lazy var prismSupport=PrismControlSupport(self,profile:"control",radius:13)
    public var onChange:((Double)->Void)?
    public init(value:Double=50,min:Double=0,max:Double=100,label:String="Slider"){super.init(frame:.zero);minimumValue=Float(min);maximumValue=Float(max);self.value=Float(value);accessibilityLabel=label
        setMinimumTrackImage(prismTransparentImage(),for:.normal);setMaximumTrackImage(prismTransparentImage(),for:.normal)
        for state:UIControl.State in [.normal,.highlighted,.disabled]{setThumbImage(prismTransparentImage(size:CGSize(width:28,height:28)),for:state)}
        addTarget(self,action:#selector(changed),for:.valueChanged);addTarget(self,action:#selector(down),for:.touchDown);addTarget(self,action:#selector(up),for:[.touchUpInside,.touchUpOutside,.touchCancel])
    }
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:CGSize{CGSize(width:240,height:40)}
    @objc private func changed(){prismSupport.invalidate();onChange?(Double(value))}
    public override func beginTracking(_ touch:UITouch,with event:UIEvent?)->Bool {
        guard isEnabled else{return false};prismSupport.begin(touch.location(in:self))
        let accepted=super.beginTracking(touch,with:event);if !accepted{prismSupport.cancelMotion()};return accepted
    }
    public override func continueTracking(_ touch:UITouch,with event:UIEvent?)->Bool {
        prismSupport.move(touch.location(in:self));return super.continueTracking(touch,with:event)
    }
    public override func cancelTracking(with event:UIEvent?) {super.cancelTracking(with:event);prismSupport.cancelMotion()}
    @objc private func down(){prismSupport.begin()}
    @objc private func up(){prismSupport.end()}
    public override func setValue(_ value:Float,animated:Bool){super.setValue(value,animated:animated);prismSupport.invalidate()}
    public override func layoutSubviews(){super.layoutSubviews();prismSupport.invalidate()}
    public override func didMoveToWindow(){super.didMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface]{let nativeTrack=trackRect(forBounds:bounds),thumb=thumbRect(forBounds:bounds,trackRect:nativeTrack,value:value)
        let rail=CGRect(x:nativeTrack.minX,y:bounds.midY-2.5,width:nativeTrack.width,height:5)
        guard var track=prismSupport.surface(rail,radius:2.5,animated:false)else{return[]};track.press=0;track.impulse=0;track.phase=0;track.track=1;track.substrateRect=track.rect;track.substrateShape=SIMD2(2.5,Float(thumb.midX-rail.minX))
        guard var knob=prismSupport.surface(CGRect(x:thumb.midX-13,y:bounds.midY-13,width:26,height:26),radius:13)else{return[track]}
        knob.id=prismSupport.secondaryID;knob.substrateRect=track.rect;knob.substrateShape=track.substrateShape;knob.substrateTrack=track.substrateTrack;knob.substrateFill=track.substrateFill;return[track,knob]
    }
}

@MainActor
public final class PrismSegmentedControl:UISegmentedControl,PrismOpticalView {
    public override var isEnabled:Bool{didSet{if !isEnabled { prismSupport.cancelMotion() };prismSupport.invalidate()}}
    public override var selectedSegmentIndex: Int {
        didSet {
            if selectedSegmentIndex != oldValue {
                prismSupport.setPosition(Double(max(0, selectedSegmentIndex)), animated: oldValue >= 0)
            }
        }
    }
    lazy var prismSupport=PrismControlSupport(self,profile:"action",radius:17,kind:.selection)
    public var onChange:((Int)->Void)?
    public init(_ labels:[String],selected:Int=0){super.init(items:labels);selectedSegmentIndex=labels.isEmpty ? UISegmentedControl.noSegment : min(labels.count-1,max(0,selected))
        let clear=prismTransparentImage();setBackgroundImage(clear,for:.normal,barMetrics:.default);setBackgroundImage(clear,for:.selected,barMetrics:.default);setBackgroundImage(clear,for:.highlighted,barMetrics:.default)
        setDividerImage(clear,forLeftSegmentState:.normal,rightSegmentState:.normal,barMetrics:.default)
        setTitleTextAttributes([.foregroundColor:UIColor.label,.font:UIFont.systemFont(ofSize:14)],for:.normal)
        setTitleTextAttributes([.foregroundColor:UIColor.label],for:.selected)
        selectedSegmentTintColor = .clear;addTarget(self,action:#selector(changed),for:.valueChanged);prismSupport.position.snap(to:Double(max(0,selectedSegmentIndex)))
    }
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:CGSize{CGSize(width:CGFloat(numberOfSegments)*80,height:40)}
    public override func beginTracking(_ touch:UITouch,with event:UIEvent?)->Bool {
        guard isEnabled else{return false};prismSupport.begin(touch.location(in:self));return super.beginTracking(touch,with:event)
    }
    public override func continueTracking(_ touch:UITouch,with event:UIEvent?)->Bool {
        prismSupport.move(touch.location(in:self));return super.continueTracking(touch,with:event)
    }
    public override func endTracking(_ touch:UITouch?,with event:UIEvent?) {
        super.endTracking(touch,with:event);prismSupport.end()
    }
    public override func cancelTracking(with event:UIEvent?) {super.cancelTracking(with:event);prismSupport.cancelMotion()}
    @objc private func changed(){prismSupport.setPosition(Double(selectedSegmentIndex));prismSupport.end();onChange?(selectedSegmentIndex)}
    public func select(_ index:Int){guard (0..<numberOfSegments).contains(index)else{return};selectedSegmentIndex=index}
    public override func layoutSubviews(){super.layoutSubviews();prismSupport.invalidate()}
    public override func didMoveToWindow(){super.didMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface]{guard numberOfSegments>0,var track=prismSupport.surface(animated:false)else{return[]};track.press=0;track.impulse=0;track.phase=0;track.track=1;track.substrateRect=track.rect;track.substrateShape=SIMD2(17,0)
        guard (0..<numberOfSegments).contains(selectedSegmentIndex) else { return [track] }
        let width = bounds.width / CGFloat(numberOfSegments)
        let position = max(0, min(Double(numberOfSegments - 1), prismSupport.position.value))
        guard width > 6, bounds.height > 6,
              var lens = prismSupport.surface(CGRect(x: CGFloat(position) * width + 3, y: 3, width: width - 6, height: bounds.height - 6), radius: 15) else { return [track] }
        lens.id = prismSupport.secondaryID
        lens.cornerIntegration = 0.28
        return [track, lens]
    }
}

@MainActor
public class PrismTextField:UITextField,PrismOpticalView {
    public override var isEnabled:Bool{didSet{if !isEnabled { prismSupport.cancelMotion() };prismSupport.invalidate()}}
    lazy var prismSupport=PrismControlSupport(self,profile:"field",radius:12)
    public var onChange:((String)->Void)?
    public init(placeholder:String="",value:String=""){super.init(frame:.zero);self.placeholder=placeholder;text=value;borderStyle = .none;backgroundColor = .clear;textColor = .label;font = .systemFont(ofSize:14);accessibilityLabel=placeholder;addTarget(self,action:#selector(changed),for:.editingChanged);addTarget(self,action:#selector(focused),for:.editingDidBegin)}
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:CGSize{CGSize(width:240,height:42)}
    public override func textRect(forBounds bounds:CGRect)->CGRect{bounds.insetBy(dx:12,dy:8)}
    public override func editingRect(forBounds bounds:CGRect)->CGRect{bounds.insetBy(dx:12,dy:8)}
    public override func placeholderRect(forBounds bounds:CGRect)->CGRect{bounds.insetBy(dx:12,dy:8)}
    @objc private func changed(){onChange?(text ?? "")}
    @objc private func focused(){prismSupport.begin();prismSupport.end()}
    public override func layoutSubviews(){super.layoutSubviews();prismSupport.invalidate()}
    public override func didMoveToWindow(){super.didMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface]{prismSupport.surface().map{[$0]} ?? []}
}

@MainActor
public final class PrismSecureField:PrismTextField {
    public init(placeholder:String="Password"){super.init(placeholder:placeholder);isSecureTextEntry=true;textContentType = .password}
    public required init?(coder:NSCoder){return nil}
}

@MainActor
public final class PrismTextArea:UITextView,PrismOpticalView,UITextViewDelegate {
    lazy var prismSupport=PrismControlSupport(self,profile:"field",radius:15)
    public var onChange:((String)->Void)?
    public init(text:String=""){super.init(frame:.zero,textContainer:nil);self.text=text;backgroundColor = .clear;textColor = .label;font = .systemFont(ofSize:14);textContainerInset=UIEdgeInsets(top:10,left:12,bottom:10,right:12);delegate=self}
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:CGSize{CGSize(width:300,height:110)}
    public func textViewDidChange(_ textView:UITextView){onChange?(text ?? "")}
    public override func layoutSubviews(){super.layoutSubviews();prismSupport.invalidate()}
    public override func didMoveToWindow(){super.didMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface]{prismSupport.surface().map{[$0]} ?? []}
}

@MainActor
public final class PrismComboBox:PrismButton {
    public var onChange:((Int,String)->Void)?
    public private(set) var selectedIndex:Int
    public init(_ items:[String],selected:Int=0){selectedIndex=items.isEmpty ? -1 : min(items.count-1,max(0,selected));super.init(selectedIndex<0 ? "" : items[selectedIndex]);materialProfile="field";cornerRadius=14
        menu=UIMenu(children:items.enumerated().map{index,title in UIAction(title:title){[weak self] _ in self?.selectedIndex=index;self?.setTitle(title,for:.normal);self?.onChange?(index,title)}});showsMenuAsPrimaryAction=true
    }
    public required init?(coder:NSCoder){return nil}
}

@MainActor
public final class PrismProgress:UIProgressView,PrismOpticalView {
    lazy var prismSupport=PrismControlSupport(self,profile:"progress",radius:7)
    public private(set) var isIndeterminate=false
    public init(value:Double=0){super.init(frame:.zero);progressTintColor = .clear;trackTintColor = .clear;progress=Float(value/100);prismSupport.position.snap(to:value/100)}
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:CGSize{CGSize(width:260,height:14)}
    public func setValue(_ value:Double,animated:Bool=true){if isIndeterminate{prismSupport.continuousPhase=0};isIndeterminate=false;prismSupport.continuous=false;progress=Float(min(100,max(0,value))/100);prismSupport.setPosition(Double(progress),animated:animated)}
    public func setIndeterminate(_ value:Bool){if isIndeterminate != value{prismSupport.continuousPhase=0};isIndeterminate=value;prismSupport.continuous=value;if value{prismSupport.scene?.wake(prismSupport)};prismSupport.invalidate()}
    public override func layoutSubviews(){super.layoutSubviews();prismSupport.invalidate()}
    public override func didMoveToWindow(){super.didMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface]{guard var fill=prismSupport.surface(radius:bounds.height/2) else{return[]}
        let reduced=prismSupport.scene?.reducedMotion ?? false
        let state=PrismMotion.progress(isIndeterminate ? -1 : max(0,min(1,prismSupport.position.value)),seconds:prismSupport.continuousPhase,velocity:prismSupport.position.velocity,reduced:reduced)
        fill.progress=SIMD4(1,Float(state.0),Float(state.1),fill.carrier == nil ? 0 : 1)
        fill.progressMotion=SIMD2(Float(state.2),Float(state.3));return[fill]
    }
}

@MainActor
public final class PrismSpinner:UIView,PrismOpticalView {
    lazy var prismSupport=PrismControlSupport(self,profile:"control",radius:20)
    public private(set) var isRunning:Bool
    public init(running:Bool=true,label:String="Loading"){isRunning=running;super.init(frame:.zero);backgroundColor = .clear;isAccessibilityElement=true;accessibilityLabel=label;accessibilityTraits = .updatesFrequently;prismSupport.continuous=running}
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:CGSize{CGSize(width:40,height:40)}
    public func startAnimation(_ sender:Any?=nil){isRunning=true;prismSupport.continuous=true;prismSupport.scene?.wake(prismSupport);prismSupport.invalidate()}
    public func stopAnimation(_ sender:Any?=nil){isRunning=false;prismSupport.continuous=false;prismSupport.invalidate()}
    public override func layoutSubviews(){super.layoutSubviews();prismSupport.invalidate()}
    public override func didMoveToWindow(){super.didMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface]{guard var s=prismSupport.surface()else{return[]};let t=prismSupport.continuousPhase;let state=PrismMotion.spinner(t,reduced:prismSupport.scene?.reducedMotion ?? false)
        s.spinner=SIMD3(1,Float(state.0),s.carrier == nil ? 0 : 1)
        s.spinnerMorph=SIMD3(Float(state.1),Float(state.2),Float(state.3));return[s]}
}
#endif

import Foundation

/// Shared exact damped spring. Control target changes are native events.
public struct PrismSpring: Sendable {
    public private(set) var value: Double
    public private(set) var velocity: Double = 0
    public var target: Double
    public var stiffness: Double
    public var damping: Double
    public init(_ value: Double = 0, stiffness: Double = 300, damping: Double = 26) {
        self.value = value; target = value; self.stiffness = stiffness; self.damping = damping
    }
    public var isResting: Bool { abs(value-target) < 0.001 && abs(velocity) < 0.01 }
    public mutating func snap(to value: Double) { self.value=value; target=value; velocity=0 }
    public mutating func kick(_ impulse: Double) { if impulse.isFinite { velocity += impulse } }
    @discardableResult public mutating func advance(by elapsed: TimeInterval) -> Bool {
        guard elapsed.isFinite, elapsed >= 0, value.isFinite, target.isFinite, velocity.isFinite,
              stiffness.isFinite, damping.isFinite, stiffness > 0, damping >= 0 else { return false }
        let t=min(0.06,elapsed),x=value-target,a=damping*0.5,d=stiffness-a*a
        let y:Double,v:Double
        if d > 1e-9 {
            let w=sqrt(d),c=cos(w*t),q=sin(w*t)/w,e=exp(-a*t)
            y=e*(x*c+(velocity+a*x)*q);v=e*(velocity*c-(a*velocity+stiffness*x)*q)
        } else if d < -1e-9 {
            let w=sqrt(-d),r1 = -stiffness/(a+w),r2 = -a-w,b=(velocity-r1*x)/(r2-r1),k=x-b
            let e1=exp(r1*t),e2=exp(r2*t);y=k*e1+b*e2;v=r1*k*e1+r2*b*e2
        } else {
            let e=exp(-a*t),q=velocity+a*x;y=e*(x+q*t);v=e*(velocity-a*q*t)
        }
        value=target+y;velocity=v
        if isResting { value=target;velocity=0;return false };return true
    }
}

/// Geometry of the same moving liquid arc and meniscus on every backend.
public enum PrismMotion {
    public static let cycle = 1.9
    public static let tapFloor = 0.16
    public static func wrap(_ seconds:Double,period:Double)->Double {
        guard seconds.isFinite,period.isFinite,period>0 else{return 0}
        let r=seconds.truncatingRemainder(dividingBy:period)
        return r<0 ? r+period : (r==0 ? 0 : r)
    }
    public static func spinner(_ seconds:Double,reduced:Bool=false)->(Double,Double,Double,Double) {
        if reduced { return (-1.12,3.8,1,0) }
        let p=wrap(wrap(seconds,period:cycle)*2*Double.pi/cycle+Double.pi*0.19,period:2*Double.pi)
        let sweep=2.86+1.96*sin(p)
        return (p-sweep*0.5,sweep,max(0.90,min(1.07,pow(2.86/sweep,0.10))),cos(p))
    }
    public static func progress(_ value:Double,seconds:Double,velocity:Double=0,reduced:Bool=false)->(Double,Double,Double,Double) {
        if value >= 0 { return (0,max(0,min(1,value)),reduced ? 0 : velocity,wrap(seconds,period:1.1)/1.1) }
        let t=reduced ? 0.5 : wrap(wrap(seconds,period:cycle)/cycle+0.16,period:1)
        let length=0.14+0.28*pow(sin(Double.pi*t),2),centre = -0.08+1.16*t
        return (centre-length*0.5,centre+length*0.5,reduced ? 0 : (1.16+0.14*Double.pi*sin(2*Double.pi*t))/cycle,t)
    }
}
public extension PrismSpring {
    mutating func releasePress() {
        if target>0 && value<PrismMotion.tapFloor { value=PrismMotion.tapFloor;velocity=0 }
        target=0
    }
    @discardableResult mutating func advanceProgress(by elapsed:Double)->Bool {
        let d=target-value,sign=d<0 ? -1.0 : 1.0
        velocity=sign*max(0,min(14*abs(d),velocity*sign));stiffness=196;damping=28
        return advance(by:elapsed)
    }
}


/// The independent state variables of the reference HTML liquid interaction.
/// This deliberately preserves its substepped semi-implicit integration: the
/// generic exact spring above remains available for monotone progress values.
public struct PrismJellyScalar: Sendable {
    public var value: Double = 0
    public var target: Double = 0
    public var velocity: Double = 0
    mutating func step(_ dt: Double, stiffness: Double, damping: Double) {
        velocity += (-stiffness*(value-target)-damping*velocity)*dt
        value += velocity*dt
    }
    mutating func snap() { value=target;velocity=0 }
    func resting(spatial: Bool=false)->Bool {
        abs(velocity)<(spatial ? 0.35 : 0.013) && abs(value-target)<(spatial ? 0.035 : 0.0007)
    }
}

public struct PrismJellyMotion: Sendable {
    public enum Kind: Sendable, Equatable { case button, toggle, selection }
    public var kind: Kind = .button
    public var elasticity: Double = 1.05
    public private(set) var squeeze=PrismJellyScalar(),lift=PrismJellyScalar()
    public private(set) var mx=PrismJellyScalar(),my=PrismJellyScalar()
    public private(set) var press=PrismJellyScalar(),wave=PrismJellyScalar()
    public private(set) var flowX=PrismJellyScalar(),flowY=PrismJellyScalar()
    public private(set) var reflectionX=PrismJellyScalar(),reflectionY=PrismJellyScalar()
    public private(set) var phase: Double = 0
    public private(set) var elapsed: Double = 0
    public private(set) var pointX: Double = 0.5, pointY: Double = 0.5
    public private(set) var isHeld=false,isActive=false
    private var inputAge: Double = 10
    private var amplitude: Double = 1.05
    private var surfaceOnly=false
    public init(kind: Kind = .button) {self.kind=kind}
    public var scaleX:Double {surfaceOnly ? 1 : 1+squeeze.value}
    public var scaleY:Double {surfaceOnly ? 1 : 1/(1+squeeze.value*0.96)}
    public var offsetX:Double {surfaceOnly ? 0 : mx.value}
    public var offsetY:Double {surfaceOnly ? 0 : lift.value+my.value}
    public var stretch:Double {min(1,max(0,abs(squeeze.value)*5))}
    public mutating func begin(pointX:Double=0.5,pointY:Double=0.5,
                               nested:Bool=false,surfaceOnly:Bool=false,field:Bool=false) {
        if isHeld {return}
        self.pointX=max(0.03,min(0.97,pointX));self.pointY=max(0.03,min(0.97,pointY))
        self.surfaceOnly=surfaceOnly || kind != .button
        amplitude=elasticity*(field ? 0.28 : nested ? 0.32 : 1)
        isHeld=true;isActive=true;phase=0;elapsed=0;inputAge=0
        press.target=kind == .toggle ? 0.80 : 0.92
        wave.value=(kind == .toggle ? 0.28 : 0.55)*amplitude
        if kind != .toggle {wave.velocity=0};wave.target=0
        if kind == .toggle {clearSwitchAuxiliaryChannels()}
        squeeze.target=self.surfaceOnly ? 0 : 0.068*amplitude
        lift.target=self.surfaceOnly ? 0 : -1.8*amplitude
        mx.target=self.surfaceOnly ? 0 : (self.pointX-0.5)*2.2*amplitude
        my.target=self.surfaceOnly ? 0 : (self.pointY-0.5)*1.4*amplitude
    }
    /// A release is injected once, even if both the action and tracking end fire.
    @discardableResult public mutating func release()->Bool {
        guard isHeld else{return false}
        isHeld=false;isActive=true;phase=0;elapsed=0
        squeeze.target=0;lift.target=0;mx.target=0;my.target=0
        press.target=0;flowX.target=0;flowY.target=0
        if kind == .toggle {
            wave.value=0.86*elasticity;press.value=max(0.42,press.value)
            // animateSwitch preserves existing wave momentum and has no
            // button squeeze/lift channels.
            clearSwitchAuxiliaryChannels()
        } else {
            wave.value=0.92*amplitude;wave.velocity = -3.4*amplitude
            squeeze.velocity = -0.62*amplitude;lift.velocity=3*amplitude
        }
        wave.target=0
        return true
    }
    private mutating func clearSwitchAuxiliaryChannels() {
        squeeze=PrismJellyScalar();lift=PrismJellyScalar();mx=PrismJellyScalar();my=PrismJellyScalar()
        flowX=PrismJellyScalar();flowY=PrismJellyScalar()
    }
    public mutating func pulseSelection() {
        phase=0;elapsed=0;isActive=true
        if kind == .toggle {
            wave.value=0.86*elasticity;press.value=max(0.42,press.value);press.target=isHeld ? 0.80 : 0
        } else {wave.value=0.82*elasticity;wave.velocity = -1.4}
        wave.target=0
    }
    public mutating func move(pointX:Double,pointY:Double,velocityX:Double=0,velocityY:Double=0) {
        guard isHeld else{return}
        self.pointX=max(0.03,min(0.97,pointX));self.pointY=max(0.03,min(0.97,pointY))
        if kind != .toggle {flowX.target=max(-2,min(2,velocityX));flowY.target=max(-2,min(2,velocityY))}
        if !surfaceOnly {mx.target=(self.pointX-0.5)*4*amplitude;my.target=(self.pointY-0.5)*2.4*amplitude}
        inputAge=0;elapsed=0;isActive=true
    }
    public mutating func cancel() {
        let savedKind=kind,savedElasticity=elasticity
        self=PrismJellyMotion(kind:savedKind);elasticity=savedElasticity
    }
    @discardableResult public mutating func advance(by elapsed:Double,externalPositionVelocity:Double=0,reflectionPixels:Double=850)->Bool {
        guard isActive,elapsed.isFinite,elapsed>0 else{return isActive}
        let dt=min(0.032,max(0.001,elapsed)),steps=max(1,Int(ceil(dt/0.012))),h=dt/Double(steps)
        phase += dt;self.elapsed += dt;inputAge += dt
        let stiffness:Double=kind == .toggle ? 410 : kind == .selection ? 315 : 395
        let damping:Double=(kind == .toggle ? 24 : kind == .selection ? 18 : 15.5)+max(0,1-elasticity)*10
        for _ in 0..<steps {
            squeeze.step(h,stiffness:stiffness,damping:damping);lift.step(h,stiffness:stiffness,damping:damping)
            mx.step(h,stiffness:stiffness,damping:damping);my.step(h,stiffness:stiffness,damping:damping)
            press.step(h,stiffness:stiffness,damping:damping);wave.step(h,stiffness:stiffness,damping:damping)
            flowX.step(h,stiffness:stiffness,damping:damping);flowY.step(h,stiffness:stiffness,damping:damping)
        }
        let p=max(0,min(1,press.value)),w=wave.value
        let pointerMotion=exp(-max(0,inputAge-0.025)*12)
        let pixels=max(1,reflectionPixels)
        let travel=externalPositionVelocity.isFinite ? externalPositionVelocity : 0
        let dx=flowX.value*pointerMotion+(mx.velocity+travel)/pixels
        let dy=flowY.value*pointerMotion+(my.velocity+lift.velocity)/pixels
        reflectionX.target=max(-0.85,min(0.85,-(pointY-0.5)*2*(p*0.5+w*0.13)-dy*0.22))
        reflectionY.target=max(-0.85,min(0.85,(pointX-0.5)*2*(p*0.5+w*0.13)+dx*0.22))
        for _ in 0..<steps {reflectionX.step(h,stiffness:240,damping:17.5);reflectionY.step(h,stiffness:240,damping:17.5)}
        let reflected=abs(reflectionX.velocity)<0.008 && abs(reflectionY.velocity)<0.008 && abs(reflectionX.value-reflectionX.target)<0.0005 && abs(reflectionY.value-reflectionY.target)<0.0005
        let settled=squeeze.resting() && lift.resting(spatial:true) && mx.resting(spatial:true) && my.resting(spatial:true) && press.resting() && wave.resting() && flowX.resting() && flowY.resting() && reflected
        if settled || self.elapsed>1.7 {
            squeeze.snap();lift.snap();mx.snap();my.snap();press.snap();wave.snap();flowX.snap();flowY.snap()
            reflectionX.snap();reflectionY.snap();isActive=false
        }
        return isActive
    }
}

public extension PrismSpring {
    /// Reference UI integration for moving switch/selection lenses only.
    @discardableResult mutating func advanceReference(by elapsed:Double,stiffness:Double,damping:Double)->Bool {
        guard elapsed.isFinite,elapsed>=0 else{return false}
        if elapsed == 0 {return !isResting}
        let dt=min(0.032,max(0.001,elapsed)),steps=max(1,Int(ceil(dt/0.012))),h=dt/Double(steps)
        for _ in 0..<steps {velocity += (-stiffness*(value-target)-damping*velocity)*h;value += velocity*h}
        if isResting {value=target;velocity=0;return false};return true
    }
}

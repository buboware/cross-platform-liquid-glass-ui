#if os(macOS)
import AppKit

@MainActor
private func prismText(_ text:String,in rect:NSRect,alignment:NSTextAlignment = .left,
                       color:NSColor = .labelColor,size:CGFloat=13) {
    let paragraph=NSMutableParagraphStyle();paragraph.alignment=alignment;paragraph.lineBreakMode = .byTruncatingTail
    (text as NSString).draw(in:rect,withAttributes:[.font:NSFont.systemFont(ofSize:size),.foregroundColor:color,.paragraphStyle:paragraph])
}

@MainActor
public class PrismButton:NSButton,PrismOpticalView {
    public override var isEnabled:Bool {didSet{if !isEnabled { prismSupport.cancelMotion() };prismSupport.invalidate()}}
    lazy var prismSupport=PrismControlSupport(self,profile:"button-text",radius:14)
    public var onPress:(()->Void)?
    public var cornerRadius:CGFloat=14 {didSet{prismSupport.radius=cornerRadius;prismSupport.invalidate()}}
    /// Changes glass thickness without changing the native layout or hit target.
    public var volume:Float=1 {didSet{prismSupport.invalidate()}}
    public var materialProfile:String="button-text" {didSet{prismSupport.profile=materialProfile;prismSupport.invalidate()}}
    public init(_ title:String,action:(()->Void)?=nil) {
        super.init(frame:.zero);self.title=title;onPress=action
        isBordered=false;bezelStyle = .rounded;setButtonType(.momentaryPushIn)
        font = .systemFont(ofSize:13,weight:.medium);target=self;self.action=#selector(fired)
        focusRingType = .exterior
    }
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:NSSize {NSSize(width:max(70,super.intrinsicContentSize.width+28),height:40)}
    public override func draw(_ dirtyRect:NSRect){prismSupport.drawContent {cell?.drawInterior(withFrame:bounds.insetBy(dx:10,dy:8),in:self)}}
    public override func mouseDown(with event:NSEvent) {
        guard isEnabled else{return};prismSupport.begin(convert(event.locationInWindow,from:nil))
        super.mouseDown(with:event);prismSupport.end()
    }
    @objc private func fired(){prismSupport.activate();onPress?()}
    public override func performClick(_ sender:Any?) {
        guard isEnabled else{return};prismSupport.begin();super.performClick(sender);prismSupport.end()
    }
    public override func layout(){super.layout();prismSupport.invalidate()}
    public override func viewDidMoveToWindow(){super.viewDidMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface] {
        guard var s=prismSupport.surface() else{return[]}
        s.cornerIntegration=s.profile == "button-close" ? 0 : s.profile.contains("icon") ? 0.20 : 0.28;s.shapePower=SIMD2(2,2)
        s.depthScale=volume.isFinite ? min(1.5,max(0.5,volume)) : 1
        return[s]
    }
}

@MainActor
public final class PrismSwitch:NSButton,PrismOpticalView {
    public override var state:NSControl.StateValue {didSet{prismSupport.setPosition(state == .on ? 1 : 0)}}
    public override var isEnabled:Bool {didSet{if !isEnabled { prismSupport.cancelMotion() };prismSupport.invalidate()}}
    lazy var prismSupport=PrismControlSupport(self,profile:"control",radius:15,kind:.toggle)
    public var onChange:((Bool)->Void)?
    public var isOn:Bool {get{state == .on}set{state=newValue ? .on : .off;prismSupport.setPosition(newValue ? 1 : 0)}}
    public init(on:Bool=false,label:String="Switch") {
        super.init(frame:.zero);setButtonType(.switch);isBordered=false;title=""
        state=on ? .on : .off;setAccessibilityLabel(label)
        target=self;action=#selector(changed);prismSupport.position.snap(to:on ? 1 : 0)
    }
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:NSSize {NSSize(width:56,height:32)}
    public override func draw(_ dirtyRect:NSRect){}
    public override func mouseDown(with event:NSEvent) {
        guard isEnabled else{return};prismSupport.begin(convert(event.locationInWindow,from:nil))
        super.mouseDown(with:event);prismSupport.end()
    }
    @objc private func changed(){prismSupport.setPosition(isOn ? 1 : 0);prismSupport.end();onChange?(isOn)}
    public override func layout(){super.layout();prismSupport.invalidate()}
    public override func viewDidMoveToWindow(){super.viewDidMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface] {
        let trackRect=CGRect(x:(bounds.width-49)/2,y:(bounds.height-29)/2,width:49,height:29)
        guard var track=prismSupport.surface(trackRect,radius:trackRect.height/2,animated:false) else{return[]}
        track.press=0;track.impulse=0;track.phase=0;track.track=1;track.substrateRect=track.rect
        track.substrateShape=SIMD2(Float(trackRect.height/2),Float(trackRect.width*CGFloat(prismSupport.position.value)))
        track.substrateTrack=SIMD4(0.44,0.50,0.56,0.15);track.substrateFill=SIMD4(0.45,0.52,0.59,0.27)
        let diameter:CGFloat=23
        let x=trackRect.minX+3+CGFloat(max(-0.05,min(1.05,prismSupport.position.value)))*20
        guard var knob=prismSupport.surface(CGRect(x:x,y:trackRect.minY+3,width:diameter,height:diameter),radius:diameter/2) else{return[track]}
        knob.id=prismSupport.secondaryID;knob.substrateRect=track.rect;knob.substrateShape=track.substrateShape
        knob.substrateTrack=track.substrateTrack;knob.substrateFill=track.substrateFill
        knob.active=Float(max(0,min(1,prismSupport.position.value)))
        return[track,knob]
    }
}

@MainActor
public class PrismCheckBox:NSButton,PrismOpticalView {
    public override var state:NSControl.StateValue {didSet{prismSupport.setPosition(state == .off ? 0 : 1)}}
    public override var isEnabled:Bool {didSet{if !isEnabled { prismSupport.cancelMotion() };prismSupport.invalidate()}}
    lazy var prismSupport=PrismControlSupport(self,profile:"control",radius:6)
    public var onChange:((NSControl.StateValue)->Void)?
    public var isChecked:Bool {get{state == .on}set{state=newValue ? .on : .off;prismSupport.invalidate()}}
    public init(_ title:String,checked:Bool=false) {
        super.init(frame:.zero);self.title=title;setButtonType(.switch);isBordered=false
        state=checked ? .on : .off;target=self;action=#selector(changed);font = .systemFont(ofSize:13)
    }
    public required init?(coder:NSCoder){return nil}
    public override var isFlipped:Bool{true}
    public override var intrinsicContentSize:NSSize{NSSize(width:max(70,super.intrinsicContentSize.width+12),height:32)}
    public override func draw(_ dirtyRect:NSRect) {
        let ink=isEnabled ? NSColor.labelColor : NSColor.disabledControlTextColor
        prismText(title,in:CGRect(x:30,y:(bounds.height-18)/2,width:max(0,bounds.width-30),height:20),color:ink)
        if state != .off {
            let y=(bounds.height-20)/2;let p=NSBezierPath();p.lineWidth=1.8;p.lineCapStyle = .round;p.lineJoinStyle = .round
            if state == .mixed {p.move(to:NSPoint(x:6,y:y+10));p.line(to:NSPoint(x:14,y:y+10))}
            else {p.move(to:NSPoint(x:5,y:y+10));p.line(to:NSPoint(x:9,y:y+14));p.line(to:NSPoint(x:16,y:y+6))}
            ink.setStroke();p.stroke()
        }
    }
    public override func mouseDown(with event:NSEvent){guard isEnabled else{return};prismSupport.begin(convert(event.locationInWindow,from:nil));super.mouseDown(with:event);prismSupport.end()}
    @objc private func changed(){prismSupport.end();needsDisplay=true;onChange?(state)}
    public override func layout(){super.layout();prismSupport.invalidate()}
    public override func viewDidMoveToWindow(){super.viewDidMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface] {
        guard var s=prismSupport.surface(CGRect(x:0,y:(bounds.height-20)/2,width:20,height:20)) else{return[]}
        s.shapePower=SIMD2(2.6,2.6);s.compactEdge=1;s.active=Float(max(0,min(1,prismSupport.position.value)))
        if s.carrier != nil{s.profile="interior-choice"};return[s]
    }
}

@MainActor
public final class PrismRadioButton:NSButton,PrismOpticalView {
    public override var state:NSControl.StateValue {didSet{prismSupport.setPosition(state == .off ? 0 : 1)}}
    public override var isEnabled:Bool {didSet{if !isEnabled { prismSupport.cancelMotion() };prismSupport.invalidate()}}
    lazy var prismSupport=PrismControlSupport(self,profile:"control",radius:10)
    public let group:String
    public var onSelect:(()->Void)?
    public init(_ title:String,group:String,selected:Bool=false) {
        self.group=group;super.init(frame:.zero);self.title=title;setButtonType(.radio);isBordered=false
        state=selected ? .on : .off;target=self;action=#selector(changed)
    }
    public required init?(coder:NSCoder){return nil}
    public override var isFlipped:Bool{true}
    public override var intrinsicContentSize:NSSize{NSSize(width:max(70,super.intrinsicContentSize.width+12),height:32)}
    public override func draw(_ dirtyRect:NSRect) {
        prismText(title,in:CGRect(x:30,y:(bounds.height-18)/2,width:max(0,bounds.width-30),height:20),color:isEnabled ? .labelColor : .disabledControlTextColor)
        if state == .on {NSColor.labelColor.setFill();NSBezierPath(ovalIn:CGRect(x:7,y:(bounds.height-6)/2,width:6,height:6)).fill()}
    }
    public override func mouseDown(with event:NSEvent){guard isEnabled else{return};prismSupport.begin(convert(event.locationInWindow,from:nil));super.mouseDown(with:event);prismSupport.end()}
    @objc private func changed() {
        for sibling in superview?.subviews ?? [] {
            if let radio=sibling as? PrismRadioButton,radio.group==group {radio.state=radio === self ? .on : .off;radio.prismSupport.invalidate()}
        }
        state = .on;prismSupport.end();onSelect?()
    }
    public override func layout(){super.layout();prismSupport.invalidate()}
    public override func viewDidMoveToWindow(){super.viewDidMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface] {
        guard var s=prismSupport.surface(CGRect(x:0,y:(bounds.height-20)/2,width:20,height:20)) else{return[]}
        s.active=Float(max(0,min(1,prismSupport.position.value)));if s.carrier != nil{s.profile="interior-choice"};return[s]
    }
}

@MainActor
private final class PrismSliderCell:NSSliderCell {
    override func drawBar(inside aRect:NSRect,flipped:Bool){}
    override func drawKnob(_ knobRect:NSRect){}
}

@MainActor
public final class PrismSlider:NSSlider,PrismOpticalView {
    public override var doubleValue:Double {didSet{prismSupport.invalidate()}}
    public override var isEnabled:Bool {didSet{if !isEnabled { prismSupport.cancelMotion() };prismSupport.invalidate()}}
    lazy var prismSupport=PrismControlSupport(self,profile:"control",radius:13)
    public var onChange:((Double)->Void)?
    public init(value:Double=50,min:Double=0,max:Double=100,label:String="Slider") {
        super.init(frame:.zero);cell=PrismSliderCell();minValue=min;maxValue=max;doubleValue=value
        isContinuous=true;target=self;action=#selector(changed);setAccessibilityLabel(label)
    }
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:NSSize{NSSize(width:240,height:36)}
    public override func draw(_ dirtyRect:NSRect){}
    public override func mouseDown(with event:NSEvent){guard isEnabled else{return};prismSupport.begin(convert(event.locationInWindow,from:nil));super.mouseDown(with:event);prismSupport.end()}
    @objc private func changed(){prismSupport.invalidate();onChange?(doubleValue)}
    public override func layout(){super.layout();prismSupport.invalidate()}
    public override func viewDidMoveToWindow(){super.viewDidMoveToWindow();prismSupport.invalidate()}
    public func setValue(_ value:Double){doubleValue=Swift.min(maxValue,Swift.max(minValue,value));prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface] {
        let ratio=CGFloat((doubleValue-minValue)/Swift.max(0.000001,maxValue-minValue))
        let rail=CGRect(x:12,y:(bounds.height-5)/2,width:Swift.max(1,bounds.width-24),height:5)
        guard var track=prismSupport.surface(rail,radius:2.5,animated:false) else{return[]}
        track.press=0;track.impulse=0;track.phase=0;track.track=1;track.substrateRect=track.rect
        track.substrateShape=SIMD2(2.5,Float(rail.width*ratio))
        let x=rail.minX+rail.width*ratio-13
        guard var knob=prismSupport.surface(CGRect(x:x,y:(bounds.height-26)/2,width:26,height:26),radius:13) else{return[track]}
        knob.id=prismSupport.secondaryID;knob.substrateRect=track.rect;knob.substrateShape=track.substrateShape
        knob.substrateTrack=track.substrateTrack;knob.substrateFill=track.substrateFill
        return[track,knob]
    }
}

@MainActor
public final class PrismSegmentedControl:NSSegmentedControl,PrismOpticalView {
    public override var isEnabled:Bool {didSet{if !isEnabled { prismSupport.cancelMotion() };prismSupport.invalidate()}}
    public override var selectedSegment: Int {
        didSet {
            if selectedSegment != oldValue {
                prismSupport.setPosition(Double(max(0, selectedSegment)), animated: oldValue >= 0)
            }
        }
    }
    lazy var prismSupport=PrismControlSupport(self,profile:"action",radius:17,kind:.selection)
    public var onChange:((Int)->Void)?
    public init(_ labels:[String],selected:Int=0) {
        super.init(frame:.zero);segmentCount=labels.count;trackingMode = .selectOne
        for (index,label) in labels.enumerated(){setLabel(label,forSegment:index)}
        selectedSegment=labels.isEmpty ? -1 : Swift.min(labels.count-1,Swift.max(0,selected))
        target=self;action=#selector(changed);prismSupport.position.snap(to:Double(Swift.max(0,selectedSegment)))
    }
    public required init?(coder:NSCoder){return nil}
    public override var isFlipped:Bool{true}
    public override var intrinsicContentSize:NSSize{NSSize(width:CGFloat(segmentCount)*80,height:40)}
    public override func layout(){super.layout();if segmentCount>0{for i in 0..<segmentCount{setWidth(bounds.width/CGFloat(segmentCount),forSegment:i)}};prismSupport.invalidate()}
    public override func draw(_ dirtyRect:NSRect) {
        guard segmentCount>0 else{return};let width=bounds.width/CGFloat(segmentCount)
        for i in 0..<segmentCount {prismText(label(forSegment:i) ?? "",in:CGRect(x:CGFloat(i)*width+6,y:(bounds.height-18)/2,width:width-12,height:20),alignment:.center)}
    }
    public override func mouseDown(with event:NSEvent){guard isEnabled else{return};prismSupport.begin(convert(event.locationInWindow,from:nil));super.mouseDown(with:event);prismSupport.end()}
    @objc private func changed(){prismSupport.setPosition(Double(selectedSegment));prismSupport.end();onChange?(selectedSegment)}
    public func select(_ index:Int){guard (0..<segmentCount).contains(index) else{return};selectedSegment=index}
    public override func viewDidMoveToWindow(){super.viewDidMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface] {
        guard segmentCount>0,var track=prismSupport.surface(animated:false) else{return[]}
        track.press=0;track.impulse=0;track.phase=0;track.track=1;track.substrateRect=track.rect;track.substrateShape=SIMD2(Float(prismSupport.radius),0)
        guard (0..<segmentCount).contains(selectedSegment) else { return [track] }
        let width=bounds.width/CGFloat(segmentCount)
        let position = max(0, min(Double(segmentCount - 1), prismSupport.position.value))
        guard width > 6, bounds.height > 6,
              var lens=prismSupport.surface(CGRect(x:CGFloat(position)*width+3,y:3,width:width-6,height:bounds.height-6),radius:15) else{return[track]}
        lens.id=prismSupport.secondaryID;lens.cornerIntegration=0.28;return[track,lens]
    }
}

@MainActor
private final class PrismTextCell:NSTextFieldCell {
    override func drawingRect(forBounds rect:NSRect)->NSRect {super.drawingRect(forBounds:rect).insetBy(dx:12,dy:7)}
}

@MainActor
public class PrismTextField:NSTextField,PrismOpticalView,NSTextFieldDelegate {
    public override var isEnabled:Bool {didSet{if !isEnabled { prismSupport.cancelMotion() };prismSupport.invalidate()}}
    lazy var prismSupport=PrismControlSupport(self,profile:"field",radius:12)
    public var onChange:((String)->Void)?
    public init(placeholder:String="",value:String="") {
        super.init(frame:.zero);cell=PrismTextCell();isBordered=false;drawsBackground=false;focusRingType = .none
        isEditable=true;isSelectable=true
        placeholderString=placeholder;stringValue=value;font = .systemFont(ofSize:13);textColor = .labelColor
        delegate=self;setAccessibilityLabel(placeholder)
    }
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:NSSize{NSSize(width:240,height:40)}
    public func controlTextDidChange(_ notification:Notification){onChange?(stringValue)}
    public override func becomeFirstResponder()->Bool{let accepted=super.becomeFirstResponder();if accepted{prismSupport.begin();prismSupport.end()};return accepted}
    public override func layout(){super.layout();prismSupport.invalidate()}
    public override func viewDidMoveToWindow(){super.viewDidMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface]{prismSupport.surface().map{[$0]} ?? []}
}

@MainActor
public final class PrismSecureField:NSSecureTextField,PrismOpticalView {
    public override var isEnabled:Bool {didSet{if !isEnabled { prismSupport.cancelMotion() };prismSupport.invalidate()}}
    lazy var prismSupport=PrismControlSupport(self,profile:"field",radius:12)
    public init(placeholder:String="Password") {
        super.init(frame:.zero);isBordered=false;drawsBackground=false;focusRingType = .none
        placeholderString=placeholder;font = .systemFont(ofSize:13);setAccessibilityLabel(placeholder)
    }
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:NSSize{NSSize(width:240,height:40)}
    public override func layout(){super.layout();prismSupport.invalidate()}
    public override func viewDidMoveToWindow(){super.viewDidMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface]{prismSupport.surface().map{[$0]} ?? []}
}

@MainActor
public final class PrismTextArea:NSScrollView,PrismOpticalView,NSTextViewDelegate {
    lazy var prismSupport=PrismControlSupport(self,profile:"field",radius:15)
    public let editor=NSTextView()
    public var onChange:((String)->Void)?
    public var text:String {get{editor.string}set{editor.string=newValue}}
    public init(text:String="") {
        super.init(frame:.zero);drawsBackground=false;borderType = .noBorder;hasVerticalScroller=true
        editor.drawsBackground=false;editor.isRichText=false;editor.font = .systemFont(ofSize:13)
        editor.textColor = .labelColor;editor.textContainerInset=NSSize(width:12,height:10)
        editor.isVerticallyResizable=true;editor.isHorizontallyResizable=false
        editor.autoresizingMask = [.width];editor.textContainer?.widthTracksTextView=true
        editor.string=text;editor.delegate=self;documentView=editor
    }
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:NSSize{NSSize(width:300,height:100)}
    public func textDidChange(_ notification:Notification){onChange?(editor.string)}
    public override func layout(){super.layout();prismSupport.invalidate()}
    public override func viewDidMoveToWindow(){super.viewDidMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface]{prismSupport.surface().map{[$0]} ?? []}
}

@MainActor
public final class PrismComboBox:NSPopUpButton,PrismOpticalView {
    public override var isEnabled:Bool {didSet{if !isEnabled { prismSupport.cancelMotion() };prismSupport.invalidate()}}
    lazy var prismSupport=PrismControlSupport(self,profile:"field",radius:12)
    public var onChange:((Int,String)->Void)?
    public init(_ items:[String],selected:Int=0) {
        super.init(frame:.zero,pullsDown:false);addItems(withTitles:items);isBordered=false
        if items.indices.contains(selected){selectItem(at:selected)}
        target=self;action=#selector(changed)
    }
    public required init?(coder:NSCoder){return nil}
    public override var isFlipped:Bool{true}
    public override var intrinsicContentSize:NSSize{NSSize(width:220,height:40)}
    public override func draw(_ dirtyRect:NSRect) {
        prismText(titleOfSelectedItem ?? "",in:CGRect(x:12,y:(bounds.height-18)/2,width:max(0,bounds.width-40),height:20))
        let p=NSBezierPath();p.move(to:NSPoint(x:bounds.width-24,y:bounds.midY-2));p.line(to:NSPoint(x:bounds.width-19,y:bounds.midY+3));p.line(to:NSPoint(x:bounds.width-14,y:bounds.midY-2))
        NSColor.secondaryLabelColor.setStroke();p.lineWidth=1.4;p.stroke()
    }
    public override func mouseDown(with event:NSEvent){guard isEnabled else{return};prismSupport.begin(convert(event.locationInWindow,from:nil));super.mouseDown(with:event);prismSupport.end()}
    @objc private func changed(){prismSupport.end();onChange?(indexOfSelectedItem,titleOfSelectedItem ?? "")}
    public override func layout(){super.layout();prismSupport.invalidate()}
    public override func viewDidMoveToWindow(){super.viewDidMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface]{prismSupport.surface().map{[$0]} ?? []}
}

@MainActor
public final class PrismStepper:PrismPanel {
    public var onChange:((Int)->Void)?
    public var minimum=0
    public var maximum=100
    public var step=1
    public var value:Int=0 {didSet{label.stringValue=String(value);prismSupport.invalidate()}}
    private let minus=PrismButton("−"),plus=PrismButton("+")
    private let label=NSTextField(labelWithString:"0")
    public override init(frame:NSRect) {
        super.init(frame:frame);cornerRadius=18;materialProfile="control"
        label.alignment = .center;label.font = .monospacedDigitSystemFont(ofSize:14,weight:.medium)
        addSubview(minus);addSubview(label);addSubview(plus)
        minus.onPress={ [weak self] in self?.change(-1) };plus.onPress={ [weak self] in self?.change(1) }
    }
    public convenience init(value:Int=0){self.init(frame:.zero);self.value=value;label.stringValue=String(value)}
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:NSSize{NSSize(width:150,height:40)}
    private func change(_ direction:Int){value=min(maximum,max(minimum,value+direction*step));onChange?(value)}
    public override func layout(){super.layout();minus.frame=CGRect(x:3,y:3,width:34,height:34);plus.frame=CGRect(x:bounds.width-37,y:3,width:34,height:34);label.frame=CGRect(x:40,y:11,width:bounds.width-80,height:20)}
}

@MainActor
public final class PrismProgress:NSProgressIndicator,PrismOpticalView {
    lazy var prismSupport=PrismControlSupport(self,profile:"progress",radius:7)
    private var changingIndeterminateMode = false

    public override var isIndeterminate: Bool {
        get { super.isIndeterminate }
        set {
            guard super.isIndeterminate != newValue else { return }
            // AppKit calls startAnimation/stopAnimation from its property setter.
            changingIndeterminateMode = true
            super.isIndeterminate = newValue
            changingIndeterminateMode = false
            prismSupport.continuousPhase = 0
            prismSupport.continuous = newValue
            if newValue { prismSupport.scene?.wake(prismSupport) }
            prismSupport.invalidate()
        }
    }
    public init(value:Double=0) {
        super.init(frame:.zero);style = .bar;isIndeterminate=false;minValue=0;maxValue=100;doubleValue=value
        prismSupport.position.snap(to:value/100)
    }
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:NSSize{NSSize(width:260,height:14)}
    public override func draw(_ dirtyRect:NSRect){}
    public func setValue(_ value:Double,animated:Bool=true){isIndeterminate=false;doubleValue=min(100,max(0,value));prismSupport.setPosition(doubleValue/100,animated:animated)}
    @nonobjc public func setIndeterminate(_ value: Bool) { isIndeterminate = value }
    public override func startAnimation(_ sender: Any?) {
        if !changingIndeterminateMode { isIndeterminate = true }
    }
    public override func stopAnimation(_ sender: Any?) {
        if !changingIndeterminateMode { isIndeterminate = false }
    }
    public override func layout(){super.layout();prismSupport.invalidate()}
    public override func viewDidMoveToWindow(){super.viewDidMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface] {
        guard var fill=prismSupport.surface(radius:bounds.height/2) else{return[]}
        let reduced=prismSupport.scene?.reducedMotion ?? false
        let state=PrismMotion.progress(isIndeterminate ? -1 : max(0,min(1,prismSupport.position.value)),seconds:prismSupport.continuousPhase,velocity:prismSupport.position.velocity,reduced:reduced)
        fill.progress=SIMD4(1,Float(state.0),Float(state.1),fill.carrier == nil ? 0 : 1)
        fill.progressMotion=SIMD2(Float(state.2),Float(state.3));return[fill]
    }
}

@MainActor
public final class PrismSpinner:NSProgressIndicator,PrismOpticalView {
    lazy var prismSupport=PrismControlSupport(self,profile:"control",radius:20)
    public private(set) var isRunning=false
    public init(running:Bool=true,label:String="Loading") {
        super.init(frame:.zero);style = .spinning;isIndeterminate=true;setAccessibilityLabel(label)
        isRunning=running;prismSupport.continuous=running
    }
    public required init?(coder:NSCoder){return nil}
    public override var intrinsicContentSize:NSSize{NSSize(width:40,height:40)}
    public override func draw(_ dirtyRect:NSRect){}
    public override func startAnimation(_ sender:Any?){isRunning=true;prismSupport.continuous=true;prismSupport.scene?.wake(prismSupport);prismSupport.invalidate()}
    public override func stopAnimation(_ sender:Any?){isRunning=false;prismSupport.continuous=false;prismSupport.invalidate()}
    public override func layout(){super.layout();prismSupport.invalidate()}
    public override func viewDidMoveToWindow(){super.viewDidMoveToWindow();prismSupport.invalidate()}
    func prismSurfaces()->[PrismSurface] {
        guard var s=prismSupport.surface() else{return[]};let t=prismSupport.continuousPhase
        let state=PrismMotion.spinner(t,reduced:prismSupport.scene?.reducedMotion ?? false)
        s.spinner=SIMD3(1,Float(state.0),s.carrier == nil ? 0 : 1)
        s.spinnerMorph=SIMD3(Float(state.1),Float(state.2),Float(state.3));return[s]
    }
}

/// A native AppKit sheet with optical controls. Completion is delivered once.
@MainActor
public final class PrismDialogController:NSWindowController {
    public let scene:PrismSceneView
    private var completion:((Bool)->Void)?
    public init(title:String,message:String,confirm:String="确定",cancel:String="取消") throws {
        scene=try PrismSceneView(frame:NSRect(x:0,y:0,width:460,height:230),background:.aurora)
        let panel=NSPanel(contentRect:scene.frame,styleMask:[.titled,.closable],backing:.buffered,defer:false)
        panel.title=title;panel.contentView=scene
        super.init(window:panel)
        let titleView=NSTextField(labelWithString:title);titleView.font = .systemFont(ofSize:21,weight:.semibold)
        titleView.frame=CGRect(x:28,y:24,width:404,height:30)
        let detail=NSTextField(wrappingLabelWithString:message);detail.frame=CGRect(x:28,y:65,width:404,height:75)
        let no=PrismButton(cancel){ [weak self] in self?.finish(false) }
        let yes=PrismButton(confirm){ [weak self] in self?.finish(true) }
        no.frame=CGRect(x:230,y:166,width:94,height:40);yes.frame=CGRect(x:336,y:166,width:96,height:40)
        yes.keyEquivalent="\r";no.keyEquivalent="\u{1b}"
        [titleView,detail,no,yes].forEach{scene.contentView.addSubview($0)}
        panel.delegate=self
    }
    public required init?(coder:NSCoder){return nil}
    public func present(on parent:NSWindow,completion:@escaping(Bool)->Void) {
        guard let window else{return};self.completion=completion
        parent.beginSheet(window){ [weak self] response in self?.deliver(response == .OK) }
    }
    private func finish(_ accepted:Bool) {
        guard let window else{return}
        if let parent=window.sheetParent{parent.endSheet(window,returnCode:accepted ? .OK : .cancel);window.orderOut(nil)}
        else{window.close();deliver(accepted)}
    }
    private func deliver(_ accepted:Bool){let callback=completion;completion=nil;callback?(accepted)}
}
extension PrismDialogController:NSWindowDelegate {
    public func windowShouldClose(_ sender:NSWindow)->Bool{finish(false);return false}
}
#endif

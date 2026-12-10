import XCTest
@testable import PrismGlass

final class NativeCoreTests:XCTestCase {
    func testOriginalMaterialDefaults(){
        let m=PrismMaterial()
        XCTAssertEqual(m.refraction,1.20,accuracy:0.00001)
        XCTAssertEqual(m.dispersion,0.82,accuracy:0.00001)
        XCTAssertEqual(m.roughness,0.09,accuracy:0.00001)
        XCTAssertEqual(m.depth,1.10,accuracy:0.00001)
    }
    func testUniformABIAndProfiles()throws{
        let layout=try JSONDecoder().decode(PrismUniformLayout.self,from:PrismResources.read("uniform_layout.json"))
        XCTAssertEqual(layout.stride_bytes,MemoryLayout<SIMD4<Float>>.stride)
        XCTAssertEqual(layout.byte_count,layout.uniforms.count*16)
        XCTAssertEqual(Set(layout.uniforms.map(\.slot)),Set(0..<layout.uniforms.count))
        XCTAssertEqual(Set(layout.uniforms.map(\.name)).count,layout.uniforms.count)
        let profiles=try PrismResources.profiles()
        XCTAssertEqual(profiles["button-text"]?.rear,0.4)
        XCTAssertEqual(profiles["field"]?.interior,1)
        XCTAssertEqual(profiles["interior-choice"]?.crown,0.24)
        // The full closed solver receives each original HTML material profile.
        XCTAssertEqual(profiles["button-text"]?.depth,0.94)
        XCTAssertEqual(profiles["button-text-light"]?.depth,0.80)
        XCTAssertEqual(profiles["panel"]?.depth,0.86)
        XCTAssertTrue(layout.uniforms.contains(where:{$0.name == "uOpticalShape"}))
        XCTAssertTrue(layout.uniforms.contains(where:{$0.name == "uRenderQuality"}))
    }
    func testSpringConvergesAcrossFrameRates(){
        for frequency in [15.0,30.0,60.0,120.0]{
            var spring=PrismSpring();spring.target=1
            for _ in 0..<Int(3*frequency){spring.advance(by:1/frequency)}
            XCTAssertTrue(spring.isResting,"\(frequency) Hz did not settle")
            XCTAssertEqual(spring.value,1,accuracy:0.0005)
            spring.target=0;spring.kick(-3.4)
            for _ in 0..<Int(3*frequency){spring.advance(by:1/frequency)}
            XCTAssertTrue(spring.isResting);XCTAssertEqual(spring.value,0,accuracy:0.0005)
        }
    }
    func testSuspendedFrameDoesNotExplode(){
        var long=PrismSpring(),bounded=PrismSpring();long.target=1;bounded.target=1
        long.advance(by:30);bounded.advance(by:0.1)
        XCTAssertEqual(long.value,bounded.value,accuracy:0.00000001)
        XCTAssertEqual(long.velocity,bounded.velocity,accuracy:0.00000001)
        XCTAssertTrue(long.value.isFinite)
    }
    func testProgressRetargetAndReducedMotion() {
        var progress=PrismSpring(0.8);progress.kick(6);progress.target=0.2
        for _ in 0..<240 {
            let old=progress.value
            progress.advanceProgress(by:1.0/120)
            XCTAssertGreaterThanOrEqual(progress.value,0.2-1e-10)
            XCTAssertLessThanOrEqual(progress.value,old+1e-10)
        }
        XCTAssertEqual(progress.value,0.2,accuracy:1e-10)
        let a=PrismMotion.spinner(0,reduced:true),b=PrismMotion.spinner(10,reduced:true)
        XCTAssertEqual(a.0,b.0);XCTAssertEqual(a.1,b.1);XCTAssertEqual(a.2,b.2)
    }
    func testResourceEntryPointsExist()throws{
        let source=try String(contentsOf:PrismResources.url("prism.metal"),encoding:.utf8)
        for entry in ["vertex_main(","fragment_main(","background_vertex(","background_fragment("]{XCTAssertTrue(source.contains(entry))}
        XCTAssertFalse(source.contains("texture2D("))
        XCTAssertFalse(source.contains("gl_FragColor"))
        XCTAssertGreaterThan(try PrismResources.read("garden.png").count,1000)
    }
}

#if os(macOS)
import AppKit
final class NativeAppKitTests:XCTestCase {
    @MainActor func testButtonAndSwitchUseNativeActionDispatch(){
        _=NSApplication.shared
        var clicks=0
        let button=PrismButton("Save"){clicks+=1}
        button.performClick(nil)
        XCTAssertEqual(clicks,1)
        let toggle=PrismSwitch(on:false)
        var changes:[Bool]=[];toggle.onChange={changes.append($0)}
        toggle.performClick(nil)
        XCTAssertTrue(toggle.isOn);XCTAssertEqual(changes,[true])
    }
    @MainActor func testSliderBoundsAndFormEditingProperties(){
        _=NSApplication.shared
        let slider=PrismSlider(value:50,min:10,max:80)
        slider.setValue(100);XCTAssertEqual(slider.doubleValue,80)
        slider.setValue(-20);XCTAssertEqual(slider.doubleValue,10)
        let field=PrismTextField(placeholder:"Name",value:"User")
        XCTAssertTrue(field.isEditable);XCTAssertTrue(field.isSelectable)
        XCTAssertEqual(field.stringValue,"User")
        let editor=PrismTextArea(text:"first");editor.text="second"
        XCTAssertEqual(editor.editor.string,"second")
    }
    @MainActor func testStateConfiguredBeforeMountIsAlreadyAtItsFinalPosition(){
        _=NSApplication.shared
        let toggle=PrismSwitch(on:false);toggle.isOn=true
        XCTAssertEqual(toggle.prismSupport.position.value,1)
        let segments=PrismSegmentedControl(["Day","Week","Month"]);segments.select(2)
        XCTAssertEqual(segments.prismSupport.position.value,2)
        let progress=PrismProgress();progress.setValue(73)
        XCTAssertEqual(progress.prismSupport.position.value,0.73,accuracy:0.000001)
    }

    @MainActor func testProgressModeChangesThroughAppKitAndSwiftAPI() {
        _ = NSApplication.shared
        let progress = PrismProgress(value: 25)
        let native: NSProgressIndicator = progress
        XCTAssertFalse(native.isIndeterminate)
        native.startAnimation(nil)
        XCTAssertTrue(native.isIndeterminate)
        XCTAssertTrue(progress.prismSupport.continuous)
        native.isIndeterminate = false
        XCTAssertFalse(progress.prismSupport.continuous)
        progress.setIndeterminate(true)
        progress.setValue(60, animated: false)
        XCTAssertFalse(native.isIndeterminate)
        XCTAssertEqual(progress.prismSupport.position.value, 0.6, accuracy: 1e-6)
    }

    @MainActor func testNativeSegmentPropertyUpdatesOpticalSelectionWithoutSendingAction() {
        _ = NSApplication.shared
        let control = PrismSegmentedControl(["Day", "Week", "Month"])
        let native: NSSegmentedControl = control
        var changes: [Int] = []
        control.onChange = { changes.append($0) }
        native.selectedSegment = 2
        XCTAssertEqual(control.prismSupport.position.value, 2)
        native.selectedSegment = -1
        XCTAssertEqual(control.prismSupport.position.value, 0)
        control.select(1)
        XCTAssertEqual(native.selectedSegment, 1)
        XCTAssertEqual(control.prismSupport.position.value, 1)
        XCTAssertTrue(changes.isEmpty)
    }
}
#endif


final class ReferenceJellyTests:XCTestCase {
    struct Fixture:Decodable {let cases:[Scenario]}
    struct Scenario:Decodable {let layer:String;let pressFrames:Int;let dt:Double;let point:[Double];let frames:[Frame]}
    struct Frame:Decodable {let values:[String:Double];let velocity:[String:Double];let reflection:[String:Double];let phase:Double;let active:Bool}
    func testOriginalHTMLButtonTrajectories()throws {
        let url=try XCTUnwrap(Bundle.module.url(forResource:"html_jelly",withExtension:"json",subdirectory:"Fixtures"))
        let fixture=try JSONDecoder().decode(Fixture.self,from:Data(contentsOf:url))
        for scenario in fixture.cases {
            var motion=PrismJellyMotion()
            motion.begin(pointX:scenario.point[0],pointY:scenario.point[1],nested:scenario.layer == "light",
                         surfaceOnly:scenario.layer == "field",field:scenario.layer == "field")
            for (index,frame) in scenario.frames.enumerated() {
                if index == scenario.pressFrames {motion.release()}
                motion.advance(by:scenario.dt)
                let scalars:[String:PrismJellyScalar]=["squeeze":motion.squeeze,"lift":motion.lift,"mx":motion.mx,"my":motion.my,
                    "press":motion.press,"wave":motion.wave,"flowX":motion.flowX,"flowY":motion.flowY]
                for (name,value) in scalars {
                    XCTAssertEqual(value.value,try XCTUnwrap(frame.values[name]),accuracy:1e-10,"\(scenario.layer) frame \(index) \(name)")
                    XCTAssertEqual(value.velocity,try XCTUnwrap(frame.velocity[name]),accuracy:1e-9)
                }
                XCTAssertEqual(motion.reflectionX.value,try XCTUnwrap(frame.reflection["x"]),accuracy:1e-10)
                XCTAssertEqual(motion.reflectionY.value,try XCTUnwrap(frame.reflection["y"]),accuracy:1e-10)
                XCTAssertEqual(motion.phase,frame.phase,accuracy:1e-10)
                XCTAssertEqual(motion.isActive,frame.active)
            }
        }
    }
    func testZeroElapsedDoesNotAdvanceReferenceMotion() {
        var motion=PrismJellyMotion();motion.begin()
        let wave=motion.wave.value
        XCTAssertTrue(motion.advance(by:0));XCTAssertEqual(motion.phase,0)
        XCTAssertEqual(motion.wave.value,wave);XCTAssertEqual(motion.press.value,0)
        var spring=PrismSpring();spring.target=1
        XCTAssertTrue(spring.advanceReference(by:0,stiffness:410,damping:24))
        XCTAssertEqual(spring.value,0);XCTAssertEqual(spring.velocity,0)
    }
    func testSwitchReleasePreservesMomentumAndMovingReflection() {
        var motion=PrismJellyMotion(kind:.toggle);motion.begin()
        motion.advance(by:1.0/60,externalPositionVelocity:120,reflectionPixels:140)
        let velocity=motion.wave.velocity
        XCTAssertNotEqual(motion.reflectionY.value,0)
        motion.release()
        XCTAssertEqual(motion.wave.velocity,velocity)
        XCTAssertEqual(motion.wave.value,0.86*1.05,accuracy:1e-12)
        XCTAssertGreaterThanOrEqual(motion.press.value,0.42)
        XCTAssertEqual(motion.lift.velocity,0);XCTAssertEqual(motion.squeeze.velocity,0)
    }
    func testFastReleaseIsVisibleAndIdempotent() {
        var motion=PrismJellyMotion();motion.begin();XCTAssertTrue(motion.release())
        XCTAssertEqual(motion.wave.value,0.92*1.05,accuracy:1e-12)
        XCTAssertEqual(motion.wave.velocity,-3.4*1.05,accuracy:1e-12)
        motion.advance(by:1.0/60);let wave=motion.wave
        XCTAssertFalse(motion.release());XCTAssertEqual(motion.wave.value,wave.value)
        XCTAssertNotEqual(motion.scaleX,1)
        motion.cancel();XCTAssertEqual(motion.scaleX,1);XCTAssertEqual(motion.scaleY,1);XCTAssertFalse(motion.isActive)
    }
    func testFieldOpticsMoveWithoutMovingEditorBounds() {
        var motion=PrismJellyMotion();motion.begin(surfaceOnly:true,field:true)
        for _ in 0..<12 {motion.advance(by:1.0/60)}
        motion.release();motion.advance(by:1.0/60)
        XCTAssertEqual(motion.scaleX,1);XCTAssertEqual(motion.scaleY,1)
        XCTAssertEqual(motion.offsetX,0);XCTAssertEqual(motion.offsetY,0)
        XCTAssertGreaterThan(motion.stretch,0)
    }
}

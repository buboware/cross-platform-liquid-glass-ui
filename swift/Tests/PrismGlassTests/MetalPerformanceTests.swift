#if os(macOS)
import XCTest
import AppKit
import MetalKit
import ImageIO
import UniformTypeIdentifiers
@testable import PrismGlass

/// Opt in on a Mac with a logged-in desktop: PRISM_METAL_PERF=1 swift test -c release.
/// This common fixture can also run against the immutable 2.5 source without
/// PRISM_PERFORMANCE_26, allowing the same input, render size and completion fence.
final class MetalPerformanceTests:XCTestCase {
    @MainActor private func makeView()throws->(NSWindow,MTKView,MTLDevice) {
        guard ProcessInfo.processInfo.environment["PRISM_METAL_PERF"] == "1" else {
            throw XCTSkip("Real Apple Metal performance/pixel gate is opt-in; run scripts/benchmark_apple.sh.")
        }
        _=NSApplication.shared
        let device=try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let view=MTKView(frame:CGRect(x:0,y:0,width:720,height:480),device:device)
        view.colorPixelFormat = .bgra8Unorm;view.autoResizeDrawable=false
        #if PRISM_PERFORMANCE_26
        view.framebufferOnly=true
        #else
        view.framebufferOnly=false
        #endif
        view.drawableSize=CGSize(width:1224,height:816);view.isPaused=true;view.enableSetNeedsDisplay=true
        let window=NSWindow(contentRect:view.frame,styleMask:[.titled],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;window.contentView=view;window.orderFront(nil)
        RunLoop.current.run(until:Date().addingTimeInterval(0.1))
        return (window,view,device)
    }
    @MainActor private func render(_ renderer:PrismRenderer,_ view:MTKView)throws->(Double,Double,Double?) {
        let before=renderer.frameCount,begin=ProcessInfo.processInfo.systemUptime
        view.delegate=renderer;view.draw()
        if let error=renderer.lastError{throw error}
        guard renderer.frameCount>before else{throw PrismGlassError.unsupported("No visible Metal drawable for benchmark")}
        // The same queue fence works in both releases. It is intentionally absent
        // from normal animation and keeps completed frame time separate from CPU submission.
        let fence=try XCTUnwrap(renderer.queue.makeCommandBuffer());fence.commit();fence.waitUntilCompleted()
        if let error=fence.error{throw error}
        let elapsed=(ProcessInfo.processInfo.systemUptime-begin)*1000
        #if PRISM_PERFORMANCE_26
        let stats=renderer.performanceStats
        let gpu:Double?
        if stats["gpuDurationAvailable"] as? Bool == true,
           stats["completedFrames"] as? Int == renderer.frameCount {gpu=stats["gpuMilliseconds"] as? Double}
        else {gpu=nil}
        #else
        let gpu:Double?=nil
        #endif
        return (elapsed,renderer.submitMilliseconds,gpu)
    }
    private func summary(_ values:[Double])->[String:Any] {
        let sorted=values.sorted()
        guard !sorted.isEmpty else{return ["available":false]}
        return ["available":true,"count":sorted.count,"median":sorted[sorted.count/2],
                "p95":sorted[min(sorted.count-1,Int(Double(sorted.count-1)*0.95))],
                "minimum":sorted[0],"maximum":sorted[sorted.count-1]]
    }
    private func scene(_ scenario:String)->[PrismSurface] {
        let clip=CGRect(x:0,y:0,width:720,height:480)
        if scenario == "one_button" {return [PrismSurface(rect:CGRect(x:245,y:205,width:230,height:56),clip:clip,radius:14,profile:"button-text")]}
        var panel=PrismSurface(rect:CGRect(x:23,y:23,width:674,height:434),clip:clip,radius:26,profile:"panel")
        panel.captureCarrier=true
        var result=[panel]
        for row in 0..<6 {for column in 0..<5 {
            var button=PrismSurface(rect:CGRect(x:CGFloat(42+column*130),y:CGFloat(43+row*66),width:116,height:46),clip:clip,radius:14,profile:"button-text-light")
            button.carrier=panel.id;result.append(button)
        }}
        return result
    }
    @MainActor func testRenderPerformance()throws {
        let (window,view,device)=try makeView();defer{view.delegate=nil;window.close()}
        let env=ProcessInfo.processInfo.environment
        let frames=max(12,min(1200,Int(env["PRISM_BENCH_FRAMES"] ?? "120") ?? 120))
        let warmup=24
        let output=URL(fileURLWithPath:env["PRISM_BENCH_OUTPUT"] ?? ".build/native-performance",isDirectory:true)
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        var results:[[String:Any]]=[]
        for scenario in ["one_button","nested_30_one_active","nested_parent_resize"] {
            let renderer=try PrismRenderer(device:device);renderer.background = .garden
            let resting=scene(scenario),activeIndex=scenario == "one_button" ? 0 : 1
            var current=resting,motion=PrismJellyMotion()
            renderer.provideSurfaces={current}
            var completed:[Double]=[],cpu:[Double]=[],gpu:[Double]=[]
            var raw:[[String:Any]]=[]
            for frame in 0..<(warmup+frames) {
                if frame%48 == 0{motion.begin(pointX:0.19,pointY:0.73,nested:scenario != "one_button")}
                if frame%48 == 7{motion.release()}
                motion.advance(by:1.0/60)
                current=resting
                var s=current[activeIndex]
                s.rect=CGRect(x:s.rect.midX+CGFloat(motion.offsetX)-s.rect.width*CGFloat(motion.scaleX)/2,
                              y:s.rect.midY+CGFloat(motion.offsetY)-s.rect.height*CGFloat(motion.scaleY)/2,
                              width:s.rect.width*CGFloat(motion.scaleX),height:s.rect.height*CGFloat(motion.scaleY))
                s.radius *= CGFloat(min(motion.scaleX,motion.scaleY))
                s.press=Float(motion.press.value);s.impulse=Float(motion.wave.value);s.phase=Float(motion.phase)
                s.stretch=Float(motion.stretch);s.touch=SIMD2(Float(motion.pointX),Float(motion.pointY))
                s.velocity=SIMD2(Float(motion.flowX.value),Float(motion.flowY.value))
                s.tilt=SIMD2(Float(motion.reflectionX.value),Float(motion.reflectionY.value));current[activeIndex]=s
                if scenario == "nested_parent_resize" {
                    // Alternate axis growth to exercise capacity reuse and shrinking valid bounds.
                    current[0].rect.size.width += CGFloat(sin(Double(frame)*0.13)*7)
                    current[0].rect.size.height += CGFloat(cos(Double(frame)*0.11)*7)
                }
                let measured=try autoreleasepool{try render(renderer,view)}
                if frame>=warmup {
                    completed.append(measured.0);cpu.append(measured.1);if let value=measured.2{gpu.append(value)}
                    let gpuFrame:Any,gpuValue:Any
                    if let value=measured.2 {gpuFrame=renderer.frameCount;gpuValue=value}
                    else {gpuFrame=NSNull();gpuValue=NSNull()}
                    raw.append(["inputFrame":frame,"submittedFrame":renderer.frameCount,
                        "cpuSubmitMilliseconds":measured.1,"blockingCompletedFrameMilliseconds":measured.0,
                        "gpuFrame":gpuFrame,"metalGPUMilliseconds":gpuValue])
                }
            }
            let snapshot=try renderer.snapshot()
            let png=output.appendingPathComponent(scenario+".png")
            let writer=try XCTUnwrap(CGImageDestinationCreateWithURL(png as CFURL,UTType.png.identifier as CFString,1,nil))
            CGImageDestinationAddImage(writer,snapshot,nil);XCTAssertTrue(CGImageDestinationFinalize(writer))
            var record:[String:Any]=["scenario":scenario,"frames":frames,"warmupFrames":warmup,
                "surfaceCount":resting.count,"cpuSubmitMilliseconds":summary(cpu),
                "blockingCompletedFrameMilliseconds":summary(completed),"metalGPUMilliseconds":summary(gpu),"rawFrames":raw]
            #if PRISM_PERFORMANCE_26
            record["lastFrameStats"]=renderer.performanceStats
            #else
            record["lastFrameStats"]=["frames":renderer.frameCount,"textureBytes":renderer.textureBytes]
            #endif
            results.append(record)
        }
        let report:[String:Any]=["executed":true,"variant":env["PRISM_BENCH_VARIANT"] ?? "candidate",
            "device":device.name,"os":ProcessInfo.processInfo.operatingSystemVersionString,
            "logicalSize":[720,480],"drawableSize":[1224,816],"quality":"automatic unchanged 1.7x",
            "notes":["Release build; 24 warm-up frames per case; deterministic 1/60 s input; no readback or file I/O in timing loop.",
                "Completed wall time includes drawable acquisition/presentation pacing and GPU completion, and is not a raw GPU duration.",
                "Metal GPU timestamps are reported separately only when available and associated with the same completed frame.",
                "Optical snapshots exclude native text; this fixture does not claim cross-platform equality or physical display latency."],"cases":results]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("metal-performance.json"))
    }
    #if PRISM_PERFORMANCE_26
    @MainActor func testCarrierGrowShrinkMatchesFreshRenderer()throws {
        let (window,view,device)=try makeView();defer{view.delegate=nil;window.close()}
        let reused=try PrismRenderer(device:device);reused.background = .garden
        let base=scene("nested_parent_resize")
        var current=base;reused.provideSurfaces={current}
        let cases:[(CGFloat,CGFloat)]=[(0,0),(4,-3),(-19,8),(-31,-21),(5,4),(0,0)]
        for (dw,dh) in cases {
            current=base;current[0].rect.size.width+=dw;current[0].rect.size.height+=dh
            current[1].press=0.7;current[1].impulse=0.55;current[1].phase=0.03
            _=try render(reused,view);let a=try reused.snapshot()
            let fresh=try PrismRenderer(device:device);fresh.background = .garden;fresh.provideSurfaces={current}
            _=try render(fresh,view);let b=try fresh.snapshot()
            let da=try XCTUnwrap(a.dataProvider?.data),db=try XCTUnwrap(b.dataProvider?.data)
            let pa=try XCTUnwrap(CFDataGetBytePtr(da)),pb=try XCTUnwrap(CFDataGetBytePtr(db))
            XCTAssertEqual(a.width,b.width);XCTAssertEqual(a.height,b.height)
            var maximum=0
            for y in 0..<a.height {for x in 0..<(a.width*4) {maximum=max(maximum,abs(Int(pa[y*a.bytesPerRow+x])-Int(pb[y*b.bytesPerRow+x])))}}
            XCTAssertLessThanOrEqual(maximum,1,"Carrier capacity after growth/shrink must match a fresh frame within one RGBA8 step")
        }
    }
    @MainActor func testUniformStorageCannotRecycleUntilReturned()throws {
        let (window,view,device)=try makeView();defer{view.delegate=nil;window.close()}
        let pool=PrismUniformBufferPool()
        let a=try pool.acquire(device:device,length:704),b=try pool.acquire(device:device,length:704)
        XCTAssertFalse(a === b)
        pool.recycle(a);let c=try pool.acquire(device:device,length:704)
        XCTAssertTrue(a === c);XCTAssertFalse(c === b)
        pool.recycle(b);pool.recycle(c)
        XCTAssertEqual(pool.statistics.allocations,2)
    }
    #endif
}
#endif

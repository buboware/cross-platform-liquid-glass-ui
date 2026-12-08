import XCTest
import CoreGraphics
@testable import PrismGlass

final class UniformPerformanceTests:XCTestCase {
    /// Kept as a test oracle from the immutable 2.5 renderer. This is deliberately
    /// independent of the typed-slot encoder so a missing/incorrect slot is caught.
    private func legacy(_ surface:PrismSurface,material:PrismMaterial,size:CGSize,paper:Bool,dark:Bool,
                        profile:PrismProfile,layout:PrismUniformLayout,carrier:PrismCarrierRegion?)->[SIMD4<Float>] {
        let indices=Dictionary(uniqueKeysWithValues:layout.uniforms.map{($0.name,$0.slot)})
        var defaults=Array(repeating:SIMD4<Float>(repeating:0),count:layout.byte_count/16)
        for entry in layout.uniforms {for (component,value) in entry.defaultValue.enumerated(){defaults[entry.slot][component]=value}}
        var uniform=defaults
        func set(_ name: String,_ value: SIMD4<Float>) { if let index=indices[name] { uniform[index]=value } }
        func scalar(_ name:String,_ value:Float) { set(name,SIMD4(value,0,0,0)) }
        func pair(_ name:String,_ value:SIMD2<Float>) { set(name,SIMD4(value.x,value.y,0,0)) }
        func triple(_ name:String,_ value:SIMD3<Float>) { set(name,SIMD4(value.x,value.y,value.z,0)) }
        pair("uViewport",SIMD2(Float(size.width),Float(size.height)))
        set("uRect",surface.rect.prismVector)
        scalar("uRadius",Float(surface.radius)); scalar("uPadding",12)
        scalar("uPatchPass",0); scalar("uMaterial",surface.material)
        triple("uTint",surface.tint)
        scalar("uDepth",material.depth*profile.depth*surface.depthScale); scalar("uRearRatio",profile.rear)
        set("uOpticalShape",profile.opticalShape)
        scalar("uRenderQuality",Float(material.quality.rawValue))
        scalar("uRefraction",material.refraction); scalar("uDispersion",material.dispersion)
        scalar("uRoughness",material.roughness)
        triple("uSurfaceFinish",SIMD3(profile.reflection,profile.scattering,surface.compactEdge))
        triple("uIdentityFinish",SIMD3(profile.identity,profile.tint,profile.crown))
        scalar("uThinSurface",profile.thin)
        scalar("uInteriorSurface",(profile.interior > 0 || profile.thin > 0 || surface.spinner.x > 0.5 || surface.progress.x > 0.5) ? 1 : 0)
        scalar("uOpacity",surface.opacity*profile.opacity); scalar("uEdgeSoftness",profile.edge)
        scalar("uPaper",paper ? 1 : 0)
        scalar("uDark",dark ? 1 : 0)
        scalar("uActive",surface.active); scalar("uTrackPass",surface.track)
        scalar("uVeilPass",surface.veil); scalar("uVeilStrength",surface.veilStrength)
        pair("uShapePower",surface.shapePower); scalar("uCornerIntegration",surface.cornerIntegration)
        set("uFluid",SIMD4(max(0,min(1,surface.press))*profile.motion,max(-1,min(1,surface.impulse))*profile.motion,surface.phase,max(0,min(1,surface.stretch))*profile.motion))
        pair("uTouch",surface.touch); pair("uVelocity",surface.velocity*profile.motion)
        pair("uTilt",surface.tilt*profile.motion)
        triple("uSpinner",surface.spinner); triple("uSpinnerMorph",surface.spinnerMorph)
        set("uProgress",surface.progress); pair("uProgressMotion",surface.progressMotion)
        set("uSubstrateRect",surface.substrateRect.prismVector)
        pair("uSubstrateShape",surface.substrateShape)
        set("uSubstrateTrack",surface.substrateTrack); set("uSubstrateFill",surface.substrateFill)
        if let carrier {
            set("uCarrierRect",carrier.rect.prismVector);set("uCarrierScale",carrier.scale);scalar("uNestedSurface",1)
        } else {set("uCarrierRect",.zero);scalar("uNestedSurface",0)}
        return uniform
    }
    func testUniformBytesExactlyMatch25ForAllProfilesAndMotionStates()throws {
        let layout=try JSONDecoder().decode(PrismUniformLayout.self,from:PrismResources.read("uniform_layout.json"))
        let profiles=try PrismResources.profiles()
        var encoder=try PrismUniformEncoder(layout:layout,profiles:profiles)
        var actual=Array(repeating:SIMD4<Float>(repeating:0),count:44)
        for quality in PrismRenderQuality.allCases {
            let material=PrismMaterial(refraction:1.2,dispersion:0.82,roughness:0.09,depth:1.1,quality:quality)
            for paper in [false,true] {for dark in [false,true] {
                let size=CGSize(width:713,height:491)
                encoder.configure(material:material,size:size,paper:paper,dark:dark)
                for name in profiles.keys.sorted()+["unknown-fallback"] {
                    for state in 0..<24 {
                        var s=PrismSurface(rect:CGRect(x:CGFloat(state)*0.13+20,y:41.7,width:181.25,height:42.8),clip:CGRect(origin:.zero,size:size))
                        s.profile=name;s.radius=CGFloat(state)+4.3;s.material=Float(state%3)
                        s.tint=SIMD3(0.12,0.57,0.83);s.opacity=Float(state)/23;s.depthScale=0.73
                        s.active=Float(state%2);s.press=Float(state)/13-0.2;s.impulse=Float(state)/8-1.3
                        s.phase=Float(state)*0.017;s.stretch=Float(state)/20;s.touch=SIMD2(0.17,0.81)
                        s.velocity=SIMD2(-0.7,1.3);s.tilt=SIMD2(0.72,-0.29);s.shapePower=SIMD2(2.6,3.1)
                        s.cornerIntegration=0.35;s.compactEdge=0.89;s.track=Float(state%2);s.veil=Float(state%3)
                        s.veilStrength=1.41;s.spinner=SIMD3(Float(state%2),0.27,0.91);s.spinnerMorph=SIMD3(2.8,1.2,0.7)
                        s.progress=SIMD4(Float((state+1)%2),0.2,0.8,0.35);s.progressMotion=SIMD2(0.37,0.62)
                        s.substrateRect=CGRect(x:3,y:12,width:211,height:49);s.substrateShape=SIMD2(24,2.6)
                        s.substrateTrack=SIMD4(0.1,0.3,0.6,0.2);s.substrateFill=SIMD4(0.2,0.4,0.7,0.5)
                        let region=state%2 == 0 ? PrismCarrierRegion(x:5,y:11,width:219,height:73,textureWidth:256,textureHeight:128,sx:1.7,sy:1.698) : nil
                        actual.withUnsafeMutableBufferPointer{encoder.write(s,carrier:region,to:$0.baseAddress!)}
                        let expected=legacy(s,material:material,size:size,paper:paper,dark:dark,profile:profiles[name] ?? profiles["control"]!,layout:layout,carrier:region)
                        for index in actual.indices {for component in 0..<4 {
                            XCTAssertEqual(actual[index][component].bitPattern,expected[index][component].bitPattern,
                                           "\(name), state \(state), uniform \(PrismUniformSlot.names[index]), component \(component)")
                        }}
                    }
                }
            }}
        }
    }
    func testUniformTemplatesInvalidateOnlyWhenConfigurationChanges()throws {
        let layout=try JSONDecoder().decode(PrismUniformLayout.self,from:PrismResources.read("uniform_layout.json"))
        var encoder=try PrismUniformEncoder(layout:layout,profiles:PrismResources.profiles())
        let size=CGSize(width:740,height:450)
        for _ in 0..<120 {encoder.configure(material:PrismMaterial(),size:size,paper:false,dark:true)}
        XCTAssertEqual(encoder.rebuildCount,1)
        encoder.configure(material:PrismMaterial(depth:1.11),size:size,paper:false,dark:true)
        encoder.configure(material:PrismMaterial(depth:1.11),size:CGSize(width:741,height:450),paper:false,dark:true)
        encoder.configure(material:PrismMaterial(depth:1.11),size:CGSize(width:741,height:450),paper:true,dark:false)
        XCTAssertEqual(encoder.rebuildCount,4)
    }
    func testCarrierCapacityNeverShrinksTheOtherAxisWhenGrowing() {
        var width=0,height=0,allocations=0
        for (w,h) in [(180,80),(140,160),(190,70),(90,170),(191,191)] {
            if w>width || h>height {
                width=max(width,PrismCarrierRegion.capacity(w));height=max(height,PrismCarrierRegion.capacity(h));allocations+=1
            }
            XCTAssertGreaterThanOrEqual(width,w);XCTAssertGreaterThanOrEqual(height,h)
        }
        XCTAssertEqual(width,192);XCTAssertEqual(height,192);XCTAssertEqual(allocations,2)
    }
    func testCarrierCapacityUsesCurrentValidRegionAfterShrinking() {
        let sizes=[(317,177),(321,181),(303,166),(281,145),(319,179)]
        let w=PrismCarrierRegion.capacity(321),h=PrismCarrierRegion.capacity(181)
        for (width,height) in sizes {
            let region=PrismCarrierRegion(x:23,y:19,width:width,height:height,textureWidth:w,textureHeight:h,sx:1.7,sy:1.698)
            XCTAssertEqual(region.rect.width,CGFloat(width)/1.7,accuracy:1e-12)
            XCTAssertEqual(region.rect.height,CGFloat(height)/1.698,accuracy:1e-12)
            for fraction in stride(from:Float(-0.1),through:Float(1.1),by:0.025) {
                for axis in 0..<2 {
                    let valid=Float(axis==0 ? width : height),capacity=Float(axis==0 ? w : h)
                    let scale=region.scale[axis],texel=region.scale[axis+2]
                    let pixel=max(0.5*texel,min(scale-0.5*texel,fraction*scale))*capacity
                    let original=max(0.5,min(valid-0.5,fraction*valid))
                    XCTAssertEqual(pixel,original,accuracy:0.0001)
                    XCTAssertLessThanOrEqual(pixel,valid-0.5+0.0001)
                }
            }
        }
    }
}

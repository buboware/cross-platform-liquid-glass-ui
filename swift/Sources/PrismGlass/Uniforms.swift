import Foundation
import CoreGraphics

/// The resource layout is validated once; draw calls never hash uniform names.
enum PrismUniformSlot:Int,CaseIterable {
    case carrierRect = 0
    case carrierScale = 1
    case interiorSurface = 2
    case viewport = 3
    case rect = 4
    case tint = 5
    case radius = 6
    case depth = 7
    case rearRatio = 8
    case refraction = 9
    case dispersion = 10
    case roughness = 11
    case surfaceFinish = 12
    case thinSurface = 13
    case nestedSurface = 14
    case identityFinish = 15
    case material = 16
    case dark = 17
    case paper = 18
    case active = 19
    case opacity = 20
    case spinner = 21
    case spinnerMorph = 22
    case progress = 23
    case progressMotion = 24
    case edgeSoftness = 25
    case fluid = 26
    case touch = 27
    case velocity = 28
    case tilt = 29
    case shapePower = 30
    case cornerIntegration = 31
    case trackPass = 32
    case veilPass = 33
    case veilStrength = 34
    case substrateRect = 35
    case substrateShape = 36
    case substrateTrack = 37
    case substrateFill = 38
    case opticalShape = 39
    case renderQuality = 40
    case padding = 41
    case patchPass = 42
    case patchRect = 43
    static let names:[String] = ["uCarrierRect",
        "uCarrierScale",
        "uInteriorSurface",
        "uViewport",
        "uRect",
        "uTint",
        "uRadius",
        "uDepth",
        "uRearRatio",
        "uRefraction",
        "uDispersion",
        "uRoughness",
        "uSurfaceFinish",
        "uThinSurface",
        "uNestedSurface",
        "uIdentityFinish",
        "uMaterial",
        "uDark",
        "uPaper",
        "uActive",
        "uOpacity",
        "uSpinner",
        "uSpinnerMorph",
        "uProgress",
        "uProgressMotion",
        "uEdgeSoftness",
        "uFluid",
        "uTouch",
        "uVelocity",
        "uTilt",
        "uShapePower",
        "uCornerIntegration",
        "uTrackPass",
        "uVeilPass",
        "uVeilStrength",
        "uSubstrateRect",
        "uSubstrateShape",
        "uSubstrateTrack",
        "uSubstrateFill",
        "uOpticalShape",
        "uRenderQuality",
        "uPadding",
        "uPatchPass",
        "uPatchRect"]
    static let slotCount=44
    static let byteCount=704
    // 256-byte constant-buffer alignment works on both Apple and Intel/AMD Metal.
    static let bufferStride=768
    static func validate(_ layout:PrismUniformLayout)throws {
        guard layout.stride_bytes == 16,layout.byte_count == byteCount,
              layout.uniforms.count == allCases.count else {
            throw PrismGlassError.invalidResource("Uniform ABI size")
        }
        for entry in layout.uniforms {
            guard entry.slot >= 0,entry.slot < names.count,names[entry.slot] == entry.name,
                  entry.defaultValue.count <= 4 else {
                throw PrismGlassError.invalidResource("Uniform ABI slot \(entry.name)")
            }
        }
        guard Set(layout.uniforms.map(\.slot)).count == allCases.count else {
            throw PrismGlassError.invalidResource("Duplicate uniform ABI slot")
        }
    }
}

/// Capacity and valid pixels are distinct: unused texture padding is never sampled.
struct PrismCarrierRegion {
    let rect:CGRect
    let scale:SIMD4<Float>
    static func capacity(_ pixels:Int)->Int {max(64,((max(1,pixels)+63)/64)*64)}
    init(x:Int,y:Int,width:Int,height:Int,textureWidth:Int,textureHeight:Int,sx:CGFloat,sy:CGFloat) {
        rect=CGRect(x:CGFloat(x)/sx,y:CGFloat(y)/sy,width:CGFloat(width)/sx,height:CGFloat(height)/sy)
        scale=SIMD4(Float(width)/Float(textureWidth),Float(height)/Float(textureHeight),
                    1/Float(textureWidth),1/Float(textureHeight))
    }
}

/// Material/profile constants are built once per configuration, not once per draw.
/// Dynamic values preserve the original 2.5 multiplication order and 704-byte ABI.
struct PrismUniformEncoder {
    private struct Key:Equatable {
        let material:PrismMaterial
        let size:CGSize
        let paper:Bool
        let dark:Bool
    }
    private struct Template {
        let values:[SIMD4<Float>]
        let profile:PrismProfile
    }
    private let defaults:[SIMD4<Float>]
    private let profiles:[String:PrismProfile]
    private var key:Key?
    private var templates:[String:Template]=[:]
    private(set) var rebuildCount=0
    init(layout:PrismUniformLayout,profiles:[String:PrismProfile])throws {
        try PrismUniformSlot.validate(layout)
        guard profiles["control"] != nil else{throw PrismGlassError.invalidResource("materials.json / control")}
        var values=Array(repeating:SIMD4<Float>(repeating:0),count:PrismUniformSlot.slotCount)
        for entry in layout.uniforms {
            for (component,value) in entry.defaultValue.enumerated(){values[entry.slot][component]=value}
        }
        defaults=values;self.profiles=profiles
    }
    mutating func configure(material:PrismMaterial,size:CGSize,paper:Bool,dark:Bool) {
        let next=Key(material:material,size:size,paper:paper,dark:dark)
        guard key != next else{return}
        key=next;rebuildCount+=1
        templates=profiles.mapValues { profile in
            var u=defaults
            func scalar(_ slot:PrismUniformSlot,_ value:Float){u[slot.rawValue]=SIMD4(value,0,0,0)}
            u[PrismUniformSlot.viewport.rawValue]=SIMD4(Float(size.width),Float(size.height),0,0)
            scalar(.padding,12);scalar(.patchPass,0)
            scalar(.depth,material.depth*profile.depth);scalar(.rearRatio,profile.rear)
            u[PrismUniformSlot.opticalShape.rawValue]=profile.opticalShape
            scalar(.renderQuality,Float(material.quality.rawValue))
            scalar(.refraction,material.refraction);scalar(.dispersion,material.dispersion);scalar(.roughness,material.roughness)
            u[PrismUniformSlot.surfaceFinish.rawValue]=SIMD4(profile.reflection,profile.scattering,0,0)
            u[PrismUniformSlot.identityFinish.rawValue]=SIMD4(profile.identity,profile.tint,profile.crown,0)
            scalar(.thinSurface,profile.thin);scalar(.interiorSurface,(profile.interior>0 || profile.thin>0) ? 1 : 0)
            scalar(.edgeSoftness,profile.edge);scalar(.paper,paper ? 1 : 0);scalar(.dark,dark ? 1 : 0)
            return Template(values:u,profile:profile)
        }
    }
    func write(_ surface:PrismSurface,carrier:PrismCarrierRegion?,to u:UnsafeMutablePointer<SIMD4<Float>>) {
        let template=templates[surface.profile] ?? templates["control"]!
        template.values.withUnsafeBytes { bytes in
            UnsafeMutableRawPointer(u).copyMemory(from:bytes.baseAddress!,byteCount:bytes.count)
        }
        let p=template.profile
        func scalar(_ slot:PrismUniformSlot,_ value:Float){u[slot.rawValue]=SIMD4(value,0,0,0)}
        func pair(_ slot:PrismUniformSlot,_ value:SIMD2<Float>){u[slot.rawValue]=SIMD4(value.x,value.y,0,0)}
        func triple(_ slot:PrismUniformSlot,_ value:SIMD3<Float>){u[slot.rawValue]=SIMD4(value.x,value.y,value.z,0)}
        u[PrismUniformSlot.rect.rawValue]=surface.rect.prismVector
        scalar(.radius,Float(surface.radius));scalar(.material,surface.material);triple(.tint,surface.tint)
        u[PrismUniformSlot.depth.rawValue].x *= surface.depthScale
        u[PrismUniformSlot.surfaceFinish.rawValue].z=surface.compactEdge
        if surface.spinner.x > 0.5 || surface.progress.x > 0.5 {scalar(.interiorSurface,1)}
        scalar(.opacity,surface.opacity*p.opacity);scalar(.active,surface.active);scalar(.trackPass,surface.track)
        scalar(.veilPass,surface.veil);scalar(.veilStrength,surface.veilStrength)
        pair(.shapePower,surface.shapePower);scalar(.cornerIntegration,surface.cornerIntegration)
        u[PrismUniformSlot.fluid.rawValue]=SIMD4(max(0,min(1,surface.press))*p.motion,
            max(-1,min(1,surface.impulse))*p.motion,surface.phase,max(0,min(1,surface.stretch))*p.motion)
        pair(.touch,surface.touch);pair(.velocity,surface.velocity*p.motion);pair(.tilt,surface.tilt*p.motion)
        triple(.spinner,surface.spinner);triple(.spinnerMorph,surface.spinnerMorph)
        u[PrismUniformSlot.progress.rawValue]=surface.progress;pair(.progressMotion,surface.progressMotion)
        u[PrismUniformSlot.substrateRect.rawValue]=surface.substrateRect.prismVector
        pair(.substrateShape,surface.substrateShape)
        u[PrismUniformSlot.substrateTrack.rawValue]=surface.substrateTrack
        u[PrismUniformSlot.substrateFill.rawValue]=surface.substrateFill
        if let carrier {
            u[PrismUniformSlot.carrierRect.rawValue]=carrier.rect.prismVector
            u[PrismUniformSlot.carrierScale.rawValue]=carrier.scale;scalar(.nestedSurface,1)
        } else {u[PrismUniformSlot.carrierRect.rawValue] = .zero;scalar(.nestedSurface,0)}
    }
}

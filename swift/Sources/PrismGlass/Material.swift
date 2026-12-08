import Foundation
import CoreGraphics
import simd

/// Original HTML closed-dielectric material defaults, shared by native renderers.
public enum PrismRenderQuality: Int, CaseIterable, Sendable {
    case eco = -1
    case automatic = 0
    case high = 1
}

public struct PrismMaterial: Equatable, Sendable {
    public var refraction: Float = 1.20
    public var dispersion: Float = 0.82
    public var roughness: Float = 0.09
    public var depth: Float = 1.10
    public var quality: PrismRenderQuality = .automatic
    public init(refraction: Float = 1.20, dispersion: Float = 0.82,
                roughness: Float = 0.09, depth: Float = 1.10,
                quality: PrismRenderQuality = .automatic) {
        self.refraction = refraction; self.dispersion = dispersion
        self.roughness = roughness; self.depth = depth
        self.quality = quality
    }
}

public enum PrismBackground: String, CaseIterable, Sendable {
    case paper, aurora, garden, grid, dusk, custom
    public var isDark: Bool { self == .garden || self == .dusk }
}

public enum PrismGlassError: LocalizedError {
    case unsupported(String)
    case missingResource(String)
    case invalidResource(String)
    public var errorDescription: String? {
        switch self {
        case .unsupported(let message): return "Native glass rendering is unavailable: \(message)"
        case .missingResource(let name): return "Missing Prism native resource: \(name)"
        case .invalidResource(let name): return "Invalid Prism native resource: \(name)"
        }
    }
}

struct PrismProfile {
    var depth: Float = 1
    var rear: Float = 0
    var reflection: Float = 1
    var scattering: Float = 0.012
    var edge: Float = 0.24
    var motion: Float = 1
    var thin: Float = 0
    var opacity: Float = 1
    var identity: Float = 0
    var tint: Float = 0
    var crown: Float = 0
    var interior: Float = 0
    var opticalShape = SIMD4<Float>(0.23, 0.48, 0.26, 0.12)
    init(_ values: [String: Double]) {
        depth = Float(values["depth"] ?? 1); rear = Float(values["rear"] ?? 0)
        reflection = Float(values["reflection"] ?? 1)
        scattering = Float(values["scattering"] ?? 0.012)
        edge = Float(values["edge"] ?? 0.24); motion = Float(values["motion"] ?? 1)
        thin = Float(values["thin"] ?? 0); opacity = Float(values["opacity"] ?? 1)
        identity = Float(values["identity"] ?? 0); tint = Float(values["tint"] ?? 0)
        crown = Float(values["crown"] ?? 0); interior = Float(values["interior"] ?? 0)
        opticalShape = SIMD4(Float(values["heightRatio"] ?? 0.23),
                            Float(values["shoulderRatio"] ?? 0.48),
                            Float(values["crownStrength"] ?? 0.26),
                            Float(values["rearRatio"] ?? 0.12))
    }
}

struct PrismUniformLayout: Decodable {
    struct Entry: Decodable {
        let name: String
        let slot: Int
        let defaultValue: [Float]
        enum CodingKeys: String, CodingKey { case name, slot; case defaultValue = "default" }
    }
    let stride_bytes: Int
    let byte_count: Int
    let uniforms: [Entry]
}

enum PrismResources {
    static func url(_ name: String) throws -> URL {
        guard let root = Bundle.module.resourceURL else { throw PrismGlassError.missingResource(name) }
        // .copy("Resources") preserves this directory in a SwiftPM resource bundle.
        for candidate in [root.appendingPathComponent("Resources").appendingPathComponent(name),
                          root.appendingPathComponent(name)] {
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        throw PrismGlassError.missingResource(name)
    }
    static func read(_ name: String) throws -> Data { try Data(contentsOf: url(name)) }
    static func profiles() throws -> [String: PrismProfile] {
        let data = try read("materials.json")
        struct Materials: Decodable { let profiles: [String: [String: Double]] }
        return try JSONDecoder().decode(Materials.self, from: data).profiles.mapValues(PrismProfile.init)
    }
}

/// Geometry is expressed in top-left logical points, never in backing pixels.
struct PrismSurface {
    var id: UUID = UUID()
    var rect: CGRect
    var clip: CGRect
    var radius: CGFloat = 18
    var profile: String = "control"
    var material: Float = 0
    var tint = SIMD3<Float>(0.82, 0.84, 0.87)
    var opacity: Float = 1
    var depthScale: Float = 1
    var active: Float = 0
    var press: Float = 0
    var impulse: Float = 0
    var phase: Float = 0
    var stretch: Float = 0
    var touch = SIMD2<Float>(0.5, 0.5)
    var velocity = SIMD2<Float>(repeating: 0)
    var tilt = SIMD2<Float>(repeating: 0)
    var shapePower = SIMD2<Float>(2, 2)
    var cornerIntegration: Float = 0.28
    var compactEdge: Float = 0
    var track: Float = 0
    var veil: Float = 0
    var veilStrength: Float = 1.3
    var captureCarrier = false
    var carrier: UUID?
    var spinner = SIMD3<Float>(repeating: 0)
    var spinnerMorph = SIMD3<Float>(3.8, 1, 0)
    var progress = SIMD4<Float>(repeating: 0)
    var progressMotion = SIMD2<Float>(repeating: 0)
    var substrateRect: CGRect = .zero
    var substrateShape = SIMD2<Float>(repeating: 0)
    var substrateTrack = SIMD4<Float>(0.46, 0.52, 0.59, 0.14)
    var substrateFill = SIMD4<Float>(0.46, 0.52, 0.59, 0.27)
}

extension CGRect {
    var prismVector: SIMD4<Float> { SIMD4(Float(minX), Float(minY), Float(width), Float(height)) }
}

import Foundation
import Metal
import MetalKit
import CoreGraphics

/// One renderer per native scene. Individual controls own neither a GPU context nor a texture.
@MainActor
final class PrismRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    let queue: MTLCommandQueue
    private let optical: MTLRenderPipelineState
    private let copy: MTLRenderPipelineState
    private let overlay: MTLRenderPipelineState
    private let prefilter: MTLRenderPipelineState
    private let shaderLoadMode: String
    private var softDirty = true
    private var cachedOpticalSize = CGSize.zero
    private let sampler: MTLSamplerState
    private var uniforms:PrismUniformEncoder
    private let uniformPool=PrismUniformBufferPool()
    private let completionMetrics=PrismCompletionMetrics()
    private var lastSubmittedCommand:MTLCommandBuffer?
    private var backdrop: MTLTexture?
    private var soft: MTLTexture?
    private var composite: MTLTexture?
    private var opticalTarget: MTLTexture?
    private var cachedSize = CGSize.zero
    private var cachedPixelSize = CGSize.zero
    private var backgroundDirty = true
    private struct Carrier { let texture: MTLTexture; var region: PrismCarrierRegion }
    private var carriers: [UUID: Carrier] = [:]
    var background: PrismBackground = .paper { didSet { backgroundDirty = true } }
    var customImage: CGImage? { didSet { backgroundDirty = true } }
    // Additive camera-host options. The original default and optical shader are unchanged.
    var rendersBackdrop = true
    var usesDirectCustomImage = false { didSet { backgroundDirty = true } }
    var customDark = false
    var material = PrismMaterial()
    var provideSurfaces: (() -> [PrismSurface])?
    var onError: ((Error) -> Void)?
    private(set) var lastError: Error?
    private(set) var frameCount = 0
    private(set) var surfaceCount = 0
    private(set) var submitMilliseconds = 0.0
    private(set) var textureBytes = 0
    private(set) var textureAllocationCount=0
    private(set) var opticalDrawCount=0
    private(set) var carrierCopyCount=0
    private(set) var encoderCount=0
    private(set) var uniformBytesUploaded=0
    var performanceStats:[String:Any] {
        let pool=uniformPool.statistics,gpu=completionMetrics.latest
        return ["renderer":"Metal","device":rendererName,"frames":frameCount,"shaderLoadMode":shaderLoadMode,
                "visibleSurfaces":surfaceCount,"submitMilliseconds":submitMilliseconds,
                "gpuMilliseconds":gpu.milliseconds ?? 0,"gpuDurationAvailable":gpu.milliseconds != nil,
                "completedFrames":gpu.frame,"textureBytes":textureBytes,
                "textureAllocations":textureAllocationCount,"uniformBufferAllocations":pool.allocations,
                "uniformBufferBytes":pool.bytes,"uniformTemplateBuilds":uniforms.rebuildCount,
                "uniformBytesUploaded":uniformBytesUploaded,"opticalDraws":opticalDrawCount,
                "carrierCopies":carrierCopyCount,"renderEncoders":encoderCount]
    }
    var rendererName: String { device.name }

    init(device: MTLDevice) throws {
        self.device = device
        guard let queue = device.makeCommandQueue() else { throw PrismGlassError.unsupported("Metal command queue") }
        self.queue = queue
        let library: MTLLibrary
        let requiredFunctions = ["vertex_main", "fragment_main", "background_vertex", "background_fragment", "soft_fragment"]
        if let compiled = try? device.makeDefaultLibrary(bundle: Bundle.main),
           requiredFunctions.allSatisfy({ compiled.makeFunction(name: $0) != nil }) {
            // Camera hosts can compile the unchanged shader into default.metallib at build time.
            // Other package hosts retain the original source-compilation fallback.
            library = compiled
            shaderLoadMode = "app_default_metallib"
        } else {
            let source = try String(contentsOf: PrismResources.url("prism.metal"), encoding: .utf8)
            let options = MTLCompileOptions()
            // Keep both backends stable near the critical angle of the two interfaces.
            options.fastMathEnabled = false
            library = try device.makeLibrary(source: source, options: options)
            shaderLoadMode = "runtime_source_fallback"
        }
        func pipeline(_ vertex: String, _ fragment: String, blending: Bool) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.label = "Prism \(fragment)"
            guard let v = library.makeFunction(name: vertex), let f = library.makeFunction(name: fragment) else {
                throw PrismGlassError.invalidResource("Metal entry points \(vertex), \(fragment)")
            }
            d.vertexFunction=v; d.fragmentFunction=f
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            d.colorAttachments[0].isBlendingEnabled=blending
            if blending {
                d.colorAttachments[0].rgbBlendOperation = .add
                d.colorAttachments[0].alphaBlendOperation = .add
                d.colorAttachments[0].sourceRGBBlendFactor = .one
                d.colorAttachments[0].sourceAlphaBlendFactor = .one
                d.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
                d.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try device.makeRenderPipelineState(descriptor:d)
        }
        optical=try pipeline("vertex_main","fragment_main",blending:true)
        copy=try pipeline("background_vertex","background_fragment",blending:false)
        overlay=try pipeline("background_vertex","background_fragment",blending:true)
        prefilter=try pipeline("background_vertex","soft_fragment",blending:false)
        let sd=MTLSamplerDescriptor(); sd.minFilter = .linear; sd.magFilter = .linear
        sd.sAddressMode = .clampToEdge; sd.tAddressMode = .clampToEdge
        guard let sampler=device.makeSamplerState(descriptor:sd) else { throw PrismGlassError.unsupported("Metal sampler") }
        self.sampler=sampler
        let layout=try JSONDecoder().decode(PrismUniformLayout.self,from:PrismResources.read("uniform_layout.json"))
        uniforms=try PrismUniformEncoder(layout:layout,profiles:PrismResources.profiles())
        super.init()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { backgroundDirty = true }

    private func texture(width: Int,height: Int,format: MTLPixelFormat = .bgra8Unorm,
                         renderTarget: Bool = false) throws -> MTLTexture {
        let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:max(1,width),height:max(1,height),mipmapped:false)
        d.usage=renderTarget ? [.shaderRead,.renderTarget] : [.shaderRead]
        d.storageMode=renderTarget ? .private : .shared
        guard let result=device.makeTexture(descriptor:d) else { throw PrismGlassError.unsupported("Metal texture \(width)×\(height)") }
        textureAllocationCount+=1
        return result
    }

    private func upload(_ image: CGImage) throws -> MTLTexture {
        // Explicit origin avoids relying on an intermediate CGContext's row convention.
        let result=try MTKTextureLoader(device:device).newTexture(cgImage:image,options:[
            .origin:MTKTextureLoader.Origin.topLeft.rawValue,
            .SRGB:false,
            .textureUsage:NSNumber(value:MTLTextureUsage.shaderRead.rawValue),
            .textureStorageMode:NSNumber(value:MTLStorageMode.private.rawValue)
        ])
        textureAllocationCount+=1;return result
    }

    private func prepare(_ view: MTKView) throws {
        let size=view.bounds.size,pixelSize=view.drawableSize
        let cap:CGFloat = material.quality.rawValue < 0 ? 1 : material.quality.rawValue > 0 ? 2 : 1.7
        let ratio=min(cap,pixelSize.width/max(1,size.width),pixelSize.height/max(1,size.height))
        let opticalSize=CGSize(width:max(1,(size.width*ratio).rounded()),height:max(1,(size.height*ratio).rounded()))
        if composite == nil || cachedPixelSize != pixelSize || cachedOpticalSize != opticalSize {
            composite=try texture(width:Int(pixelSize.width),height:Int(pixelSize.height),renderTarget:true)
            opticalTarget=try texture(width:Int(opticalSize.width),height:Int(opticalSize.height),renderTarget:true)
            cachedOpticalSize=opticalSize
            cachedPixelSize=pixelSize; carriers.removeAll(); backgroundDirty=true
        }
        if cachedSize != size { cachedSize=size; backgroundDirty=true }
        guard backgroundDirty else { return }
        let scale=ratio
        if background == .paper {
            let image=try PrismBackgroundPainter.make(scene:.paper,size:CGSize(width:1,height:1),scale:1,custom:nil)
            let white=try upload(image); backdrop=white; soft=white;softDirty=false
        } else {
            let image: CGImage
            if usesDirectCustomImage, background == .custom, let customImage {
                // Camera hosts supply a bounded, already-cropped thumbnail. Upload its actual
                // dimensions instead of painting a full Retina bitmap on every camera update.
                image=customImage
            } else {
                image=try PrismBackgroundPainter.make(scene:background,size:size,scale:scale,custom:customImage)
            }
            let source=try upload(image);backdrop=source
            let w=max(1,(source.width+3)/4),h=max(1,(source.height+3)/4)
            if soft?.width != w || soft?.height != h || soft?.usage.contains(.renderTarget) != true { soft=try texture(width:w,height:h,renderTarget:true) }
            softDirty=true
        }
        backgroundDirty=false
    }

    func draw(in view: MTKView) {
        guard view.bounds.width>0,view.bounds.height>0,let drawable=view.currentDrawable else { return }
        let begin=ProcessInfo.processInfo.systemUptime
        opticalDrawCount=0;carrierCopyCount=0;encoderCount=0;uniformBytesUploaded=0
        var borrowedUniformBuffer:MTLBuffer?
        // Failed encodes have not submitted work and may safely return their storage.
        defer {if let buffer=borrowedUniformBuffer{uniformPool.recycle(buffer)}}
        do {
            try prepare(view)
            guard let target=opticalTarget,let output=composite,let backdrop,let soft,let command=queue.makeCommandBuffer() else {
                throw PrismGlassError.unsupported("Metal frame resources")
            }
            command.label="Prism native optical frame"
            if softDirty {
                let filter=try startEncoder(command,target:soft,clear:true)
                filter.setRenderPipelineState(prefilter);filter.setFragmentTexture(backdrop,index:0)
                filter.setFragmentSamplerState(sampler,index:0);filter.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:6)
                filter.endEncoding()
            }
            let size=view.bounds.size
            let sx=CGFloat(target.width)/size.width,sy=CGFloat(target.height)/size.height
            let viewport=CGRect(origin:.zero,size:size)
            let surfaces=(provideSurfaces?() ?? []).filter { !$0.rect.isEmpty && !$0.clip.intersection(viewport).isEmpty }
            surfaceCount=surfaces.count
            let needed=Set(surfaces.compactMap(\.carrier))
            if carriers.keys.contains(where:{!needed.contains($0)}) {
                carriers=carriers.filter { needed.contains($0.key) }
            }
            uniforms.configure(material:material,size:size,paper:background == .paper,
                               dark:background.isDark || (background == .custom && customDark))
            let uniformBuffer=try uniformPool.acquire(device:device,length:surfaces.count*PrismUniformSlot.bufferStride)
            borrowedUniformBuffer=uniformBuffer
            var encoder=try startOpticalEncoder(command,target:target,clear:true,uniformBuffer:uniformBuffer,backdrop:backdrop,soft:soft)
            var boundCarrier:MTLTexture=backdrop
            var drawIndex=0
            // Carrier snapshots contain premultiplied optical pixels only. The shader
            // separately samples/refracts the backdrop; capturing it here would count it twice.
            for surface in surfaces {
                let visible=surface.rect.insetBy(dx:-12,dy:-12).intersection(surface.clip).intersection(viewport)
                if visible.isNull || visible.isEmpty { continue }
                let left=max(0,Int(floor((surface.rect.minX-12)*sx)),Int(ceil(surface.clip.minX*sx)))
                let top=max(0,Int(floor((surface.rect.minY-12)*sy)),Int(ceil(surface.clip.minY*sy)))
                let right=min(target.width,Int(ceil((surface.rect.maxX+12)*sx)),Int(floor(surface.clip.maxX*sx)))
                let bottom=min(target.height,Int(ceil((surface.rect.maxY+12)*sy)),Int(floor(surface.clip.maxY*sy)))
                if right<=left || bottom<=top { continue }
                encoder.setScissorRect(MTLScissorRect(x:left,y:top,width:right-left,height:bottom-top))
                let carrier=surface.carrier.flatMap{carriers[$0]}
                let offset=drawIndex*PrismUniformSlot.bufferStride
                let destination=uniformBuffer.contents().advanced(by:offset).bindMemory(to:SIMD4<Float>.self,capacity:PrismUniformSlot.slotCount)
                uniforms.write(surface,carrier:carrier?.region,to:destination)
                encoder.setVertexBufferOffset(offset,index:0);encoder.setFragmentBufferOffset(offset,index:0)
                let carrierTexture=carrier?.texture ?? backdrop
                if carrierTexture !== boundCarrier {
                    encoder.setFragmentTexture(carrierTexture,index:2);boundCarrier=carrierTexture
                }
                drawIndex+=1;opticalDrawCount+=1;uniformBytesUploaded+=PrismUniformSlot.byteCount
                encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:6)
                if surface.captureCarrier && needed.contains(surface.id) {
                    let x=left,y=top,w=right-left,h=bottom-top
                    guard w>0,h>0 else { continue }
                    encoder.endEncoding()
                    var c=carriers[surface.id]
                    if c == nil || c!.texture.width < w || c!.texture.height < h {
                        let capacityWidth=max(c?.texture.width ?? 0,PrismCarrierRegion.capacity(w))
                        let capacityHeight=max(c?.texture.height ?? 0,PrismCarrierRegion.capacity(h))
                        let texture=try texture(width:capacityWidth,height:capacityHeight,renderTarget:true)
                        c=Carrier(texture:texture,region:PrismCarrierRegion(x:x,y:y,width:w,height:h,textureWidth:texture.width,textureHeight:texture.height,sx:sx,sy:sy))
                    }
                    // Overwrite every valid pixel even after a shrink. Padding lies
                    // outside uCarrierScale and the shader's half-texel clamp.
                    c!.region=PrismCarrierRegion(x:x,y:y,width:w,height:h,textureWidth:c!.texture.width,textureHeight:c!.texture.height,sx:sx,sy:sy)
                    guard let blit=command.makeBlitCommandEncoder() else { throw PrismGlassError.unsupported("Metal carrier blit") }
                    blit.copy(from:target,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(x:x,y:y,z:0),
                              sourceSize:MTLSize(width:w,height:h,depth:1),to:c!.texture,destinationSlice:0,
                              destinationLevel:0,destinationOrigin:MTLOrigin(x:0,y:0,z:0))
                    blit.endEncoding();carriers[surface.id]=c;carrierCopyCount+=1
                    encoder=try startOpticalEncoder(command,target:target,clear:false,uniformBuffer:uniformBuffer,backdrop:backdrop,soft:soft)
                    boundCarrier=backdrop
                }
            }
            encoder.endEncoding()
            let compositeEncoder=try startEncoder(command,target:output,clear:true)
            if rendersBackdrop { drawCopy(compositeEncoder,texture:backdrop) }
            drawCopy(compositeEncoder,texture:target,blending:true)
            compositeEncoder.endEncoding()
            let present=try startEncoder(command,target:drawable.texture,clear:true)
            drawCopy(present,texture:output); present.endEncoding()
            command.present(drawable)
            let submittedFrame=frameCount+1,pool=uniformPool,metrics=completionMetrics
            command.addCompletedHandler { [weak self] buffer in
                metrics.record(frame:submittedFrame,buffer:buffer)
                pool.recycle(uniformBuffer)
                if let error=buffer.error { Task { @MainActor in self?.report(error) } }
            }
            command.commit();borrowedUniformBuffer=nil;lastSubmittedCommand=command
            softDirty=false;frameCount=submittedFrame
            submitMilliseconds=(ProcessInfo.processInfo.systemUptime-begin)*1000
            textureBytes = (target.width * target.height + output.width * output.height) * 4 + backdrop.width * backdrop.height * 4 +
                (soft === backdrop ? 0 : soft.width * soft.height * 4) + carriers.values.reduce(0) { total, carrier in total + carrier.texture.width * carrier.texture.height * 4 }
        } catch { report(error) }
    }

    private func startEncoder(_ command:MTLCommandBuffer,target:MTLTexture,clear:Bool) throws -> MTLRenderCommandEncoder {
        let pass=MTLRenderPassDescriptor(); pass.colorAttachments[0].texture=target
        pass.colorAttachments[0].loadAction=clear ? .clear : .load
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor=MTLClearColorMake(0,0,0,0)
        guard let encoder=command.makeRenderCommandEncoder(descriptor:pass) else { throw PrismGlassError.unsupported("Metal render pass") }
        encoderCount+=1
        return encoder
    }
    private func startOpticalEncoder(_ command:MTLCommandBuffer,target:MTLTexture,clear:Bool,
                                     uniformBuffer:MTLBuffer,backdrop:MTLTexture,soft:MTLTexture)throws->MTLRenderCommandEncoder {
        let encoder=try startEncoder(command,target:target,clear:clear)
        encoder.setRenderPipelineState(optical)
        encoder.setVertexBuffer(uniformBuffer,offset:0,index:0)
        encoder.setFragmentBuffer(uniformBuffer,offset:0,index:0)
        encoder.setFragmentTexture(backdrop,index:0);encoder.setFragmentTexture(soft,index:1)
        encoder.setFragmentTexture(backdrop,index:2);encoder.setFragmentSamplerState(sampler,index:0)
        return encoder
    }
    /// Diagnostics only; normal animation never waits for the GPU.
    func waitForSubmittedFrame()throws {
        lastSubmittedCommand?.waitUntilCompleted()
        if let error=lastSubmittedCommand?.error{throw error}
    }
    private func drawCopy(_ encoder:MTLRenderCommandEncoder,texture:MTLTexture,blending:Bool=false) {
        encoder.setRenderPipelineState(blending ? overlay : copy); encoder.setFragmentTexture(texture,index:0)
        encoder.setFragmentSamplerState(sampler,index:0)
        encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:6)
    }
    private func report(_ error:Error) { lastError=error; onError?(error) }

    /// Explicit export only; normal animation never reads the GPU back to the CPU.
    func snapshot() throws -> CGImage {
        guard let source=composite else { throw PrismGlassError.unsupported("Render one visible frame before exporting") }
        let stride=((source.width*4+255)/256)*256
        guard let buffer=device.makeBuffer(length:stride*source.height,options:.storageModeShared),
              let command=queue.makeCommandBuffer(),let blit=command.makeBlitCommandEncoder() else {
            throw PrismGlassError.unsupported("Snapshot staging buffer")
        }
        blit.copy(from:source,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(x:0,y:0,z:0),
                  sourceSize:MTLSize(width:source.width,height:source.height,depth:1),to:buffer,destinationOffset:0,
                  destinationBytesPerRow:stride,destinationBytesPerImage:stride*source.height)
        blit.endEncoding(); command.commit(); command.waitUntilCompleted()
        if let error=command.error { throw error }
        let data=Data(bytes:buffer.contents(),count:stride*source.height) as CFData
        guard let provider=CGDataProvider(data:data),let image=CGImage(width:source.width,height:source.height,
            bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:stride,space:(CGColorSpace(name:CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()),
            bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedFirst.rawValue|CGBitmapInfo.byteOrder32Little.rawValue),
            provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent) else {
            throw PrismGlassError.unsupported("Snapshot image")
        }
        return image
    }
}

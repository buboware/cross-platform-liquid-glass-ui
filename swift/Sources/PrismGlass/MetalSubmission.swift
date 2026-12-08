import Foundation
import Metal

/// Completion handlers can run on a Metal worker thread. A buffer becomes
/// writable again only after its command buffer has completed, never at commit.
final class PrismUniformBufferPool:@unchecked Sendable {
    private let lock=NSLock()
    private var available:[MTLBuffer]=[]
    private var allocations=0
    private var allocatedBytes=0
    private let maximumCachedBuffers=3
    func acquire(device:MTLDevice,length:Int)throws->MTLBuffer {
        let requested=max(PrismUniformSlot.bufferStride,length)
        lock.lock()
        var selected:Int?
        for index in available.indices where available[index].length>=requested {
            if selected == nil || available[index].length<available[selected!].length{selected=index}
        }
        if let index=selected {
            let buffer=available.remove(at:index);lock.unlock();return buffer
        }
        lock.unlock()
        // Capacity grows in 64-surface blocks, avoiding allocation at every insertion.
        let quantum=PrismUniformSlot.bufferStride*64
        let capacity=((requested+quantum-1)/quantum)*quantum
        guard let buffer=device.makeBuffer(length:capacity,options:.storageModeShared) else {
            throw PrismGlassError.unsupported("Metal uniform buffer")
        }
        buffer.label="Prism frame uniforms"
        lock.lock();allocations+=1;allocatedBytes+=buffer.length;lock.unlock()
        return buffer
    }
    func recycle(_ buffer:MTLBuffer) {
        lock.lock();defer{lock.unlock()}
        if available.count < maximumCachedBuffers {available.append(buffer)}
        else if let smallest=available.indices.min(by:{available[$0].length<available[$1].length}),available[smallest].length<buffer.length {
            allocatedBytes-=available[smallest].length;available[smallest]=buffer
        } else {allocatedBytes-=buffer.length}
    }
    var statistics:(allocations:Int,bytes:Int) {
        lock.lock();defer{lock.unlock()};return (allocations,allocatedBytes)
    }
}

/// GPU duration is recorded from Metal timestamps. It is not an FPS estimate.
final class PrismCompletionMetrics:@unchecked Sendable {
    private let lock=NSLock()
    private var lastFrame=0
    private var duration:Double?
    func record(frame:Int,buffer:MTLCommandBuffer) {
        let start=buffer.gpuStartTime,end=buffer.gpuEndTime
        let value=buffer.status == .completed && buffer.error == nil && start>0 && end>=start ? (end-start)*1000 : nil
        lock.lock();defer{lock.unlock()}
        if frame>=lastFrame {lastFrame=frame;duration=value}
    }
    var latest:(frame:Int,milliseconds:Double?) {
        lock.lock();defer{lock.unlock()};return (lastFrame,duration)
    }
}

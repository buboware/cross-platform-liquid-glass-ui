import SwiftUI

#if os(macOS)
/// SwiftUI hosts a native AppKit hierarchy; no document/web representation is created.
@MainActor
public struct PrismNativeView:View {
    public let scene:PrismSceneView
    public init(_ scene:PrismSceneView){self.scene=scene}
    public var body:some View{PrismAppKitRepresentable(scene:scene).id(ObjectIdentifier(scene))}
}
@MainActor
private struct PrismAppKitRepresentable:NSViewRepresentable {
    let scene:PrismSceneView
    func makeNSView(context:Context)->PrismSceneView{scene}
    func updateNSView(_ nsView:PrismSceneView,context:Context){nsView.invalidate()}
}
#elseif os(iOS)
@MainActor
public struct PrismNativeView:View {
    public let scene:PrismSceneView
    public init(_ scene:PrismSceneView){self.scene=scene}
    public var body:some View{PrismUIKitRepresentable(scene:scene).id(ObjectIdentifier(scene))}
}
@MainActor
private struct PrismUIKitRepresentable:UIViewRepresentable {
    let scene:PrismSceneView
    func makeUIView(context:Context)->PrismSceneView{scene}
    func updateUIView(_ uiView:PrismSceneView,context:Context){uiView.invalidate()}
}
#endif

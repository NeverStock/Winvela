import AppKit
import Metal
import QuartzCore

func dimensions(_ size:CGSize,_ scale:CGFloat)->[Int]{
    let w=max(320,round(size.width*scale)), h=max(200,round(size.height*scale))
    let f=min(1,8192/max(w,h),sqrt(16777216/(w*h)))
    return [max(320,Int(w*f) & ~1),max(200,Int(h*f))]
}
func fitRect(_ size:CGSize,_ bounds:CGRect)->CGRect{
    if size.width<=0 || size.height<=0 {return .zero}
    let f=min(bounds.width/size.width,bounds.height/size.height)
    let w=size.width*f,h=size.height*f
    if max(bounds.width-w,bounds.height-h)<1.1{return bounds}
    return CGRect(x:bounds.midX-w/2,y:bounds.midY-h/2,width:w,height:h)
}

@MainActor
final class Canvas:NSView {
    unowned let model:Model
    let metal=CAMetalLayer()
    let device=MTLCreateSystemDefaultDevice()!
    var queue:MTLCommandQueue!
    var pipeline:MTLRenderPipelineState!
    var texture:MTLTexture?
    var needsFrame=false
    var full=true
    var id:UInt64=0
    var lastSize=[Int]()
    var task:DispatchWorkItem?
    var clipboard:SharedClipboard {model.clipboard}
    var enabled=false {
        didSet{
            if enabled != oldValue {
                model.app?.availabilityChanged(self)
            }
        }
    }
    var raw=false
    var keys=Set<UInt32>(),buttons=Set<UInt32>()
    var lastPoint=(UInt32(0),UInt32(0))
    var wheel=[0.0,0.0]
    var remoteSize:CGSize {guard let t=texture else{return .zero};return CGSize(width:t.width,height:t.height)}
    override var acceptsFirstResponder:Bool {true}
    override var isFlipped:Bool {true}
    override var isOpaque:Bool {true}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool{true}
    init(_ model:Model){
        self.model=model
        super.init(frame:.zero)
        wantsLayer=true
        layer?.backgroundColor=NSColor.black.cgColor
        metal.device=device
        metal.pixelFormat = .bgra8Unorm
        metal.isOpaque=true
        metal.maximumDrawableCount=2
        metal.framebufferOnly=true
        queue=device.makeCommandQueue()
        layer?.addSublayer(metal)
        let shader="""
        #include <metal_stdlib>
        using namespace metal;
        struct Out { float4 p [[position]]; float2 uv; };
        vertex Out winvelaVertex(uint i [[vertex_id]]) {
            float2 uv=float2((i<<1)&2,i&2);
            return { float4(uv.x*2-1,1-uv.y*2,0,1),uv };
        }
        fragment half4 pixel(Out in [[stage_in]],texture2d<half> desktop [[texture(0)]]) {
            constexpr sampler linearSampler(filter::linear,address::clamp_to_edge);
            return half4(desktop.sample(linearSampler,in.uv).rgb,1);
        }
        """
        do {
            let lib=try device.makeLibrary(source:shader,options:nil)
            let d=MTLRenderPipelineDescriptor()
            d.vertexFunction=lib.makeFunction(name:"winvelaVertex")
            d.fragmentFunction=lib.makeFunction(name:"pixel")
            d.colorAttachments[0].pixelFormat=metal.pixelFormat
            pipeline=try device.makeRenderPipelineState(descriptor:d)
        }catch{NSLog("Metal pipeline: %@",error.localizedDescription);model.tell("error.metal\n\(error.localizedDescription)",true)}
    }
    required init?(coder:NSCoder){fatalError()}
    func reset(_ newID:UInt64){
        releaseInput()
        task?.cancel()
        enabled=false
        id=newID
        full=true
        lastSize=[]
        texture=nil
        metal.isHidden=true
        wheel=[0,0]
    }
    func resized(){
        guard let window,bounds.width>0,bounds.height>0,id>0 else{return}
        let scale=window.backingScaleFactor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metal.frame=bounds
        metal.contentsScale=scale
        metal.drawableSize=CGSize(width:round(bounds.width*scale),height:round(bounds.height*scale))
        CATransaction.commit()
        present()
        let size=dimensions(bounds.size,scale)
        task?.cancel()
        let session=id
        guard size != lastSize, model.session(session)?.fit==true,!window.isMiniaturized else{return}
        let item=DispatchWorkItem{[weak self] in
            guard let self,self.id==session,self.model.session(session)?.fit==true,
                  let window=self.window,!window.isMiniaturized else{return}
            self.lastSize=size
            self.send(4,0,UInt32(size[0]),UInt32(size[1]))
        }
        task=item
        DispatchQueue.main.asyncAfter(deadline:.now()+0.2,execute:item)
    }
    override func viewDidChangeBackingProperties(){super.viewDidChangeBackingProperties();resized()}
    override func setFrameSize(_ size:NSSize){
        let old=frame.size
        super.setFrameSize(size)
        if size != old {resized()}
    }
    func upload(){
        guard id>0,window != nil,pipeline != nil else{return}
        vc_upload(model.core,id,full ? 1:0,Unmanaged.passUnretained(self).toOpaque()){target,data,w,h,x,y,rw,rh in
            guard let target,let data else{return}
            let screen=Unmanaged<Canvas>.fromOpaque(target).takeUnretainedValue()
            screen.copyPixels(data,Int(w),Int(h),Int(x),Int(y),Int(rw),Int(rh))
        }
        if needsFrame {present()}
    }
    func copyPixels(_ data:UnsafePointer<UInt8>,_ w:Int,_ h:Int,_ x:Int,_ y:Int,_ rw:Int,_ rh:Int){
        if texture?.width != w || texture?.height != h {
            let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:w,height:h,mipmapped:false)
            desc.usage = .shaderRead
            desc.storageMode = .private
            texture=device.makeTexture(descriptor:desc)
        }
        let stride=(rw*4+255) & ~255
        guard let texture,let buffer=device.makeBuffer(length:stride*rh,options:.storageModeShared),
              let cmd=queue.makeCommandBuffer(),let blit=cmd.makeBlitCommandEncoder() else{full=true;return}
        for row in 0..<rh {
            memcpy(buffer.contents().advanced(by:row*stride),data.advanced(by:((y+row)*w+x)*4),rw*4)
        }
        blit.copy(from:buffer,sourceOffset:0,sourceBytesPerRow:stride,sourceBytesPerImage:stride*rh,
                  sourceSize:MTLSize(width:rw,height:rh,depth:1),to:texture,destinationSlice:0,
                  destinationLevel:0,destinationOrigin:MTLOrigin(x:x,y:y,z:0))
        blit.endEncoding()
        cmd.commit()
        full=false
        needsFrame=true
    }
    func present(){
        guard let texture,let pipeline,metal.drawableSize.width>0,metal.drawableSize.height>0,
              let drawable=metal.nextDrawable(),let cmd=queue.makeCommandBuffer() else{return}
        let pass=MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture=drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor=MTLClearColorMake(0,0,0,1)
        let v=fitRect(remoteSize,CGRect(origin:.zero,size:metal.drawableSize))
        guard let enc=cmd.makeRenderCommandEncoder(descriptor:pass) else{return}
        enc.setRenderPipelineState(pipeline)
        enc.setViewport(MTLViewport(originX:v.minX,originY:v.minY,width:v.width,height:v.height,znear:0,zfar:1))
        enc.setFragmentTexture(texture,index:0)
        enc.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        enc.endEncoding()
        metal.isHidden=false
        needsFrame=false
        cmd.present(drawable)
        cmd.commit()
    }
}

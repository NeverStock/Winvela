import AppKit
import ImageIO
import UniformTypeIdentifiers

struct AgentFrame {
    let id = UUID().uuidString
    let width, height, sourceWidth, sourceHeight: Int
    init(_ image: CGImage) {
        sourceWidth=image.width
        sourceHeight=image.height
        let ratio=min(1,1600.0 / Double(max(image.width,image.height)))
        width=max(1,Int((Double(image.width)*ratio).rounded()))
        height=max(1,Int((Double(image.height)*ratio).rounded()))
    }
    func jpeg(_ image:CGImage)->String? {
        guard let context=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
                  space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else {return nil}
        context.interpolationQuality = .high
        context.draw(image,in:CGRect(x:0,y:0,width:width,height:height))
        let bytes=NSMutableData()
        guard let scaled=context.makeImage(),
              let dest=CGImageDestinationCreateWithData(bytes,UTType.jpeg.identifier as CFString,1,nil) else {return nil}
        CGImageDestinationAddImage(dest,scaled,[kCGImageDestinationLossyCompressionQuality:0.86] as CFDictionary)
        guard CGImageDestinationFinalize(dest),bytes.length<6*1024*1024 else {return nil}
        return (bytes as Data).base64EncodedString()
    }
    func pixel(_ x:Int?,_ y:Int?)->(UInt32,UInt32)? {
        guard let x,let y,(0..<width).contains(x),(0..<height).contains(y) else {return nil}
        return (UInt32((2*x+1)*sourceWidth/(2*width)),UInt32((2*y+1)*sourceHeight/(2*height)))
    }
}

// Separate from Canvas.upload. A snapshot must never consume a dirty region,
// capture the Mac screen or include an unrelated window.
final class AgentImage {
    var image: CGImage?
    @MainActor static func read(_ model:Model,_ id:UInt64)->CGImage? {
        var w:UInt32=0,h:UInt32=0
        let box=AgentImage()
        guard vc_mcp_frame(model.core,id,Unmanaged.passUnretained(box).toOpaque(),{ ptr,pixels,w,h,_,_,_,_ in
            guard let ptr,let pixels,w>0,h>0 else {return}
            let copy=Data(bytes:pixels,count:Int(w)*Int(h)*4)
            guard let provider=CGDataProvider(data:copy as CFData) else {return}
            Unmanaged<AgentImage>.fromOpaque(ptr).takeUnretainedValue().image=CGImage(
                width:Int(w),height:Int(h),bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:4*Int(w),
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),
                provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)
        },&w,&h) else {return nil}
        return box.image
    }
}

struct AgentEvent {
    let kind,code,x,y: UInt32
    init(_ kind:UInt32,_ code:UInt32,_ x:UInt32=0,_ y:UInt32=0) {
        self.kind=kind; self.code=code; self.x=x; self.y=y
    }
    static func pointer(_ a: AgentRequest.Args,frame: AgentFrame) -> [AgentEvent]? {
        guard a.frameId==frame.id,let (x,y)=frame.pixel(a.x,a.y) else {return nil}
        var events=[AgentEvent(0,0x800,x,y)]
        switch a.action {
        case "move":break
        case "click","right","middle","double":
            let flag:UInt32=a.action=="right" ? 0x2000:a.action=="middle" ? 0x4000:0x1000
            for _ in 0..<(a.action=="double" ? 2:1) {
                events += [AgentEvent(0,flag|0x8000,x,y),AgentEvent(0,flag,x,y)]
            }
        case "drag":
            guard let (u,v)=frame.pixel(a.toX,a.toY) else {return nil}
            events += [AgentEvent(0,0x9000,x,y),AgentEvent(0,0x800,u,v),AgentEvent(0,0x1000,u,v)]
        case "scroll":
            guard let steps=a.steps,(-20...20).contains(steps),steps != 0 else {return nil}
            events += Array(repeating:AgentEvent(0,steps>0 ? 0x278:0x388,x,y),count:abs(steps))
        default:return nil
        }
        return events
    }
    static let keys:[String:UInt32] = {
        var map:[String:UInt32]=["esc":1,"escape":1,"backspace":14,"tab":15,"enter":28,"return":28,
            "ctrl":29,"shift":42,"alt":56,"space":57,"capslock":58,"win":347,"home":327,
            "up":328,"pageup":329,"left":331,"right":333,"end":335,"down":336,"pagedown":337,
            "insert":338,"delete":339,"f11":87,"f12":88,"backslash":43,"minus":12,"equal":13]
        for (first,row) in [(2,"1234567890-="),(16,"qwertyuiop[]"),(30,"asdfghjkl;'"),(44,"zxcvbnm,./")] {
            for (i,ch) in row.enumerated(){map[String(ch)]=UInt32(first+i)}
        }
        for i in 1...10 {map["f"+String(i)]=UInt32(58+i)}
        return map
    }()
    static func chord(_ text:String)->[AgentEvent]? {
        let parts=text.lowercased().components(separatedBy:"+")
        let codes=parts.compactMap{keys[$0]}
        guard codes.count==parts.count,codes.count<=5,Set(codes).count==codes.count,
              codes.dropLast().allSatisfy({[29,42,56,347].contains($0)}) else {return nil}
        return codes.map{AgentEvent(1,$0,1)}+codes.reversed().map{AgentEvent(1,$0)}
    }
    static func terminalKey(_ text:String)->Data? {
        let key=text.lowercased()
        if key.hasPrefix("ctrl+"),key.utf8.count==6,let letter=key.utf8.last,(97...122).contains(letter) {
            return Data([letter-96])
        }
        let values=["up":"\u{1b}[A","down":"\u{1b}[B","right":"\u{1b}[C","left":"\u{1b}[D",
                    "home":"\u{1b}[H","end":"\u{1b}[F","delete":"\u{1b}[3~","enter":"\r","return":"\r",
                    "tab":"\t","backspace":"\u{7f}","esc":"\u{1b}","escape":"\u{1b}","space":" "]
        return values[key].map{Data($0.utf8)}
    }
}

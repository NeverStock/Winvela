import AppKit
import ImageIO

enum ClipboardCodec {
    static let limit=32*1024*1024
    static func encode(_ text:String)->Data? {
        guard text.utf16.count < limit/2, !text.utf8.contains(0) else{return nil}
        let crlf=text.replacingOccurrences(of:"\r\n",with:"\n")
            .replacingOccurrences(of:"\r",with:"\n").replacingOccurrences(of:"\n",with:"\r\n")
        guard crlf.utf16.count < limit/2 else{return nil}
        return (crlf+"\0").data(using:.utf16LittleEndian)
    }
    static func decode(_ bytes:Data)->String? {
        guard bytes.count>=2,bytes.count<=limit,bytes.count%2==0,
              let value=String(data:bytes,encoding:.utf16LittleEndian) else{return nil}
        return String(value.prefix{$0 != "\0"}).replacingOccurrences(of:"\r\n",with:"\n")
    }
    // Only BI_RGB with a BITMAPINFOHEADER. Avoid handing arbitrary remote data
    // to an image decoder. The wire format is BGR(X) with DWORD-aligned rows.
    static func image(_ dib:Data)->NSBitmapImageRep? {
        guard (40...limit).contains(dib.count) else{return nil}
        func field(_ offset:Int)->Int {
            Int(dib.withUnsafeBytes{Int32(littleEndian:$0.loadUnaligned(fromByteOffset:offset,as:Int32.self))})
        }
        let width=field(4),signedHeight=field(8),height=abs(signedHeight)
        let planes=field(12),bits=planes >> 16
        guard field(0)==40,field(16)==0,field(32)==0,planes & 65535 == 1,
              bits==24 || bits==32,valid(width,height) else{return nil}
        let stride=(width*(bits/8)+3) & ~3
        guard dib.count>=40+stride*height,
              let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,
                 bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
                 bytesPerRow:width*4,bitsPerPixel:32),let dest=rep.bitmapData else{return nil}
        dib.withUnsafeBytes { (p:UnsafeRawBufferPointer) in
            for y in 0..<height {
                var i=40+(signedHeight>0 ? height-1-y : y)*stride
                var j=y*width*4
                for _ in 0..<width {
                    dest[j]=p[i+2];dest[j+1]=p[i+1];dest[j+2]=p[i];dest[j+3]=255
                    i+=bits/8;j+=4
                }
            }
        }
        return rep
    }
    private static func valid(_ w:Int,_ h:Int)->Bool {
        (1...16384).contains(w) && (1...16384).contains(h) && w*h<=(limit-40)/4
    }
    static func dib(_ data:Data)->Data? {
        guard data.count<=limit,let source=CGImageSourceCreateWithData(data as CFData,nil),
              let info=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w=info[kCGImagePropertyPixelWidth] as? Int,let h=info[kCGImagePropertyPixelHeight] as? Int,
              valid(w,h),let image=CGImageSourceCreateImageAtIndex(source,0,nil),
              image.width==w,image.height==h else{return nil}
        var bytes=Data(count:40+w*h*4)
        let success=bytes.withUnsafeMutableBytes{(p:UnsafeMutableRawBufferPointer)->Bool in
            for (i,v) in [40,w,h,32<<16|1,0,w*h*4].enumerated(){
                p.storeBytes(of:UInt32(v).littleEndian,toByteOffset:i*4,as:UInt32.self)
            }
            let flags=CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
            guard let ctx=CGContext(data:p.baseAddress!.advanced(by:40),width:w,height:h,
                      bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:flags)
                else{return false}
            let box=CGRect(x:0,y:0,width:w,height:h)
            ctx.setFillColor(gray:1,alpha:1)
            ctx.fill(box)
            ctx.translateBy(x:0,y:CGFloat(h))
            ctx.scaleBy(x:1,y:-1)
            ctx.draw(image,in:box)
            return true
        }
        return success ? bytes:nil
    }
}

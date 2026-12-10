import SwiftUI
import ImageIO

extension Color {
    static let secondaryInk = Color(white:144/255)
    static let rule = Color(white:41/255)
    static let surface = Color(white:13/255)
}
struct Caption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text.uppercased()).font(.system(.caption2,design:.monospaced)).tracking(1.6).foregroundStyle(Color.secondaryInk) }
}
struct Bracket: View {
    let title: String
    var action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View { Button("[ " + title + " ]", action:action).font(.system(.caption,design:.monospaced)).frame(minHeight:40) }
}
struct Rule: View {
    var body: some View { Rectangle().fill(Color.rule).frame(height:1 / UIScreen.main.scale) }
}
enum ArtMode: String, CaseIterable { case original = "Original", monochrome = "Monochrome", ascii = "ASCII" }

private actor ArtLoader {
    static let shared = ArtLoader()
    private let images = NSCache<NSString,UIImage>()
    private let symbols = NSCache<NSString,NSString>()
    init() { images.totalCostLimit = 24 << 20; symbols.countLimit = 128 }
    func clear() { images.removeAllObjects(); symbols.removeAllObjects() }
    func fetch(_ track: Track, size: Int) async throws -> UIImage? {
        guard let art = track.artwork else { return nil }
        let key = (track.id + "-" + String(size)) as NSString
        if let hit = images.object(forKey:key) { return hit }
        let data: Data
        switch track.origin {
        case .bundled: return UIImage(named:art)
        case .imported: data = try Data(contentsOf:LocalMusic.directory.appending(path:art))
        case .soundCloud:
            guard let url = URL(string:art), url.scheme == "https" else { return nil }
            let (response, _) = try await URLSession.shared.data(from:url); data = response
        }
        guard let src = CGImageSourceCreateWithData(data as CFData,nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:size] as CFDictionary) else { return nil }
        let img = UIImage(cgImage:cg)
        images.setObject(img,forKey:key,cost:cg.bytesPerRow * cg.height); return img
    }
    func ascii(_ image: UIImage, key: String, columns: Int, intensity: Double) -> String? {
        let cacheKey = (key + "/\(columns)/\(intensity)") as NSString
        if let hit = symbols.object(forKey:cacheKey) { return hit as String }
        guard let cg = image.cgImage else { return nil }
        let rows = max(4,columns/2)
        var pixels = [UInt8](repeating:0,count:columns*rows)
        let valid = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data:raw.baseAddress,width:columns,height:rows,bitsPerComponent:8,bytesPerRow:columns,
                  space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg,in:CGRect(x:0,y:0,width:columns,height:rows)); return true
        }
        guard valid else { return nil }
        let result = Luminance.grid(pixels,columns:columns,intensity:intensity)
        symbols.setObject(result as NSString,forKey:cacheKey); return result
    }
}
struct Cover: View {
    let track: Track
    var compact = false
    @AppStorage("artMode") private var mode = ArtMode.monochrome.rawValue
    @AppStorage("intensity") private var intensity = 1.0
    @AppStorage("glyph") private var glyph = 7.0
    @State private var image: UIImage?
    @State private var art: String?
    static func clearCache() async { await ArtLoader.shared.clear(); URLCache.shared.removeAllCachedResponses() }
    var body: some View {
        GeometryReader { geo in
            let columns = max(8,min(96,Int(geo.size.width/max(2,glyph*0.60))))
            ZStack {
                Color.surface
                if mode == ArtMode.ascii.rawValue, let art {
                    Text(verbatim:art).font(.system(size:glyph,design:.monospaced)).fixedSize().accessibilityHidden(true)
                } else if let image {
                    Image(uiImage:image).resizable().scaledToFill().saturation(mode == ArtMode.original.rawValue ? 1 : 0)
                } else { Image(systemName:"music.note").foregroundStyle(Color.secondaryInk) }
            }
            .frame(width:geo.size.width,height:geo.size.height).clipped()
            .task(id:"\(track.id)-\(mode)-\(columns)-\(intensity)") {
                let value = try? await ArtLoader.shared.fetch(track,size:compact ? 160 : 960)
                let converted: String?
                if mode == ArtMode.ascii.rawValue, let value {
                    converted = await ArtLoader.shared.ascii(value,key:track.id,columns:columns,intensity:intensity)
                } else { converted = nil }
                guard !Task.isCancelled else { return }; image = value; art = converted
            }
        }.accessibilityHidden(true)
    }
}

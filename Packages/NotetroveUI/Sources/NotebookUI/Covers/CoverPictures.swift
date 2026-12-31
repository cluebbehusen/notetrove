import UIKit

/// The pictures of covers. Those that were used last stay in memory.
final class CoverPictures {
    enum Size: CGFloat {
        /// Width in pixels.
        case small = 270
        case large = 600
    }

    static let shared = CoverPictures()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.totalCostLimit = 64 << 20
    }

    private func key(_ design: CoverDesign, _ size: Size) -> NSString {
        "\(design.id) \(size)" as NSString
    }

    func known(_ design: CoverDesign, _ size: Size) -> UIImage? {
        cache.object(forKey: key(design, size))
    }

    func picture(of design: CoverDesign, _ size: Size) async -> UIImage? {
        if let picture = known(design, size) { return picture }
        guard let url = design.url, let file = UIImage(contentsOfFile: url.path) else { return nil }
        let pixels = CGSize(width: size.rawValue, height: size.rawValue * file.size.height / file.size.width)
        guard let picture = await file.byPreparingThumbnail(ofSize: pixels) else { return nil }
        cache.setObject(picture, forKey: key(design, size), cost: Int(pixels.width * pixels.height * 4))
        return picture
    }
}

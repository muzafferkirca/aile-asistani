import UIKit

extension LocalAppStore {
    func seedFamily() {
        children = []
        tasks = []
        homework = []
        reminders = []
        events = []
        calendar = []
        plans = []
        asks = []
        routinesByChild = [:]
    }
}

extension UIImage {
    func resized(maxSide: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxSide else { return self }
        let scale = maxSide / longest
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: target)
        return renderer.image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}

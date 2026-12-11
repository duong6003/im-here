import Observation
import Testing
import UIKit
@testable import ImHereFeature

@MainActor
@Test func primingFirstPhotoInvalidatesThePreviouslyEmptyThumbnail() async {
    let cache = ThumbnailCache()
    let key = cache.key(dayKey: "2026-12-11", kind: .checkIn, time: .now, size: .card)
    let image = UIGraphicsImageRenderer(size: CGSize(width: 80, height: 120)).image { context in
        UIColor.red.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 80, height: 120))
    }

    await confirmation("The empty thumbnail refreshes when the saved photo is ready") { updated in
        withObservationTracking {
            #expect(cache.cached(key) == nil)
        } onChange: {
            updated()
        }
        await cache.prime(image, key: key, size: .card)
        #expect(cache.cached(key) != nil)
    }
}

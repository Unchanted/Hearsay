#if targetEnvironment(macCatalyst)
import SwiftUI
import UIKit

/// When Hearsay runs on a Mac, makes the window behave like a zoomable iPhone
/// screen: the window keeps an iPhone's aspect ratio, and `PhoneCanvas`
/// scales the whole interface with it.
@MainActor
enum PhoneShapedWindow {
    /// Logical screen size of an iPhone 17 Pro, in points.
    static let screenSize = CGSize(width: 402, height: 874)
    static var aspectRatio: CGFloat { screenSize.width / screenSize.height }
    static let minimumHeight: CGFloat = 640

    private static var observations: [NSKeyValueObservation] = []

    static func attach() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.titlebar?.titleVisibility = .hidden
            scene.titlebar?.toolbar = nil

            // Open at the full height of the screen, keeping the window where
            // macOS placed it.
            let frame = scene.effectiveGeometry.systemFrame
            let height = max(scene.screen.bounds.height, minimumHeight)
            pinWidth(of: scene, toHeight: height)
            scene.requestGeometryUpdate(.Mac(systemFrame: CGRect(
                x: frame.minX, y: frame.minY, width: width(forHeight: height), height: height
            )))

            // Afterwards only the size limits follow the height; macOS then
            // adjusts the width itself, so the window never jumps around.
            observations.append(scene.observe(\.effectiveGeometry, options: [.new]) { scene, _ in
                MainActor.assumeIsolated {
                    pinWidth(of: scene, toHeight: scene.effectiveGeometry.systemFrame.height)
                }
            })
        }
    }

    private static func width(forHeight height: CGFloat) -> CGFloat {
        (height * aspectRatio).rounded()
    }

    private static func pinWidth(of scene: UIWindowScene, toHeight height: CGFloat) {
        let width = width(forHeight: max(height, minimumHeight))
        guard scene.sizeRestrictions?.maximumSize.width != width else { return }
        scene.sizeRestrictions?.minimumSize = CGSize(width: width, height: minimumHeight)
        scene.sizeRestrictions?.maximumSize = CGSize(width: width, height: .greatestFiniteMagnitude)
    }
}

/// Lays the app out at iPhone size and scales it to fill the window, so the
/// interface grows and shrinks with the window like a zoomed phone screen.
struct PhoneCanvas<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            let size = PhoneShapedWindow.screenSize
            let scale = min(proxy.size.width / size.width, proxy.size.height / size.height)
            content
                // Room for the window's traffic-light buttons, like a phone's status bar.
                .safeAreaPadding(.top, 28)
                .frame(width: size.width, height: size.height)
                .clipped()
                .scaleEffect(scale)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(Theme.paper)
        .ignoresSafeArea()
    }
}
#endif

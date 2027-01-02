import SwiftUI

extension View {
    /// Reports the scrolling content's height so a sheet can open just tall enough for it.
    func reportsContentHeight(_ height: Binding<CGFloat>) -> some View {
        listSectionSpacing(.compact).onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, new in
            if new > 100, abs(height.wrappedValue - new) > 1 { height.wrappedValue = new }
        }
    }

    /// Only as tall as its content; longer content scrolls.
    func fitsContent(_ height: CGFloat) -> some View {
        presentationDetents([.height(max(height, 180) + 64)])
    }
}

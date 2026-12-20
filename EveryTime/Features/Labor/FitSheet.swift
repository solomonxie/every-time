import SwiftUI

extension View {
    /// Reports the scrolling content's height so a sheet can open just tall enough for it.
    func reportsContentHeight(_ height: Binding<CGFloat>) -> some View {
        onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, new in
            if abs(height.wrappedValue - new) > 1 { height.wrappedValue = new }
        }
    }

    func fitsContent(_ height: CGFloat) -> some View {
        presentationDetents([.height(height + 64), .large])
    }
}

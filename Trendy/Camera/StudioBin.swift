import SwiftUI

/// The bin that comes up while something on the photo is moved. Its lid opens over it, and what falls in makes it hop.
struct StudioBin: View {
    let open: Bool
    /// Counts what has fallen in.
    let swallowed: Int
    @State private var hop = false
    @State private var puff = false

    var body: some View {
        ZStack {
            Circle().fill(open ? Color.brand : Color.black.opacity(0.55))
                .overlay { Circle().strokeBorder(.white.opacity(0.2), lineWidth: 0.8) }
            VStack(spacing: 1.5) {
                VStack(spacing: 0) {
                    Capsule().frame(width: 7, height: 3)
                    Capsule().frame(width: 23, height: 3.5)
                }
                .rotationEffect(.degrees(open ? -38 : 0), anchor: .bottomLeading)
                .offset(y: open ? -3 : 0)
                BinBody().frame(width: 18, height: 19)
            }
            .foregroundStyle(.white)
            ForEach(0..<8, id: \.self) { number in
                let turn = Double(number) * .pi / 4
                Circle().fill(.white).frame(width: 6, height: 6)
                    .scaleEffect(puff ? 0.1 : 1)
                    .offset(x: cos(turn) * (puff ? 46 : 22), y: sin(turn) * (puff ? 46 : 22))
                    .opacity(puff ? 0 : swallowed > 0 && hop ? 0.9 : 0)
            }
        }
        .frame(width: 58, height: 58)
        .scaleEffect(x: hop ? 1.22 : open ? 1.14 : 1, y: hop ? 0.84 : open ? 1.14 : 1, anchor: .bottom)
        .animation(.spring(response: 0.28, dampingFraction: 0.55), value: open)
        .onChange(of: swallowed) { _, _ in
            puff = false
            withAnimation(.easeOut(duration: 0.09)) { hop = true }
            withAnimation(.easeOut(duration: 0.4).delay(0.05)) { puff = true }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.42).delay(0.1)) { hop = false }
        }
        .sensoryFeedback(.impact(weight: .heavy), trigger: swallowed)
        .accessibilityHidden(true)
    }
}

private struct BinBody: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - 2.2, y: rect.maxY - 2))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - 4.5, y: rect.maxY), control: CGPoint(x: rect.maxX - 2.4, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + 4.5, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX + 2.2, y: rect.maxY - 2), control: CGPoint(x: rect.minX + 2.4, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

import SwiftUI

struct VatExplorer: View {
    @Binding var moving: Bool
    let write: (WritingVat, Double) -> Void
    let close: () -> Void

    @State private var vat: WritingVat
    @State private var depth = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var displaySize = 52.0

    init(selected: WritingVat, moving: Binding<Bool>, write: @escaping (WritingVat, Double) -> Void,
         close: @escaping () -> Void) {
        _vat = State(initialValue: selected == .paper ? .indigo : selected)
        _moving = moving
        self.write = write
        self.close = close
    }

    private var pigment: VatColor { vat.color(at: depth) }
    private var ink: Color { pigment.prefersDarkInk ? .black : .white }

    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { viewport in
                descent(height: viewport.size.height)
                    .id(vat)
                    .accessibilityIdentifier("vatDescent")
            }
            footer
        }
        .foregroundStyle(ink)
        .background {
            VatCurrent(vat: vat, depth: depth, moving: moving)
                .ignoresSafeArea()
        }
    }

    @ViewBuilder private func descent(height: CGFloat) -> some View {
        if #available(iOS 18.0, *) {
            ScrollView {
                stations(height: height)
            }
            .onScrollGeometryChange(for: Double.self) { geometry in
                let offset = geometry.contentOffset.y + geometry.contentInsets.top
                let total = geometry.contentSize.height - geometry.containerSize.height
                    + geometry.contentInsets.top + geometry.contentInsets.bottom
                return Self.depthStep(offset: offset, travel: total)
            } action: { _, step in
                depth = step
            }
        } else {
            ScrollView {
                stations(height: height)
                    .onGeometryChange(for: Double.self) { content in
                        let frame = content.frame(in: .named("vatDescent"))
                        return Self.depthStep(offset: -frame.minY, travel: content.size.height - height)
                    } action: { step in
                        depth = step
                    }
            }
            .coordinateSpace(name: "vatDescent")
        }
    }

    private func stations(height: CGFloat) -> some View {
        VStack(spacing: 0) {
            surface.frame(minHeight: height)
            ForEach(Array(vat.stages.dropFirst().enumerated()), id: \.offset) { _, stage in
                station(stage.title, prompt: stage.prompt, height: height)
            }
        }
        .frame(maxWidth: .infinity)
    }

    nonisolated private static func depthStep(offset: CGFloat, travel: CGFloat) -> Double {
        let fraction = WritingVat.normalizedDepth(Double(offset / max(1, travel)))
        return (fraction * 160).rounded() / 160
    }

    private var header: some View {
        HStack {
            Text("Vats").font(.headline).accessibilityAddTraits(.isHeader)
            Spacer()
            Text("Depth \(Int((depth * 100).rounded()))%")
                .font(.caption.monospacedDigit())
                .accessibilityIdentifier("vatDepth")
            Button(action: close) {
                Image(systemName: "xmark")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close vats")
        }
        .padding(.leading, 24)
        .padding(.trailing, 10)
        .overlay(alignment: .bottom) { ink.opacity(0.24).frame(height: 1) }
    }

    private var surface: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Which vat are you opening?")
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { swatches }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 2) { swatches }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(vat.title)
                    .font(.system(size: displaySize, weight: .regular, design: .serif))
                    .accessibilityAddTraits(.isHeader)
                Text(vat.stages.first?.prompt ?? "")
                    .font(.title3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 20)

            Label("Scroll to descend", systemImage: "arrow.down")
                .font(.subheadline)
                .padding(.top, 24)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: 480, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var swatches: some View {
        ForEach([WritingVat.indigo, .weld, .walnut]) { choice in
            Button {
                guard vat != choice else { return }
                depth = 0
                vat = choice
            } label: {
                HStack(spacing: 6) {
                    Rectangle()
                        .fill(Color(vat: choice.color(at: 0.72)))
                        .overlay { Rectangle().strokeBorder(ink.opacity(0.42)) }
                        .frame(width: 12, height: 12)
                        .accessibilityHidden(true)
                    Text(choice.title).fixedSize()
                }
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 10)
                .frame(minWidth: 44, minHeight: 44)
                .background(ink.opacity(choice == vat ? 0.15 : 0.04), in: RoundedRectangle(cornerRadius: 4))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(choice == vat ? .isSelected : [])
            .accessibilityIdentifier("vat-\(choice.id)")
        }
    }

    private func station(_ title: String, prompt: String, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Rectangle().fill(ink.opacity(0.55)).frame(width: 26, height: 1)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(.largeTitle, design: .serif))
                .accessibilityAddTraits(.isHeader)
            Text(prompt)
                .font(.title3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 480, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.vertical, 36)
        .frame(maxWidth: .infinity, minHeight: height)
    }

    private var footer: some View {
        VStack(spacing: 3) {
            Button {
                write(vat, depth)
            } label: {
                Text("Write in \(vat.title)")
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(Color(vat: pigment))
                    .background(ink, in: RoundedRectangle(cornerRadius: 4))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("writeInVat")

            HStack(spacing: 14) {
                Button {
                    write(.paper, 0)
                } label: {
                    Text("Plain paper").frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("usePlainPaper")
                Spacer(minLength: 0)
                if !reduceMotion {
                    Button {
                        moving.toggle()
                    } label: {
                        Text(moving ? "Still" : "Resume motion").frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityHint(moving ? "Pause the current" : "Animate the current")
                    .accessibilityIdentifier("vatMotion")
                }
            }
            .font(.subheadline.weight(.medium))
            .buttonStyle(.plain)
        }
        .frame(maxWidth: 480)
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) { ink.opacity(0.24).frame(height: 1) }
    }
}

struct VatCurrent: View {
    let vat: WritingVat
    let depth: Double
    let moving: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var elapsed = 0.0
    @State private var startedAt: Date?

    var body: some View {
        let pigment = vat.color(at: depth)
        let active = moving && !reduceMotion && scenePhase == .active
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !active)) { frame in
            Canvas { context, size in
                let time = elapsed + (startedAt.map { max(0, frame.date.timeIntervalSince($0)) } ?? 0)
                let speed = vat == .walnut ? 0.038 : 0.070
                let phase = (time * speed).truncatingRemainder(dividingBy: 2 * .pi)
                let lift = vat == .weld ? -1.0 : 1.0
                let extent = Double(max(size.width, size.height))
                let centerX = Double(size.width) * 0.63
                let centerY = Double(size.height) * (0.53 - depth * 0.09)
                var wisps = Path()
                var threads = Path()

                for index in 0..<96 {
                    let seed = Double(index)
                    let radius = extent * (0.09 + (seed * 0.381966).truncatingRemainder(dividingBy: 1) * 0.67)
                    let angle = seed * 2.399963 + phase * lift
                    let span = 0.025 + (seed * 0.414214).truncatingRemainder(dividingBy: 1) * 0.22
                    func point(_ a: Double) -> CGPoint {
                        let eddy = radius * (1 + 0.17 * sin(3 * a + phase + radius / 77))
                        return CGPoint(x: centerX + eddy * cos(a + radius / 185),
                                       y: centerY + eddy * sin(a) * 0.71)
                    }
                    if index.isMultiple(of: 3) {
                        wisps.move(to: point(angle))
                        wisps.addQuadCurve(to: point(angle + span), control: point(angle + span * 0.49))
                    } else {
                        threads.move(to: point(angle))
                        threads.addQuadCurve(to: point(angle + span), control: point(angle + span * 0.49))
                    }
                }

                let light = Color.white.opacity(pigment.prefersDarkInk ? 0.36 : 0.32)
                let dark: Color = pigment.prefersDarkInk ? .black.opacity(0.23) : .black.opacity(0.28)
                context.stroke(wisps, with: .color(light), style: StrokeStyle(lineWidth: 2.3, lineCap: .round))
                context.stroke(threads, with: .color(dark), style: StrokeStyle(lineWidth: 1.15, lineCap: .round))
            }
        }
        .onChange(of: active, initial: true) { _, isActive in
            if isActive {
                startedAt = .now
            } else if let startedAt {
                elapsed += max(0, Date.now.timeIntervalSince(startedAt))
                self.startedAt = nil
            }
        }
        .background(Color(vat: pigment))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private extension Color {
    init(vat pigment: VatColor) {
        self.init(red: pigment.red, green: pigment.green, blue: pigment.blue)
    }
}

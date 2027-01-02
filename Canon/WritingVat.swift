import Foundation

enum WritingVat: String, CaseIterable, Identifiable {
    case paper, indigo, weld, walnut

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var stages: [(title: String, prompt: String)] {
        switch self {
        case .paper:
            []
        case .indigo:
            [
                ("The surface", "Begin with the thing you keep noticing."),
                ("Suspension", "Follow one detail farther than you meant to."),
                ("The turn", "What changes when you look at it from the other side?"),
                ("The blue", "Write the sentence you’ve been circling."),
                ("The grounds", "Stay with the part you can’t explain yet.")
            ]
        case .weld:
            [
                ("First light", "Put down everything that caught your eye."),
                ("The stems", "Let two unrelated things sit next to each other."),
                ("Extraction", "Pick one small thing and give it the whole page."),
                ("Gold", "What would you keep if you could carry only one line?"),
                ("The grounds", "Leave one question open for tomorrow.")
            ]
        case .walnut:
            [
                ("The husk", "Start with a place you remember by touch."),
                ("Steeping", "Write what was there before you arrived."),
                ("The stain", "Which detail has stayed with you longest?"),
                ("The grain", "Take out one sentence. Read what’s left."),
                ("The grounds", "Write one honest line and let it stand.")
            ]
        }
    }

    private var pigments: [VatColor] {
        let hex: [UInt32]
        switch self {
        case .paper: hex = [0xFAF9F6]
        case .indigo: hex = [0xD8C86D, 0x8D965C, 0x547B70, 0x365779, 0x162842]
        case .weld: hex = [0xEFE0A3, 0xCBAA50, 0x9A7F3D, 0x665738, 0x302A22]
        case .walnut: hex = [0xE1BEA4, 0xB58266, 0x865C50, 0x5D4240, 0x2E242A]
        }
        return hex.map(VatColor.init)
    }

    func color(at depth: Double) -> VatColor {
        let stops = pigments
        let progress = Self.normalizedDepth(depth) * Double(stops.count - 1)
        let lower = Int(progress)
        let upper = min(lower + 1, stops.count - 1)
        return stops[lower].mixed(with: stops[upper], amount: progress - Double(lower))
    }

    static func normalizedDepth(_ depth: Double) -> Double {
        depth.isFinite ? min(max(depth, 0), 1) : 0
    }
}

struct VatColor: Equatable {
    let red: Double
    let green: Double
    let blue: Double

    init(_ hex: UInt32) {
        red = Double((hex >> 16) & 255) / 255
        green = Double((hex >> 8) & 255) / 255
        blue = Double(hex & 255) / 255
    }

    private init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    func mixed(with other: VatColor, amount: Double) -> Self {
        Self(red: red + (other.red - red) * amount,
             green: green + (other.green - green) * amount,
             blue: blue + (other.blue - blue) * amount)
    }

    var prefersDarkInk: Bool {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        // At this point black and white have equal contrast against the pigment.
        return luminance >= 0.179
    }
}

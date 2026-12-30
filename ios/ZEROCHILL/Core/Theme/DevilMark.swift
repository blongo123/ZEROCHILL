import SwiftUI

/// The compact devil-face insignia used for the splash, onboarding and branding.
/// This is the minimal mark, not the full mascot character.
struct DevilMarkView: View {
    var tint: Color

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 100.0
            let ox = (size.width - 100.0 * scale) / 2.0
            let oy = (size.height - 100.0 * scale) / 2.0

            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: ox + x * scale, y: oy + y * scale)
            }

            // Face
            let faceRect = CGRect(
                x: ox + 20.0 * scale,
                y: oy + 30.0 * scale,
                width: 60.0 * scale,
                height: 56.0 * scale
            )
            context.fill(
                Path(roundedRect: faceRect, cornerRadius: 20.0 * scale, style: .continuous),
                with: .color(tint)
            )

            // Left horn
            var leftHorn = Path()
            leftHorn.move(to: point(24, 40))
            leftHorn.addQuadCurve(to: point(13, 9), control: point(17, 24))
            leftHorn.addQuadCurve(to: point(41, 32), control: point(26, 27))
            leftHorn.closeSubpath()
            context.fill(leftHorn, with: .color(tint))

            // Right horn
            var rightHorn = Path()
            rightHorn.move(to: point(76, 40))
            rightHorn.addQuadCurve(to: point(87, 9), control: point(83, 24))
            rightHorn.addQuadCurve(to: point(59, 32), control: point(74, 27))
            rightHorn.closeSubpath()
            context.fill(rightHorn, with: .color(tint))

            let ink = Color.black

            // X eye (left)
            var xStroke = Path()
            xStroke.move(to: point(31, 45))
            xStroke.addLine(to: point(43, 57))
            xStroke.move(to: point(43, 45))
            xStroke.addLine(to: point(31, 57))
            context.stroke(
                xStroke,
                with: .color(ink),
                style: StrokeStyle(lineWidth: 5.6 * scale, lineCap: .round)
            )

            // Angry eye (right)
            var angry = Path()
            angry.move(to: point(62, 51))
            angry.addLine(to: point(74, 57))
            context.stroke(
                angry,
                with: .color(ink),
                style: StrokeStyle(lineWidth: 6.0 * scale, lineCap: .round)
            )

            // Mouth
            let mouthRect = CGRect(
                x: ox + 34.0 * scale,
                y: oy + 66.0 * scale,
                width: 32.0 * scale,
                height: 12.0 * scale
            )
            context.fill(
                Path(roundedRect: mouthRect, cornerRadius: 5.0 * scale, style: .continuous),
                with: .color(ink)
            )

            // Teeth
            var teeth = Path()
            for index in 0..<5 {
                let x = 37.0 + Double(index) * 5.6
                teeth.move(to: point(CGFloat(x), 66))
                teeth.addLine(to: point(CGFloat(x + 2.4), 71))
                teeth.addLine(to: point(CGFloat(x + 4.8), 66))
                teeth.closeSubpath()
            }
            context.fill(teeth, with: .color(.white))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// ZERO in white, CHILL in the active accent.
struct ZeroChillWordmark: View {
    var size: CGFloat = 30
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        HStack(spacing: 0) {
            Text("ZERO")
                .foregroundStyle(theme.palette.textPrimary)
            Text("CHILL")
                .foregroundStyle(theme.palette.accent)
        }
        .font(.system(size: size, weight: .black, design: .rounded))
        .tracking(size * 0.03)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ZEROCHILL")
    }
}

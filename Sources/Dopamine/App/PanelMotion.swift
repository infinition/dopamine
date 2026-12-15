import SwiftUI
import QuartzCore

/// Parametres de mouvement partages entre le panneau et son contenu.
enum PanelMotion {
    struct Transition {
        let duration: TimeInterval
        let x1: Double
        let y1: Double
        let x2: Double
        let y2: Double

        var animation: Animation {
            .timingCurve(x1, y1, x2, y2, duration: duration)
        }

        var timingFunction: CAMediaTimingFunction {
            CAMediaTimingFunction(
                controlPoints: Float(x1),
                Float(y1),
                Float(x2),
                Float(y2)
            )
        }
    }

    static let tuck = Transition(duration: 0.55, x1: 0.40, y1: 0.0, x2: 0.24, y2: 1.0)
    static let untuck = Transition(duration: 0.60, x1: 0.28, y1: 0.0, x2: 0.20, y2: 1.0)
}

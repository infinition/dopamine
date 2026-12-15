import SwiftUI

/// Parametres de mouvement partages entre le panneau et son contenu.
enum PanelMotion {
    static let tuckResponse: Double = 0.64
    static let tuckDamping: Double = 0.90
    static let untuckResponse: Double = 0.70
    static let untuckDamping: Double = 0.82

    static var tuckAnimation: Animation {
        .spring(response: tuckResponse, dampingFraction: tuckDamping)
    }

    static var untuckAnimation: Animation {
        .spring(response: untuckResponse, dampingFraction: untuckDamping)
    }

    enum FrameSpring {
        case tuck
        case untuck

        var response: Double {
            switch self {
            case .tuck: return PanelMotion.tuckResponse
            case .untuck: return PanelMotion.untuckResponse
            }
        }

        var damping: Double {
            switch self {
            case .tuck: return PanelMotion.tuckDamping
            case .untuck: return PanelMotion.untuckDamping
            }
        }
    }
}

import Foundation
import TacitoCore

struct PermissionRow: Identifiable, Equatable {
    let id: String
    let name: String
    let symbol: String
    let purpose: String
    var state: PermissionState
    var note: String?
    var warning = false
    let settings: URL
}

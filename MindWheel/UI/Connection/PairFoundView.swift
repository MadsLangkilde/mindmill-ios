import MindWheelCore
import SwiftUI

/// Pairing with a Mac found nearby or on the tailnet: only the code the Mac shows is left to type.
struct PairFoundView: View {
    let name: String
    let hosts: [String]
    let port: Int
    let fingerprint: String

    var body: some View {
        PairingView(firstTime: false, start: PairingInvite(hosts: hosts, port: port, fingerprint: fingerprint, code: "", name: name))
    }
}

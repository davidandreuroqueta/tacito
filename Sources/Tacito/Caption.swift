import SwiftUI

struct Caption: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.label).tracking(0.55).foregroundStyle(Color.secondary)
            .padding(.top, 6).padding(.bottom, 2)
    }
}

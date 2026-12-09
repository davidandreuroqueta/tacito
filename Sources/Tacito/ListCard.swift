import SwiftUI

struct ListCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Brand.Radius.card - 4, style: .continuous).fill(Color.white))
            .overlay(
                RoundedRectangle(cornerRadius: Brand.Radius.card - 4, style: .continuous).strokeBorder(Color.border)
            )
            .clipShape(RoundedRectangle(cornerRadius: Brand.Radius.card - 4, style: .continuous))
    }
}

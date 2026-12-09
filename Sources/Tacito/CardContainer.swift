import SwiftUI

struct CardContainer<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 10)
            .background(RoundedRectangle(cornerRadius: Brand.Radius.card, style: .continuous).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: Brand.Radius.card, style: .continuous).strokeBorder(Color.border))
            .shadow(color: Color.ink.opacity(0.04), radius: 5, y: 2)
    }
}

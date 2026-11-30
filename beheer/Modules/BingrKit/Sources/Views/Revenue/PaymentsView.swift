import SwiftUI

/// Betalingen (indeling A): de controle op misgelopen betalingen, eerder een blok onderaan Omzet. Alleen-lezen, actie
/// `payments_check`; alleen aantallen en korte kenmerken.
struct PaymentsView: View {
    var body: some View {
        ScrollView {
            PaymentsCheckCard()
                .padding(16)
        }
        .screenBackground()
        .navigationTitle("Betalingen")
    }
}

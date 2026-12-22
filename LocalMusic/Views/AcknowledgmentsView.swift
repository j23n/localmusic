import SwiftUI

/// The licenses of the libraries in the app.
struct AcknowledgmentsView: View {
    private var text: String {
        Bundle.main.url(forResource: "Acknowledgments", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }

    var body: some View {
        ScrollView {
            Text(text)
                .font(.caption)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle("Acknowledgments")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

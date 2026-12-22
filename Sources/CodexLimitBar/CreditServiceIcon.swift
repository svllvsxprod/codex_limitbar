import SwiftUI

struct CreditServiceIcon: View {
    let service: CreditService
    private static let images: [CreditService: NSImage] = {
        let bundle = Bundle.main.bundleIdentifier == "local.svllvsx.codex-limitbar" ? Bundle.main : Bundle.module
        return Dictionary(uniqueKeysWithValues: CreditService.allCases.compactMap { service in
            if service == .openAIBilling { return (service, LimitBarIcon.image) }
            let ext = service == .vidiq ? "png" : "svg"
            guard let url = bundle.url(forResource: "service-" + service.rawValue, withExtension: ext),
                  let image = NSImage(contentsOf: url) else { return nil }
            return (service, image)
        })
    }()

    var body: some View {
        ZStack {
            Color.white
            if let image = Self.images[service] {
                Image(nsImage: image).resizable().scaledToFit()
                    .frame(width: 20, height: 20)
                    .foregroundStyle(.black)
                    // The official ElevenLabs SVG includes generous avatar margins.
                    .scaleEffect(service == .elevenLabs ? 2.4 : 1)
            }
        }
        .frame(width: 26, height: 26)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
    }
}

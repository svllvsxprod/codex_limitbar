import SwiftUI

struct CreditServiceIcon: View {
    let service: CreditService
    private static let images: [CreditService: NSImage] = {
        let bundle = Bundle.main.bundleIdentifier == "local.svllvsx.codex-limitbar" ? Bundle.main : Bundle.module
        return Dictionary(uniqueKeysWithValues: CreditService.allCases.compactMap { service in
            let ext = service == .vidiq ? "png" : "svg"
            guard let url = bundle.url(forResource: "service-" + service.rawValue, withExtension: ext),
                  let image = NSImage(contentsOf: url) else { return nil }
            return (service, image)
        })
    }()

    var body: some View {
        ZStack {
            (service == .tripoStudio ? Color(red: 0.12, green: 0.12, blue: 0.14) : Color.white)
            if let image = Self.images[service] {
                Image(nsImage: image).resizable().scaledToFit()
                    .frame(width: 20, height: 20)
                    // The official ElevenLabs SVG includes generous avatar margins.
                    .scaleEffect(service == .elevenLabs ? 2.4 : 1)
            }
        }
        .frame(width: 26, height: 26)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
    }
}

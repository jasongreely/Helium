import Cocoa
import UniformTypeIdentifiers

class ShareViewController: NSViewController {
    override var nibName: NSNib.Name? { "ShareViewController" }

    override func viewDidLoad() {
        super.viewDidLoad()
        guard let context = extensionContext,
              let item = context.inputItems.first as? NSExtensionItem,
              let attachment = item.attachments?.first,
              attachment.hasItemConformingToTypeIdentifier(UTType.url.identifier) else {
            extensionContext?.cancelRequest(withError: URLError(.badURL))
            return
        }

        attachment.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, error in
            // Keep the extension alive until the URL has been handed to the application.
            DispatchQueue.main.async {
                guard let url = item as? URL,
                      ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                      let heliumURL = URL(string: "helium://" + url.absoluteString) else {
                    context.cancelRequest(withError: error ?? URLError(.badURL))
                    return
                }
                if NSWorkspace.shared.open(heliumURL) {
                    context.completeRequest(returningItems: nil)
                } else {
                    context.cancelRequest(withError: URLError(.cannotOpenFile))
                }
            }
        }
    }
}

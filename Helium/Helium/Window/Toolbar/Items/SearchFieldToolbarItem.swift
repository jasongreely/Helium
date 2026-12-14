import Cocoa

class SearchFieldToolbarItem: NSSearchToolbarItem, NSSearchFieldDelegate {
    struct Model {
        var observeLocation: (@escaping (URL?) -> Void) -> NSKeyValueObservation
        var navigateWithSearchTerm: (String) -> Void
    }

    private var observation: NSKeyValueObservation?
    let model: Model

    init(model: Model) {
        self.model = model
        super.init(itemIdentifier: .searchField)
        preferredWidthForSearchField = 320
        visibilityPriority = .high
        let searchField = self.searchField
        searchField.delegate = self
        searchField.target = self
        searchField.action = #selector(navigate)
        searchField.placeholderString = "Enter website address"
        searchField.sendsWholeSearchString = true
        (searchField.cell as? NSSearchFieldCell)?.cancelButtonCell = nil
        searchField.setAccessibilityLabel("Website address")
        searchField.cell?.isScrollable = true
        observation = model.observeLocation { [weak searchField] url in
            searchField?.stringValue = url?.absoluteString ?? ""
        }
    }

    @objc func navigate(_ searchField: NSSearchField) {
        model.navigateWithSearchTerm(searchField.stringValue)
    }
}

extension NSToolbarItem.Identifier {
    static let searchField = NSToolbarItem.Identifier("searchField")
}

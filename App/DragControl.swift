// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI
import UIKit

/// TEMPORARY: the same system drag in a normal app window, to tell the keyboard extension apart from the test's finger.
final class DragControl: UITableViewController, UITableViewDragDelegate, UITableViewDropDelegate {
    var items = ["alpha", "bravo", "charlie", "delta"], log: [String] = []
    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
        tableView.dragDelegate = self; tableView.dropDelegate = self; tableView.dragInteractionEnabled = true
        show()
    }
    func show() { let l = UILabel(); l.numberOfLines = 0; l.accessibilityIdentifier = "control"; l.text = items.joined(separator: ",") + " | " + log.joined(separator: ","); l.frame = CGRect(x: 0, y: 0, width: 300, height: 120); tableView.tableHeaderView = l }
    override func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int { items.count }
    override func tableView(_ t: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell { let c = t.dequeueReusableCell(withIdentifier: "c", for: ip); c.textLabel?.text = items[ip.row]; return c }
    func tableView(_ t: UITableView, itemsForBeginning session: UIDragSession, at ip: IndexPath) -> [UIDragItem] { log.append("itemsForBeginning"); let i = UIDragItem(itemProvider: NSItemProvider()); i.localObject = ip.row; return [i] }
    func tableView(_ t: UITableView, dropSessionDidUpdate session: UIDropSession, withDestinationIndexPath d: IndexPath?) -> UITableViewDropProposal { UITableViewDropProposal(operation: .move, intent: .insertAtDestinationIndexPath) }
    func tableView(_ t: UITableView, performDropWith c: UITableViewDropCoordinator) {
        guard let s = c.items.first?.sourceIndexPath?.row else { return }
        var r = c.destinationIndexPath?.row ?? items.count; if s < r { r -= 1 }
        let x = items.remove(at: s); items.insert(x, at: min(r, items.count)); log.append("performDrop"); t.reloadData(); show()
    }
}
struct DragControlView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> DragControl { DragControl(style: .plain) }
    func updateUIViewController(_ v: DragControl, context: Context) {}
}

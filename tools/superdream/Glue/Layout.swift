import Foundation
struct Layout {
  enum Mode { case field, book, table, portrait }
  let screen, deck: CGRect
  let mode: Mode
  init(_ bounds: CGRect, division: CGRect?, classic: Bool) {
    if let r = division, r.height > r.width {
      mode = .book
      screen = CGRect(x: 0, y: 0, width: r.minX, height: bounds.height)
      deck = CGRect(x: r.maxX, y: 0, width: bounds.width - r.maxX, height: bounds.height)
    } else if let r = division {
      mode = .table
      screen = CGRect(x: 0, y: 0, width: bounds.width, height: r.minY)
      deck = CGRect(x: 0, y: r.maxY, width: bounds.width, height: bounds.height - r.maxY)
    } else if bounds.height > bounds.width * 1.34 {
      mode = .portrait
      let cut = classic ? bounds.height * 0.59 : bounds.height - min(242, bounds.height * 0.29)
      screen = CGRect(x: 0, y: 0, width: bounds.width, height: cut)
      deck = CGRect(x: 0, y: cut, width: bounds.width, height: bounds.height - cut)
    } else {
      mode = .field
      screen = bounds
      deck = bounds
    }
  }
}

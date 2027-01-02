import Foundation
// CartridgeText.h offers these through Objective-C; the same, straight from its C function.
func cartridgeText(_ address: UInt32, until stop: UInt8 = 0xff) -> String {
  var buffer = [UInt8](repeating: 0, count: 192)
  let n = Int(portMenuText(address, stop, &buffer, UInt32(buffer.count)))
  return n > 0 ? String(decoding: buffer[0..<n], as: UTF8.self) : ""
}

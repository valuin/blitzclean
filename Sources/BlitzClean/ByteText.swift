import Foundation

enum ByteText {
  static func capacity(_ bytes: UInt64) -> String {
    guard bytes >= 1_000_000_000_000 else { return compact(bytes) }
    return (Double(bytes) / 1_000_000_000_000).formatted(.number.precision(.fractionLength(0...2)))
      + " TB"
  }

  static func compact(_ bytes: UInt64) -> String {
    format((bytes: bytes, fractionDigits: 0))
  }

  /// One decimal from 1 GB up; smaller sizes are whole numbers.
  static func full(_ bytes: UInt64) -> String {
    format((bytes: bytes, fractionDigits: 1))
  }

  private static func format(_ input: (bytes: UInt64, fractionDigits: Int)) -> String {
    let gigabytes = Double(input.bytes) / 1_000_000_000

    if gigabytes >= 1 {
      return gigabytes.formatted(
        .number.precision(.fractionLength(input.fractionDigits))
      ) + " GB"
    }

    if input.bytes < 1_000 { return "\(input.bytes) B" }
    if input.bytes < 1_000_000 {
      return (Double(input.bytes) / 1_000).formatted(.number.precision(.fractionLength(0))) + " KB"
    }
    return (Double(input.bytes) / 1_000_000).formatted(.number.precision(.fractionLength(0)))
      + " MB"
  }
}

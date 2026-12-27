import Foundation
import os

/// Turns messages into lines of JSON and back.
///
/// Every message is one line: JSON never contains a raw line feed, so the line feed after it ends
/// the message. Every message carries the version of the protocol, and only the same version is
/// understood.
enum MessageCoding {
  /// The version of the protocol this module speaks.
  static let version = 2

  /// The longest request, line feed excluded: one with the largest patch, whose bytes take a
  /// third more in Base64, and room for the rest of the message.
  static let maximumRequestLength = SessionRequest.Patch.maximumByteCount / 3 * 4 + (1 << 20)

  /// The line feed that ends every message.
  static let lineFeed = UInt8(ascii: "\n")

  /// Encodes a message as one line, including the line feed that ends it.
  static func line(for message: some Encodable) -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    do {
      var line = try encoder.encode(message)
      line.append(lineFeed)
      return line
    } catch {
      // The messages are types of this module that write strings, whole numbers and flags,
      // dates as text and the bytes of patches as Base64, which JSON always takes; no type says
      // that a value encodes.
      preconditionFailure("A session message failed to encode: \(error)")
    }
  }

  /// Encodes a message as one line together with the copy of Seamerge that sends it, under `key`,
  /// including the line feed that ends it; without a copy, as the message alone.
  static func line(
    for message: some Encodable, sentBy copy: SeamergeCopy?, as key: SenderKey
  ) -> Data {
    line(for: SentMessage(message: message, sender: copy, key: key))
  }

  /// Decodes a message and the copy of Seamerge that sent it, under `key`, from a line without
  /// its line feed, in one pass over the line.
  ///
  /// The copy is `nil` if the line names none, as a line of an earlier copy does, or none that
  /// can be read; the message counts all the same.
  ///
  /// - Throws: As ``decode(_:from:)`` for the message.
  static func decode<Message: Decodable>(
    _ type: Message.Type, sentFrom line: Data, as key: SenderKey
  ) throws(SessionError) -> (message: Message, sender: SeamergeCopy?) {
    do {
      let sent = try JSONDecoder().decode(Sent<Message>.self, from: line, configuration: key)
      return (sent.message, sent.sender)
    } catch let error as SessionError {
      throw error
    } catch {
      throw .malformedMessage(String(describing: error))
    }
  }

  /// Decodes a message from a line without its line feed.
  ///
  /// - Throws: ``SessionError/unsupportedVersion(_:)`` if the line is a message of another version,
  ///   ``SessionError/malformedMessage(_:)`` if it is not a message of the expected type.
  static func decode<Message: Decodable>(
    _ type: Message.Type, from line: Data
  ) throws(SessionError) -> Message {
    do {
      return try JSONDecoder().decode(type, from: line)
    } catch let error as SessionError {
      throw error
    } catch {
      throw .malformedMessage(String(describing: error))
    }
  }

  /// Reads the version of a message and throws if it is not the version of this module.
  static func checkVersion<Key>(
    in container: KeyedDecodingContainer<Key>, forKey key: Key
  ) throws {
    let found = try container.decode(Int.self, forKey: key)
    guard found == version else { throw SessionError.unsupportedVersion(found) }
  }
}

extension KeyedEncodingContainer {
  /// Encodes a file URL as its path.
  mutating func encodeFileURL(_ url: URL, forKey key: Key) throws {
    try encode(url.path(percentEncoded: false), forKey: key)
  }

  /// Encodes a file URL as its path if it is not `nil`.
  mutating func encodeFileURLIfPresent(_ url: URL?, forKey key: Key) throws {
    guard let url else { return }
    try encodeFileURL(url, forKey: key)
  }
}

extension KeyedDecodingContainer {
  /// Decodes a file URL from an absolute path.
  func decodeFileURL(forKey key: Key) throws -> URL {
    let path = try decode(String.self, forKey: key)
    guard path.hasPrefix("/") else {
      throw DecodingError.dataCorruptedError(
        forKey: key, in: self, debugDescription: "\(path) is not an absolute path.")
    }
    return URL(filePath: path)
  }

  /// Decodes a file URL from an absolute path, or `nil` if there is none.
  func decodeFileURLIfPresent(forKey key: Key) throws -> URL? {
    try contains(key) ? decodeFileURL(forKey: key) : nil
  }

  /// Decodes file URLs from an array of absolute paths, or `nil` if there is none.
  func decodeFileURLsIfPresent(forKey key: Key) throws -> [URL]? {
    guard let paths = try decodeIfPresent([String].self, forKey: key) else { return nil }
    guard paths.allSatisfy({ $0.hasPrefix("/") }) else {
      throw DecodingError.dataCorruptedError(
        forKey: key, in: self, debugDescription: "Not every path is absolute.")
    }
    return paths.map { URL(filePath: $0, directoryHint: .notDirectory) }
  }
}

/// The key under which a message names the copy of Seamerge that sent it: the command-line tool
/// names itself in its request, the app in each of its events.
enum SenderKey: String, CodingKey, Sendable {
  case tool, app
}

/// A message with the copy of Seamerge that sends it, encoded as one object: the keys of the
/// message and, next to them, the copy.
private struct SentMessage<Message: Encodable>: Encodable {
  let message: Message
  let sender: SeamergeCopy?
  let key: SenderKey

  func encode(to encoder: any Encoder) throws {
    try message.encode(to: encoder)
    var container = encoder.container(keyedBy: SenderKey.self)
    try container.encodeIfPresent(sender, forKey: key)
  }
}

/// A message with the copy of Seamerge that a key names next to it, both read from the same
/// object.
private struct Sent<Message: Decodable>: DecodableWithConfiguration {
  let message: Message
  let sender: SeamergeCopy?

  init(from decoder: any Decoder, configuration key: SenderKey) throws {
    message = try Message(from: decoder)
    do {
      sender = try decoder.container(keyedBy: SenderKey.self).decodeIfPresent(
        SeamergeCopy.self, forKey: key)
    } catch {
      Logger.sessionIPC.error("A message names its sender unreadably: \(String(describing: error))")
      sender = nil
    }
  }
}

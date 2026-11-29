import Foundation
import Security

public protocol RemoteTokenStore: Sendable {
  func token(for profileID: String) throws -> String?
  func save(_ token: String, for profileID: String) throws
  func deleteToken(for profileID: String) throws
}

public enum RemoteTokenStoreError: Error, Sendable, Equatable {
  case keychainStatus(Int32)
  case invalidTokenEncoding
}

public struct KeychainRemoteTokenStore: RemoteTokenStore {
  private let bundleIdentifier: String

  public init(bundleIdentifier: String = Bundle.main.bundleIdentifier ?? "UsiShogi") {
    self.bundleIdentifier = bundleIdentifier
  }

  public func token(for profileID: String) throws -> String? {
    var query = baseQuery(profileID: profileID)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess else { throw RemoteTokenStoreError.keychainStatus(status) }
    guard let data = result as? Data, let token = String(data: data, encoding: .utf8) else {
      throw RemoteTokenStoreError.invalidTokenEncoding
    }
    return token
  }

  public func save(_ token: String, for profileID: String) throws {
    let query = baseQuery(profileID: profileID)
    let data = Data(token.utf8)
    let updateStatus = SecItemUpdate(
      query as CFDictionary,
      [kSecValueData as String: data] as CFDictionary
    )
    if updateStatus == errSecSuccess { return }
    guard updateStatus == errSecItemNotFound else {
      throw RemoteTokenStoreError.keychainStatus(updateStatus)
    }
    var item = query
    item[kSecValueData as String] = data
    let addStatus = SecItemAdd(item as CFDictionary, nil)
    guard addStatus == errSecSuccess else { throw RemoteTokenStoreError.keychainStatus(addStatus) }
  }

  public func deleteToken(for profileID: String) throws {
    let status = SecItemDelete(baseQuery(profileID: profileID) as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw RemoteTokenStoreError.keychainStatus(status)
    }
  }

  private func baseQuery(profileID: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "\(bundleIdentifier).\(profileID)",
      kSecAttrAccount as String: "remote-engine-token",
    ]
  }
}

public final class InMemoryRemoteTokenStore: RemoteTokenStore, @unchecked Sendable {
  private let lock = NSLock()
  private var tokens: [String: String] = [:]

  public init() {}

  public func token(for profileID: String) throws -> String? {
    lock.lock()
    defer { lock.unlock() }
    return tokens[profileID]
  }

  public func save(_ token: String, for profileID: String) throws {
    lock.lock()
    defer { lock.unlock() }
    tokens[profileID] = token
  }

  public func deleteToken(for profileID: String) throws {
    lock.lock()
    defer { lock.unlock() }
    tokens.removeValue(forKey: profileID)
  }
}

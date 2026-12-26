////===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftCypher open source project
//
// Copyright (c) 2026 Szabolcs Tóth and the SwiftCypher project authors
// Licensed under MIT License
//
// See LICENSE for license information
// See CONTRIBUTORS.md for the list of SwiftCypher project authors
//
// SPDX-License-Identifier: MIT License
//
//===----------------------------------------------------------------------===//

import Configuration
import Foundation
import Logging
import Testing

@testable import SwiftCypher

struct SwiftCypherTests {
  let reader: ConfigReader

  init() async throws {
    reader = try await ConfigReader(providers: [
      CommandLineArgumentsProvider(),
      EnvironmentVariablesProvider(),
      EnvironmentVariablesProvider(environmentFilePath: ".env", allowMissing: true),
    ])
  }

  @Test("Client connects to local database.")
  func localDatabaseConnectionTest() async throws {
    guard let username = reader.string(forKey: "USERNAME"),
      let password = reader.string(forKey: "PASSWORD")
    else { throw SwiftCypherError.missingCredentials }

    let database = reader.string(forKey: "DATABASE") ?? "neo4j"

    let client = try await SwiftCypherClient.connect(
      service: .localhost(database: database),
      username: username,
      password: password
    )

    let response = try await client.runQuery(request: QueryRequest(statement: "MATCH (n) RETURN n LIMIT 1"))
    #expect(response.fields.isEmpty == false)
  }

  @Test("Client connects to local database using Credential.")
  func localDatabaseCredentialTest() async throws {
    guard let username = reader.string(forKey: "USERNAME"),
      let password = reader.string(forKey: "PASSWORD")
    else { throw SwiftCypherError.missingCredentials }

    let database = reader.string(forKey: "DATABASE") ?? "neo4j"

    let client = try await SwiftCypherClient.connect(
      service: .localhost(database: database),
      credential: .basic(username: username, password: password)
    )

    let response = try await client.runQuery(request: QueryRequest(statement: "MATCH (n) RETURN n LIMIT 1"))
    #expect(response.fields.isEmpty == false)
  }

  @Test("Creates a Person node in local database.")
  func localDatabaseCreatePersonTest() async throws {
    guard let username = reader.string(forKey: "USERNAME"),
      let password = reader.string(forKey: "PASSWORD")
    else { throw SwiftCypherError.missingCredentials }

    let database = reader.string(forKey: "DATABASE") ?? "neo4j"

    let client = try await SwiftCypherClient.connect(
      service: .localhost(database: database),
      username: username,
      password: password
    )

    let personId = UUID().uuidString

    let response = try await client.runQuery(
      request: QueryRequest(
        statement: "CREATE (n:Person {name: $name, person_id: $person_id, created_at: $created_at}) RETURN n",
        parameters: [
          "name": .string("Szabolcs"),
          "person_id": .string(personId),
          "created_at": .date("2026-04-22"),
        ]
      )
    )

    let node = response.rows.first?["n"]?.nodeValue
    #expect(node?.properties["name"]?.stringValue == "Szabolcs")
    #expect(node?.properties["person_id"]?.stringValue == personId)
    #expect(node?.properties["created_at"]?.dateValue == "2026-04-22")
  }

  @Test("Read-only impersonated user cannot write.")
  func impersonatedReadOnlyUserWriteTest() async throws {
    guard let username = reader.string(forKey: "USERNAME"),
      let password = reader.string(forKey: "PASSWORD")
    else { throw SwiftCypherError.missingCredentials }

    let database = reader.string(forKey: "DATABASE") ?? "neo4j"

    let client = try await SwiftCypherClient.connect(
      service: .localhost(database: database),
      username: username,
      password: password
    )

    await #expect(throws: SwiftCypherError.self) {
      _ = try await client.runQuery(
        request: QueryRequest(
          statement: "CREATE (n:Person {name: $name})",
          parameters: ["name": .string("ShouldFail")],
          impersonatedUser: "szabolcs"
        )
      )
    }
  }
}

// MARK: - Request body encoding

@Suite struct QueryRequestEncodingTests {
  /// Neo4j's Query API rejects typed parameters (400 Request.Invalid) unless `$type` precedes `_value`.
  @Test func typedParameterPutsTypeBeforeValue() throws {
    let body = String(decoding: try QueryRequest(statement: "RETURN $id", parameters: ["id": .string("x")]).encodedBody(), as: UTF8.self)
    let type = try #require(body.range(of: "\"$type\""))
    let value = try #require(body.range(of: "\"_value\""))
    #expect(type.lowerBound < value.lowerBound)
  }

  @Test func nestedTypedValuesPutTypeBeforeValue() throws {
    let body = String(decoding: try QueryRequest(
      statement: "RETURN $m",
      parameters: ["m": .map(["a": .int(1), "b": .list([.bool(true), .string("s")])])]
    ).encodedBody(), as: UTF8.self)
    var searchStart = body.startIndex
    while let value = body.range(of: "\"_value\"", range: searchStart..<body.endIndex) {
      let type = try #require(body.range(of: "\"$type\"", options: .backwards, range: body.startIndex..<value.lowerBound))
      #expect(type.lowerBound < value.lowerBound)
      searchStart = value.upperBound
    }
  }
}

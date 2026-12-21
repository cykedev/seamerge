extension LanguageSample {
  static let graphQL = LanguageSample(
    language: "GraphQL", fileName: "schema.graphql",
    annotated: ###"""
      «c:# The schema»
      type Query {
        user(id: ID!): User
        users(first: Int = «n:10»): [User!]! @deprecated(reason: «s:"Use \"search\""»)
      }

      «s:"""»
      «s:A person with an "account" and # no comment.»
      «s:"""»
      type User «k:implements» Node {
        id: ID!
      }

      query GetUser($id: ID!, $withName: Boolean = «k:false») {
        user(id: $id) {
          ...UserFields
          name @include(if: $withName)
        }
      }

      «k:fragment» UserFields on User { id }
      """###)
}

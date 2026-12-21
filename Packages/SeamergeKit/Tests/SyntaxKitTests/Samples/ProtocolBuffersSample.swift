extension LanguageSample {
  static let protocolBuffers = LanguageSample(
    language: "Protocol Buffers", fileName: "user.proto",
    annotated: ###"""
      «k:syntax» = «s:"proto3"»;

      «k:package» demo.v1;

      «k:import» «s:'google/protobuf/timestamp.proto'»;

      «c:/* A user of the service.»
      «c:   Fields are numbered. */»
      «k:message» User {
        «k:string» name = «n:1»; «c:// display name»
        «k:repeated» «k:string» emails = «n:2»;
        «k:map»<«k:string», «k:int64»> scores = «n:3»;
        «k:oneof» contact {
          «k:string» phone = «n:4»;
        }
        «k:reserved» «n:5» to «n:9», «n:15» to max;
        «k:optional» «k:double» ratio = «n:10» [deprecated = «k:true»];
      }

      «k:service» Users {
        «k:rpc» Get(GetRequest) «k:returns» (stream User);
      }
      """###)
}

extension LanguageSample {
  static let javaProperties = LanguageSample(
    language: "Java Properties", fileName: "application.properties",
    annotated: ###"""
      «c:# Server»
      server.port=«n:8080»
      server.ssl.enabled=«k:true»
      spring.datasource.url=jdbc:postgresql://localhost:5432/app
      greeting=Hello, "World"
      message.welcome=Don't panic
      theme.color=#336699
      «c:! Another comment»
      issue.title=Item #1 fixed !
      app.ratio = «n:0.5»
      """###)
}

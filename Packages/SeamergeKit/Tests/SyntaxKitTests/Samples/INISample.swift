extension LanguageSample {
  static let ini = LanguageSample(
    language: "INI", fileName: "settings.ini",
    annotated: ###"""
      «c:; Application settings»
      [server]
      host = example.org
      port = «n:8080»
      secure = «k:true»
      name = «s:"Main server"» ; no comment after a value
      title = Don't panic
      color=#336699

        «c:# An indented comment»
      [paths]
      data = /var/lib/app
      ratio = «n:0.75»
      debug = «k:off»
      """###)
}

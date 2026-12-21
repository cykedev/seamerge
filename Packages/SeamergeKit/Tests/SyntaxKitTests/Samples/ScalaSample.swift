extension LanguageSample {
  static let scala = LanguageSample(
    language: "Scala", fileName: "Example.scala",
    annotated: ###"""
      «k:package» demo

      «c:/* Outer /* inner */ still a comment */»
      «k:case» «k:class» Point(x: Int, y: Int = «n:0»)

      «k:object» Geometry «k:extends» App:
        «k:val» letter = «s:'a'»
        «k:val» symbol = 'tick «c:// a symbol, no character literal»
        «k:def» describe(p: Point): String = «s:s"Point ${»p.x«s:} at $where"»
        «k:val» raw = «s:"""No \n escape»
      «s:  and "quotes" over lines"""»
        «k:def» area(r: Double): Double = «n:3.14» * r * r
        «k:given» Ordering[Int] = Ordering.Int
      """###)
}

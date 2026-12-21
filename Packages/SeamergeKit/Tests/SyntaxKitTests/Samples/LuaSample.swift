extension LanguageSample {
  static let lua = LanguageSample(
    language: "Lua", fileName: "init.lua",
    annotated: ###"""
      «c:#!/usr/bin/env lua»
      «c:--[[ Configuration,»
      «c:local x = 1 if then: all comment»
      «c:]]» «k:local» M = {}
      «c:--[==[ A comment with ]] inside»
      «c:]==]»
      «c:---[[ three hyphens make a line comment»

      «k:local» «k:function» greet(name, count)
        «k:local» text = «s:"Hello, "» .. name .. «s:'\'s turn'»
        «k:for» i = «n:1», count «k:do»
          print(text, i * «n:0x10», «n:1.5e3»)
        «k:end»
        «k:return» «k:nil»
      «k:end»

      M.help = «s:[==[»
      «s:Long string with ]] and "quotes"»
      «s:]==]»
      M.short = «s:[[one line]]» «c:-- trailing comment»
      «k:return» M
      """###)
}

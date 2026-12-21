extension LanguageSample {
  static let groovy = LanguageSample(
    language: "Groovy", fileName: "release.groovy",
    annotated: ###"""
      «c:#!/usr/bin/env groovy»
      «c:// Gradle-style build logic»
      plugins {
        id «s:'java'»
      }

      «k:def» version = «s:"1.${»minor«s:}.0"»
      «k:def» notes = «s:'''Multi-line»
      «s:with 'quotes' and ${no} interpolation'''»
      «k:def» pattern = «s:$/a/b ${»name«s:} \d+/$»
      «c:/* block»
      «c:   comment */»
      dependencies {
        implementation «s:"org.example:lib:${»version«s:}"»
      }
      «k:if» (count > «n:10_000») { println «s:"big"» }
      """###)
}

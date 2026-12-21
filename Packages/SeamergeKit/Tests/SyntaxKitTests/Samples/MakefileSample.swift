extension LanguageSample {
  static let makefile = LanguageSample(
    language: "Makefile", fileName: "Makefile",
    annotated: ###"""
      «c:# Build settings»
      CC ?= clang
      CFLAGS := -O2 -Wall «c:# optimize»
      VERSION = «n:1.4»
      «k:include» config.mk
      -«k:include» local.mk

      «k:ifeq» ($(OS),Windows_NT)
        EXE := .exe
      «k:else»
        EXE :=
      «k:endif»

      «k:define» banner
      @echo «s:"Building $(VERSION)"»
      «k:endef»

      app$(EXE): main.o util.o
      	$(CC) $(CFLAGS) -o $@ $^ «c:# link»
      	@echo «s:'done: $@'»

      «k:export» PATH
      .PHONY: all clean
      """###)
}

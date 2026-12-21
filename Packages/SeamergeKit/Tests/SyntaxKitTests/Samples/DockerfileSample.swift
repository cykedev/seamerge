extension LanguageSample {
  static let dockerfile = LanguageSample(
    language: "Dockerfile", fileName: "Dockerfile",
    annotated: ###"""
      «c:# syntax=docker/dockerfile:1»
      «k:FROM» golang:«n:1.23» «k:AS» build
      «k:ARG» VERSION=«n:1.0»
      «k:ENV» GOFLAGS=«s:"-mod=vendor"» PATH=$PATH:/go/bin
      «k:WORKDIR» /src
      «k:COPY» --from=build /src/app /usr/local/bin/app
      «k:RUN» apt-get update && apt-get install -y curl \
          «c:# a comment inside the command»
          && rm -rf /var/lib/apt/lists/*
      «k:RUN» «s:<<EOF»
      «s:echo "from a here document" # and no comment»
      «s:EOF»
      «k:USER» app
      «k:LABEL» description=«s:"web"» # an argument, no comment
      «k:EXPOSE» «n:8080»
      «k:CMD» [«s:"app"», «s:'--port=8080'»]
      """###)
}

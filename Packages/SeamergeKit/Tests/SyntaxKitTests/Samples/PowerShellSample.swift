extension LanguageSample {
  static let powerShell = LanguageSample(
    language: "PowerShell", fileName: "Deploy.ps1",
    annotated: ###"""
      «c:#Requires -Version 7»
      «c:<# Block comment»
      «c:   over lines #>»
      «k:function» Get-Greeting {
        «k:param»([string]$Name, [int]$Count = «n:3»)
        «k:foreach» ($i «k:in» «n:1»..$Count) {
          Write-Output «s:"Hello, $(»$Name.ToUpper()«s:) ""quoted"""»
        }
        Get-ChildItem -Filter «s:'*.log'» | ForEach-Object { $_.Name }
        $text = «s:@"»
      «s:Here-string with "quotes" and $(»Get-Date«s:)»
      «s:"@»
        «k:If» ($Count -gt «n:0») { «k:return» «s:'it''s done'» }
      }
      """###)
}

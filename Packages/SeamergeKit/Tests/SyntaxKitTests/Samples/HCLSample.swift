extension LanguageSample {
  static let hcl = LanguageSample(
    language: "HCL", fileName: "main.tf",
    annotated: ###"""
      «c:# Network»
      terraform {
        required_version = «s:">= 1.6"»
      }

      «c:// Inputs»
      variable «s:"region"» {
        type    = string
        default = «s:"eu-central-1"»
      }

      «c:/* Resources»
      «c:   below */»
      resource «s:"aws_instance"» «s:"web"» {
        count     = var.enabled ? «n:2» : «n:0»
        ami       = data.aws_ami.ubuntu.id
        tags      = { Name = «s:"web-${»count.index«s:}"» }
        user_data = «s:<<-EOT»
      «s:    #!/bin/bash»
      «s:    echo "${var.message}"»
      «s:  EOT»
        names = [«k:for» s «k:in» var.list : upper(s) «k:if» s != «k:null»]
        motd  = «s:"%{» «k:for» n «k:in» var.names «s:}${»n«s:} %{» «k:endfor» «s:}"»
      }
      """###)
}

extension LanguageSample {
  static let dart = LanguageSample(
    language: "Dart", fileName: "main.dart",
    annotated: ###"""
      «c:#!/usr/bin/env dart»
      «k:import» «s:'package:flutter/material.dart'»;

      «c:/* Outer /* inner */ still a comment */»
      «k:class» Counter «k:extends» StatelessWidget {
        «k:final» int count;
        «k:const» Counter({«k:super».key, «k:required» «k:this».count});

        «c:/// Builds the label.»
        String «k:get» label => «s:'Count: ${»count + «n:1»«s:} of $total'»;
        «k:final» path = «s:r'C:\no\escape'»;
        «k:final» poem = «s:"""»
      «s:Lines with 'quotes' and ${»name«s:}»
      «s:"""»;

        Future<«k:void»> load() «k:async» {
          «k:await» Future.delayed(Duration(milliseconds: «n:0x1F»));
          Theme.of(context);
        }
      }
      """###)
}

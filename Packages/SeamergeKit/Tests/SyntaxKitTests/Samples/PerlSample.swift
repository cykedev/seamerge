extension LanguageSample {
  static let perl = LanguageSample(
    language: "Perl", fileName: "tool.pl",
    annotated: ###"""
      «c:#!/usr/bin/perl»
      «k:use» strict;
      «k:use» warnings;

      «k:my» $count = «n:1_000»;
      «k:my» @items = («s:"a"», «s:'b'»);
      «k:my» $last = $#items; «c:# $# is no comment»
      «k:sub» greet {
        «k:my» ($name) = @_;
        «k:return» «s:"Hello, $name\n"» «k:unless» $name «k:eq» «s:''»;
        print «s:<<"END"»;
      «s:Here document with 'quotes'»
      «s:END»
      }

      «c:=pod»
      «c:A block of documentation, with my and if»
      «c:=cut»

      «k:__END__»
      """###)
}

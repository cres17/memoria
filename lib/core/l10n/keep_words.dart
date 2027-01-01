import 'package:flutter/widgets.dart' show StringCharacters;

/// 한글은 아무 글자에서나 줄이 바뀐다. 낱말 안에서는 끊기지 않게 글자 사이에
/// 보이지 않는 이음표(U+2060)를 넣어 띄어쓰기에서만 줄을 바꾼다.
///
/// 글자를 바꾸므로 화면 낭독기가 읽을 이름에는 원래 글을 따로 준다.
String keepWords(String text) =>
    text.split(' ').map((word) => word.characters.join('\u2060')).join(' ');

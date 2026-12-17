/// One spelling for names that services write differently: «Оксимирон» and
/// «Oxxxymiron», «Скриптонит» and «Skriptonit», «РНАRАОН» typed with
/// Cyrillic letters and «PHARAOH». Only for comparing, never for showing.
library;

/// Cyrillic letters that look like Latin ones.
const _asLatin = {
  'а': 'a',
  'в': 'b',
  'е': 'e',
  'ё': 'e',
  'к': 'k',
  'м': 'm',
  'н': 'h',
  'о': 'o',
  'р': 'p',
  'с': 'c',
  'т': 't',
  'у': 'y',
  'х': 'x',
  'і': 'i',
};

/// Latin letters that look like Cyrillic ones.
const _asCyrillic = {
  'a': 'а',
  'b': 'в',
  'c': 'с',
  'e': 'е',
  'h': 'н',
  'i': 'і',
  'k': 'к',
  'm': 'м',
  'o': 'о',
  'p': 'р',
  't': 'т',
  'x': 'х',
  'y': 'у',
};

const _translit = {
  'а': 'a',
  'б': 'b',
  'в': 'v',
  'г': 'g',
  'д': 'd',
  'е': 'e',
  'ё': 'e',
  'ж': 'zh',
  'з': 'z',
  'и': 'i',
  'й': 'i',
  'к': 'k',
  'л': 'l',
  'м': 'm',
  'н': 'n',
  'о': 'o',
  'п': 'p',
  'р': 'r',
  'с': 's',
  'т': 't',
  'у': 'u',
  'ф': 'f',
  'х': 'h',
  'ц': 'ts',
  'ч': 'ch',
  'ш': 'sh',
  'щ': 'sh',
  'ъ': '',
  'ы': 'i',
  'ь': '',
  'э': 'e',
  'ю': 'iu',
  'я': 'ia',
  'і': 'i',
  'ї': 'i',
  'є': 'e',
};

final _cyrillic = RegExp(r'[\u0400-\u04ff]');
final _latin = RegExp(r'[a-z]');

/// A word written in one script: a word mixing look-alike letters is read
/// in the script most of its letters are in.
String _oneScript(String word) {
  if (!_cyrillic.hasMatch(word) || !_latin.hasMatch(word)) return word;
  final allLookAlike = word
      .split('')
      .where((c) => _cyrillic.hasMatch(c))
      .every(_asLatin.containsKey);
  return word
      .split('')
      .map((c) => allLookAlike ? _asLatin[c] ?? c : _asCyrillic[c] ?? c)
      .join();
}

/// The sound of a word in plain Latin: transliterated, with the letters
/// that spell one sound in several ways folded together and doubled
/// letters made single. «оксимирон» and «oxxxymiron» are both «oksimiron».
String _sound(String word) {
  var w = word
      .replaceAll('дж', 'j')
      .split('')
      .map((c) => _translit[c] ?? c)
      .join();
  w = w.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);
  w = w
      .replaceAll('ph', 'f')
      .replaceAll('ck', 'k')
      .replaceAll('kh', 'h')
      .replaceAll('ch', '\u0001')
      .replaceAll('x', 'ks')
      .replaceAll('c', 'k')
      .replaceAll('\u0001', 'ch')
      .replaceAll('q', 'k')
      .replaceAll('w', 'v')
      .replaceAll('y', 'i');
  return w.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);
}

/// [s] in one spelling, words kept apart by single spaces.
String spelling(String s) => s
    .toLowerCase()
    .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
    .where((w) => w.isNotEmpty)
    .map((w) => _sound(_oneScript(w)))
    .join(' ');

/// [s] in one spelling, without spaces: a key.
String spellingKey(String s) => spelling(s).replaceAll(' ', '');

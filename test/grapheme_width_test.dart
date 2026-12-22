import 'package:characters/characters.dart';
import 'package:dart_tui/dart_tui.dart' show getWidth;
import 'package:dart_tui/src/grapheme_width.dart';
import 'package:test/test.dart';

void main() {
  group('graphemeWidth', () {
    test('measures terminal grapheme clusters instead of first code points',
        () {
      expect(graphemeWidth(''), 0);
      expect(graphemeWidth('\u0301'), 0);
      expect(graphemeWidth('e\u0301'), 1);
      expect(graphemeWidth('A'), 1);
      expect(graphemeWidth('界'), 2);
      expect(graphemeWidth('❤️'), 2);
      expect(graphemeWidth('🇮🇳'), 2);
      expect(graphemeWidth('👍🏽'), 2);
      expect(graphemeWidth('👨‍👩‍👧‍👦'), 2);
      expect(graphemeWidth('1️⃣'), 2);
    });

    test('measures mixed strings by grapheme cluster', () {
      expect(textWidth('A❤️界e\u0301'), 6);
      expect(textWidth('🇮🇳👍🏽'), 4);
      expect(getWidth('\x1b[31mA❤️界e\u0301\x1b[0m'), 6);
    });
  });

  // Checked by cursor position in tmux 3.4, xterm 390, libvterm 0.3 and
  // xterm.js. They all agree, except where a test says otherwise.
  group('symbols', () {
    void expectWidth(String symbols, int width) {
      for (final symbol in symbols.split(' ')) {
        expect(getWidth(symbol), width, reason: symbol);
      }
    }

    test('drawn as text take one cell', () {
      expectWidth('✓ ✔ ✗ ✖ ★ ☆ ☎ ❤ ⚠ ℹ ☑ ☀ ✂ ✈ ➜ ❯ ⬅', 1);
      expectWidth('© ® ™ ↔ ↩ ▶ ◀ ⏏ ⏸ ⏹ ⌨ ▪ ◼ ‼ ⁉', 1);
      expectWidth('🖥 🌶 🕷 🛠 🏷 🅰 🂡 🀀', 1);
    });

    test('drawn as emoji by default take two cells', () {
      expectWidth('✅ ❌ ❓ ❗ ➕ ⚡ ⭐ ⬛ ⌚ ⏰ ⏳ ☔ ♈ ⚽ ⛔ ✨', 2);
      expectWidth('🙂 🚀 🔥 🀄 🃏 🆎 🈁 🟢 🥇 🧪 🪐', 2);
    });

    // tmux and xterm.js with its grapheme addon do this. xterm, libvterm and
    // plain xterm.js ignore U+FE0F.
    test('followed by U+FE0F take two cells', () {
      expectWidth('✓\ufe0f ✔\ufe0f ❤\ufe0f ⚠\ufe0f ℹ\ufe0f ☑\ufe0f', 2);
      expectWidth('©\ufe0f ®\ufe0f ™\ufe0f ↔\ufe0f ▶\ufe0f ⏏\ufe0f', 2);
      expectWidth('🖥\ufe0f 🏳\ufe0f\u200d🌈 ❤\ufe0f\u200d🔥', 2);
    });

    test('keep their own width before U+FE0E', () {
      expectWidth('✓\ufe0e ✔\ufe0e ❤\ufe0e ⚠\ufe0e', 1);
      // Terminals do not draw these narrower.
      expectWidth('✅\ufe0e ⚡\ufe0e ⌚\ufe0e 〰\ufe0e', 2);
    });

    test('keycaps take two cells only with U+FE0F', () {
      expectWidth('1\ufe0f\u20e3 #\ufe0f\u20e3', 2);
      expectWidth('1\u20e3 #\u20e3', 1);
    });

    test('East Asian wide characters take two cells', () {
      expectWidth('界 〰 〽 ㊗ ㊙ ！ 가 ꥠ 𗀀 𛀀 𠀀', 2);
      expectWidth('ｱ ﾡ ￩ 〿', 1);
      // Wide since Unicode 16. None of these terminals draws them so yet.
      expectWidth('☰ ☷ ⚊', 2);
    });
  });

  // Cursor columns after the text in tmux 3.4, xterm 390, libvterm 0.3, and
  // xterm.js 6.0 with its Unicode 11 and its grapheme addon.
  group('letters with marks, and joined letters', () {
    for (final (text, width, terminals) in [
      ('हिन्दी', 5, [5, 5, 5, 5, 3]),
      ('नमस्ते', 4, [4, 4, 4, 4, 4]),
      ('भारत', 4, [4, 4, 4, 4, 3]),
      ('क्ष', 2, [2, 2, 2, 2, 2]),
      ('कि', 2, [2, 2, 2, 2, 1]),
      ('की', 2, [2, 2, 2, 2, 1]),
      ('कं', 1, [1, 1, 1, 1, 1]),
      ('न्दी', 3, [3, 3, 3, 3, 2]),
      ('क्\u200dष', 2, [1, 2, 2, 2, 2]),
      ('क्\u200cष', 2, [2, 2, 2, 2, 2]),
      ('বাংলা', 5, [5, 5, 5, 5, 2]),
      ('ক্ষ', 2, [2, 2, 2, 2, 2]),
      ('ਪੰਜਾਬੀ', 5, [5, 5, 5, 5, 3]),
      ('ગુજરાતી', 6, [6, 6, 6, 6, 4]),
      ('ଓଡ଼ିଆ', 3, [3, 3, 3, 3, 3]),
      ('தமிழ்', 4, [4, 4, 4, 4, 3]),
      ('கி', 2, [2, 2, 2, 2, 1]),
      ('తెలుగు', 5, [5, 5, 5, 5, 3]),
      ('స్త్రీ', 3, [3, 3, 3, 3, 3]),
      ('ಕನ್ನಡ', 4, [4, 4, 4, 4, 4]),
      ('മലയാളം', 6, [6, 6, 6, 6, 4]),
      ('ക്ഷ', 2, [2, 2, 2, 2, 2]),
      ('සිංහල', 4, [4, 4, 4, 4, 3]),
      ('ภาษาไทย', 7, [7, 7, 7, 7, 7]),
      ('กำ', 2, [2, 2, 2, 2, 1]),
      ('น้ำ', 2, [2, 2, 2, 2, 1]),
      ('ที่', 1, [1, 1, 1, 1, 1]),
      ('ລາວ', 3, [3, 3, 3, 3, 3]),
      ('ນ້ຳ', 2, [2, 2, 2, 2, 1]),
      ('བོད་ཡིག', 5, [5, 5, 5, 5, 5]),
      ('ខ្មែរ', 4, [4, 4, 4, 4, 3]),
      ('ភាសា', 4, [4, 4, 4, 4, 2]),
      ('ꦗꦮ', 2, [2, 2, 2, 2, 2]),
      ('עִבְרִית', 5, [5, 5, 5, 5, 5]),
      ('العَرَبِيَّة', 7, [7, 7, 7, 7, 7]),
      ('ދިވެހި', 3, [3, 3, 3, 3, 3]),
      ('Việt', 4, [4, 4, 4, 4, 4]),
      ('ｶﾞｷﾞ', 4, [4, 4, 4, 4, 2]),
      ('ﾊﾟ', 2, [2, 2, 2, 2, 1]),
      ('한글', 4, [4, 4, 4, 4, 4]),
      ('\u1112\u1161\u11ab', 2, [2, 2, 2, 2, 2]),
      ('か\u3099', 2, [2, 2, 4, 2, 2]),
      ('\ufeff', 0, [0, 0, 0, 0, 0]),
      ('カ\uff9e', 3, [3, 3, 3, 3, 2]),
      ('한\u0903', 3, [3, 3, 3, 3, 2]),
      // Without a letter.
      ('\u0e49\u0e33', 1, [1, 1, 1, 2, 1]),
      ('\u0902\u093f', 1, [1, 1, 1, 2, 1]),
      ('\u200d\u093f', 1, [1, 1, 1, 2, 1]),
      ('\u093e\u093f', 2, [2, 2, 2, 2, 1]),
    ]) {
      test('$text takes $width', () {
        expect(textWidth(text), width);
        expect(terminals.where((cells) => cells == width).length,
            greaterThanOrEqualTo(4));
      });
    }

    test('are as wide in one string as cluster by cluster', () {
      const text = 'aहिन्दी กำ b';
      expect(textWidth(text),
          text.characters.fold(0, (sum, char) => sum + graphemeWidth(char)));
    });

    test('zero-width space takes no cell', () {
      // None after a letter in tmux 3.4 and 3.8, xterm, libvterm, xterm.js with
      // its Unicode 11 addon and Ghostty. One in Apple Terminal.
      expect(textWidth('\u200b'), 0);
      expect(textWidth('a\u200bb'), 2);
    });

    test('other marks and sequences keep their width', () {
      expect(textWidth('\u0e34'), 1); // Thai vowel without a letter
      expect(textWidth('⛹\u200d♀'), 1);
      // Two in all of them, but it joins a letter before it once colour codes
      // between them are gone, so its own width would not add up.
      expect(textWidth('\u{1f3fb}'), 0);
    });
  });

  group('textWidth ASCII fast path', () {
    test('empty string', () {
      expect(textWidth(''), 0);
    });

    test('plain ASCII', () {
      expect(textWidth('hello'), 5);
    });

    test('ASCII with newline', () {
      expect(textWidth('hello\nworld'), 10);
    });

    test('ANSI escape sequence', () {
      const ansi = '\x1b[31m';
      expect(textWidth(ansi), 4);
    });

    test('CJK takes slow path', () {
      expect(textWidth('你好'), 4);
    });

    test('combining mark takes slow path', () {
      expect(textWidth('e\u0301'), 1);
    });

    test('mixed emoji and CJK', () {
      expect(textWidth('A❤️界'), 5);
    });

    test('C0 controls and DEL are zero width', () {
      expect(textWidth('\x00\x07\x1f\x7f'), 0);
    });

    test('mixed ASCII then CJK', () {
      expect(textWidth('ab你'), 4);
    });
  });
}

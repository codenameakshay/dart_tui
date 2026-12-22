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

import 'package:flutter_test/flutter_test.dart';
import 'package:parts_quest/session/theirs.dart';

Map<String, dynamic> _wires(List<Map<String, dynamic>> have) => {
      'parts': [
        {'type': 'jumper-wire', 'part': 'Jumper wire', 'have': have, 'use_instead': []},
      ],
    };

void main() {
  test('green wires instead of orange and black', () {
    final r = _wires([
      {'object': 'Jumper wire (green)', 'value': 'green', 'count': 2},
    ]);
    expect(wireSwaps(['black', 'orange'], r), {'black wire': 'green wire', 'orange wire': 'other green wire'});
  });

  test('a colour they have stays; one they lack takes a free colour', () {
    final r = _wires([
      {'object': 'Jumper wires', 'value': 'black, blue', 'count': 2},
    ]);
    expect(wireSwaps(['black', 'orange'], r), {'orange wire': 'blue wire'});
  });

  test('nothing named, nothing changes', () {
    expect(wireSwaps(['orange'], _wires([{'object': 'Jumper wires (mixed)', 'value': '', 'count': 3}])), isEmpty);
  });

  test('the step text says their colour, and their columns', () {
    const t = 'Plug the orange jumper wire into column 14, then the black wire into column 15.';
    final e = theirEdits(t, {'14': '20'}, {'orange wire': 'blue wire', 'black wire': 'green wire'});
    // 15 follows its neighbour 14 (now 20): 21, not the lesson's 15 (31 Dec)
    expect(applyEdits(t, e), 'Plug the blue jumper wire into column 20, then the green wire into column 21.');
  });

  test('a stand-in part by its words', () {
    const t = 'Put the 220 ohm resistor in.';
    expect(applyEdits(t, theirEdits(t, {}, {'220 ohm resistor': '330 ohm resistor'})), 'Put the 330 ohm resistor in.');
  });

  test('their LED colour', () {
    final r = {
      'parts': [
        {'type': 'led', 'part': 'LED', 'have': [{'object': 'Green 5 mm LED', 'value': 'green'}], 'use_instead': []},
      ],
    };
    final sw = ledSwaps(['red'], r);
    expect(sw, {'red led': 'green LED'});
    const t = 'Push the red LED into the board.';
    expect(applyEdits(t, theirEdits(t, {}, sw)), 'Push the green LED into the board.');
    expect(ledSwaps(['green'], r), isEmpty);
  });

  test('their other columns follow the checked ones, the same shift either way round', () {
    // 26 Nov: the resistor 10 -> 29, 14 -> 25 (their board's other way): the LED's 15 goes beside 25, in 24
    final c = theirColumns({'10': '29', '14': '25'});
    expect(c['15'], '24');
    expect(c['10'], '29');
    expect(theirColumns({'10': '20', '14': '24'})['15'], '25');
    // one column, or no single shift: as given
    expect(theirColumns({'10': '29'}), {'10': '29'});
    expect(theirColumns({'10': '29', '14': '40'}), {'10': '29', '14': '40'});
  });

  test('each half keeps its own columns (3 Dec: the bottom half counts the other way)', () {
    // the display: top half 10..14 -> 31..35, bottom half 10..14 -> 29..25 (two checked each)
    final c = theirColumns({'10t': '31t', '11t': '32t', '10b': '29b', '11b': '28b'});
    expect(c['13t'], '34t');
    expect(c['14t'], '35t');
    expect(c['12b'], '27b');
    const step4 = 'Put one jumper wire in column 10 on the bottom half and the other end in Arduino pin 4. '
        'Then put another jumper wire in column 10 on the top half and the other end in Arduino pin 2.';
    expect(applyEdits(step4, theirEdits(step4, c, {})),
        'Put one jumper wire in column 29 on the bottom half and the other end in Arduino pin 4. '
        'Then put another jumper wire in column 31 on the top half and the other end in Arduino pin 2.');
    const step6 = 'Put a jumper wire in column 13 on the top half and the other end in Arduino pin 8.';
    expect(applyEdits(step6, theirEdits(step6, c, {})), 'Put a jumper wire in column 34 on the top half and the other end in Arduino pin 8.');
  });

  test("a part's columns move together: one leg known, the other keeps the lesson's spacing", () {
    // the LED's first leg was checked at 26 (the lesson's 15); its other leg (the lesson's 16) follows: 27, not 16
    final t = applyEdits('Put the LED in columns 15 and 16 on the top half.',
        theirEdits('Put the LED in columns 15 and 16 on the top half.', {'15t': '26t'}, {}));
    expect(t, 'Put the LED in columns 26 and 27 on the top half.');
  });

  test('a board turned round: the other leg follows the other way', () {
    final cols = {'15t': '26t', '16t': '25t'};
    final t = applyEdits('LED in columns 15 and 17 on the top half', theirEdits('LED in columns 15 and 17 on the top half', cols, {}));
    expect(t, 'LED in columns 26 and 24 on the top half');
  });

  test("a leg named in its own sentence follows its partner's column (Blink step 3)", () {
    const t = "Put the red LED's long leg in column 14 on the top half. Put its short leg in column 15.";
    final cols = theirColumns({'10t': '21t', '14t': '26t'}); // their resistor spans 5 holes, the lesson's 4
    expect(applyEdits(t, theirEdits(t, cols, {})),
        "Put the red LED's long leg in column 26 on the top half. Put its short leg in column 27.");
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:fiveminutekanji/core/models/kanji_card.dart';
import 'package:fiveminutekanji/core/utils/mnemonic_links.dart';

KanjiComponent component({
  required String id,
  required String character,
  required String name,
  String? mnemonicText,
  int occurrence = 0,
}) {
  return KanjiComponent(
    id: id,
    character: character,
    name: name,
    mnemonicText: mnemonicText,
    occurrence: occurrence,
  );
}

void main() {
  test('leaves a mnemonic unchanged when nothing is linked', () {
    final segments = segmentMnemonic('One horizontal stroke.', const []);

    expect(segments, hasLength(1));
    expect(segments.single.text, 'One horizontal stroke.');
    expect(segments.single.isLink, isFalse);
  });

  test('links each English phrase to its component', () {
    final segments = segmentMnemonic('A person rests against a tree.', [
      component(
        id: 'person',
        character: '亻',
        name: 'person',
        mnemonicText: 'person',
      ),
      component(id: 'tree', character: '木', name: 'tree', mnemonicText: 'tree'),
    ]);

    expect(segments.map((segment) => segment.text), [
      'A ',
      'person',
      ' rests against a ',
      'tree',
      '.',
    ]);
    expect(segments[1].component!.character, '亻');
    expect(segments[3].component!.character, '木');
  });

  test('matches a phrase without matching a longer word', () {
    final segments = segmentMnemonic('A personal person hears an ear.', [
      component(
        id: 'person',
        character: '人',
        name: 'person',
        mnemonicText: 'person',
      ),
      component(id: 'ear', character: '耳', name: 'ear', mnemonicText: 'ear'),
    ]);

    expect(
      segments
          .where((segment) => segment.isLink)
          .map((segment) => segment.text),
      ['person', 'ear'],
    );
  });

  test('uses occurrence to choose a repeated word', () {
    const mnemonic = 'A person sees another person.';
    final firstOnly = segmentMnemonic(mnemonic, [
      component(
        id: 'person',
        character: '亻',
        name: 'person',
        mnemonicText: 'person',
      ),
    ]);
    final secondOnly = segmentMnemonic(mnemonic, [
      component(
        id: 'person',
        character: '亻',
        name: 'person',
        mnemonicText: 'person',
        occurrence: 1,
      ),
    ]);

    expect(firstOnly[1].text, 'person');
    expect(firstOnly[1].isLink, isTrue);
    expect(firstOnly.last.text, ' sees another person.');

    expect(secondOnly.first.text, 'A person sees another ');
    expect(secondOnly[1].text, 'person');
    expect(secondOnly[1].isLink, isTrue);
    expect(secondOnly.last.text, '.');
  });

  test('ignores a phrase that is not in the mnemonic', () {
    final segments = segmentMnemonic('One horizontal stroke.', [
      component(id: 'sun', character: '日', name: 'sun', mnemonicText: 'sun'),
    ]);

    expect(segments.single.isLink, isFalse);
    expect(segments.single.text, 'One horizontal stroke.');
  });

  test('keeps the earlier longer phrase when two links overlap', () {
    final segments = segmentMnemonic('A sun with one white ray.', [
      component(
        id: 'white',
        character: '白',
        name: 'white',
        mnemonicText: 'white',
      ),
      component(
        id: 'ray',
        character: '光',
        name: 'white ray',
        mnemonicText: 'white ray',
      ),
    ]);

    expect(
      segments
          .where((segment) => segment.isLink)
          .map((segment) => segment.text),
      ['white ray'],
    );
  });

  test('matches the mnemonic phrase regardless of case', () {
    final segments = segmentMnemonic('Ten with a slant on top.', [
      component(id: 'ten', character: '十', name: 'ten', mnemonicText: 'ten'),
    ]);

    expect(segments.first.text, 'Ten');
    expect(segments.first.isLink, isTrue);
    expect(segments.last.text, ' with a slant on top.');
  });

  test('skips an occurrence that is not in the mnemonic', () {
    final segments = segmentMnemonic('A person rests.', [
      component(
        id: 'person',
        character: '亻',
        name: 'person',
        mnemonicText: 'person',
        occurrence: 2,
      ),
    ]);

    expect(segments.single.isLink, isFalse);
  });

  test('links plural, verb, and irregular forms of a component word', () {
    final segments = segmentMnemonic(
      'Two people with mouths open are standing in rice fields.',
      [
        component(
          id: 'person',
          character: '人',
          name: 'person',
          mnemonicText: 'person',
        ),
        component(
          id: 'mouth',
          character: '口',
          name: 'mouth',
          mnemonicText: 'mouth',
        ),
        component(
          id: 'stand',
          character: '立',
          name: 'stand',
          mnemonicText: 'stand',
        ),
        component(
          id: 'field',
          character: '田',
          name: 'rice field',
          mnemonicText: 'rice field',
        ),
      ],
    );

    expect(
      segments
          .where((segment) => segment.isLink)
          .map((segment) => segment.text),
      ['people', 'mouths', 'standing', 'rice fields'],
    );
  });

  test('links each word of a phrase in its inflected form', () {
    final segments = segmentMnemonic('A mouth reaches out for air.', [
      component(
        id: 'reach',
        character: '及',
        name: 'reach out',
        mnemonicText: 'reach out',
      ),
    ]);

    expect(segments[1].text, 'reaches out');
    expect(segments[1].isLink, isTrue);
  });

  test('does not stretch a word into an unrelated longer word', () {
    final segments = segmentMnemonic('The corner of the personal tent.', [
      component(id: 'corn', character: 'x', name: 'corn', mnemonicText: 'corn'),
      component(
        id: 'person',
        character: '人',
        name: 'person',
        mnemonicText: 'person',
      ),
    ]);

    expect(segments.single.isLink, isFalse);
  });

  test('a name listed twice links its first and second mention', () {
    const card = KanjiCard(
      id: 'test',
      character: '友',
      meaning: 'friend',
      keyword: 'friend',
      mnemonic: 'One hand grabs another hand.',
      components: ['𠂇 — hand', '又 — hand'],
    );

    final links = resolveMnemonicLinks(card.mnemonic, card.componentModels);

    expect(links.map((link) => link.component.character), ['𠂇', '又']);
    expect(links.map((link) => link.start), [4, 23]);
  });
}

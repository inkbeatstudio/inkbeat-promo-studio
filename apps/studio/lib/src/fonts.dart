import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class BundledFont {
  const BundledFont(this.family, this.folder, this.weights);

  final String family;
  final String folder;
  final List<int> weights;
}

const List<BundledFont> bundledFonts = <BundledFont>[
  BundledFont('Inter', 'Inter', <int>[400, 700, 900]),
  BundledFont('Montserrat', 'Montserrat', <int>[400, 700, 900]),
  BundledFont('Oswald', 'Oswald', <int>[400, 700]),
  BundledFont('Playfair Display', 'PlayfairDisplay', <int>[400, 700, 900]),
  BundledFont('Rubik', 'Rubik', <int>[400, 700, 900]),
  BundledFont('Unbounded', 'Unbounded', <int>[400, 700, 900]),
  BundledFont('Lora', 'Lora', <int>[400, 700]),
  BundledFont('Caveat', 'Caveat', <int>[400, 700]),
];

BundledFont fontByFamily(String family) =>
    bundledFonts.where((f) => f.family == family).firstOrNull ?? bundledFonts.first;

int nearestWeight(BundledFont font, int weight) {
  var best = font.weights.first;
  for (final w in font.weights) {
    if ((w - weight).abs() < (best - weight).abs()) best = w;
  }
  return best;
}

void registerFontLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final f in bundledFonts) {
      final text = await rootBundle.loadString('assets/fonts/${f.folder}/OFL.txt');
      yield LicenseEntryWithLineBreaks(<String>['${f.family} (font)'], text);
    }
  });
}

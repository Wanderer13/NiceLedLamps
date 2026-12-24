// Builds assets/ir_remotes.json.
//
//   git clone https://github.com/Lucaslhm/Flipper-IRDB.git <folder>
//   dart run tool/build_ir_library.dart <folder>
//
// Flipper-IRDB is CC0 only for files added since its licence commit, so older
// files are left out and listed. They are read only to report how many of those
// remotes the bundled code sets already match.
import 'dart:convert';
import 'dart:io';

import 'package:led_control/ir/ir_protocol.dart';
import 'package:led_control/ir/ir_remote.dart';

const _licenceCommit = '2319685f2cbf0cd3f809609622cade14d24fb819';
const _folder = 'LED_Lighting';
const _output = 'assets/ir_remotes.json';

/// Remotes sold under many brands. Codes are written as they are published.
///
/// Sources: WLED `wled00/ir_codes.h` for the 6, 9, 21, 24, 40 and 44-key sets,
/// irplus-codes issue 507 for the 13-key set, and the widely documented codes
/// of the 21-key NEC keypad.
const Map<String, String> _common = {
  '24-key RGB remote':
      'Brighter F700FF, Dimmer F7807F, Off F740BF, On F7C03F, '
      'Red F720DF, Green F7A05F, Blue F7609F, White F7E01F, '
      'Orange red F710EF, Spring green F7906F, Deep blue F750AF, Flash F7D02F, '
      'Orange F730CF, Turquoise F7B04F, Purple F7708F, Strobe F7F00F, '
      'Amber F708F7, Cyan F78877, Magenta F748B7, Fade F7C837, '
      'Yellow F728D7, Aqua F7A857, Pink F76897, Smooth F7E817',
  '24-key remote with warm and cold white':
      'Brighter F700FF, Dimmer F7807F, Off F740BF, On F7C03F, '
      'Red F720DF, Green F7A05F, Blue F7609F, Cold white F7E01F, '
      'Orange red F710EF, Spring green F7906F, Deep blue F750AF, Warm white F7D02F, '
      'Orange F730CF, Turquoise F7B04F, Purple F7708F, White tone + F7F00F, '
      'Amber F708F7, Cyan F78877, Magenta F748B7, White tone - F7C837, '
      'Yellow F728D7, Aqua F7A857, Pink F76897, Memory F7E817',
  '24-key RGB remote, older type':
      'Brighter FF906F, Dimmer FFB847, Off FFF807, On FFB04F, '
      'Red FF9867, Green FFD827, Blue FF8877, White FFA857, '
      'Light red FFE817, Light green FF48B7, Dark blue FF6897, Flash FFB24D, '
      'Orange FF02FD, Turquoise FF32CD, Purple FF20DF, Strobe FF00FF, '
      'Light orange FF50AF, Cyan FF7887, Magenta FF708F, Fade FF58A7, '
      'Yellow FF38C7, Aqua FF28D7, Pink FFF00F, Smooth FF30CF',
  '44-key RGB remote':
      'Brighter FF3AC5, Dimmer FFBA45, Off FF827D, On FF02FD, '
      'Red FF1AE5, Green FF9A65, Blue FFA25D, White FF22DD, '
      'Orange red FF2AD5, Light green FFAA55, Deep blue FF926D, Warmest white FF12ED, '
      'Orange FF0AF5, Turquoise FF8A75, Purple FFB24D, Warm white FF32CD, '
      'Amber FF38C7, Cyan FFB847, Magenta FF7887, Cold white FFF807, '
      'Yellow FF18E7, Aqua FF9867, Pink FF58A7, Coldest white FFD827, '
      'Red + FF28D7, Green + FFA857, Blue + FF6897, Quick FFE817, '
      'Red - FF08F7, Green - FF8877, Blue - FF48B7, Slow FFC837, '
      'DIY 1 FF30CF, DIY 2 FFB04F, DIY 3 FF708F, Auto FFF00F, '
      'DIY 4 FF10EF, DIY 5 FF906F, DIY 6 FF50AF, Flash FFD02F, '
      'Jump 3 FF20DF, Jump 7 FFA05F, Fade 3 FF609F, Fade 7 FFE01F',
  '40-key RGBW remote':
      'Brighter FF3AC5, Dimmer FFBA45, Off FF827D, On FF02FD, '
      'Red FF1AE5, Green FF9A65, Blue FFA25D, Natural white FF22DD, '
      'Orange red FF2AD5, Light green FFAA55, Deep blue FF926D, Warmest white FF12ED, '
      'Orange FF0AF5, Turquoise FF8A75, Purple FFB24D, Warm white FF32CD, '
      'Amber FF38C7, Cyan FFB847, Magenta FF7887, Cold white FFF807, '
      'Yellow FF18E7, Aqua FF9867, Pink FF58A7, Coldest white FFD827, '
      'White brighter FF28D7, White dimmer FFA857, White channel off FF6897, '
      'White channel on FFE817, White 25% FF08F7, White 50% FF8877, '
      'White 75% FF48B7, White 100% FFC837, '
      'Jump 3 FF30CF, Fade 3 FFB04F, Jump 7 FF708F, Quick FFF00F, '
      'Fade 7 FF10EF, Flash FF906F, Auto FF50AF, Slow FFD02F',
  '21-key RGB remote':
      'Brighter FFE01F, Dimmer FFA857, Off FF629D, On FFA25D, '
      'Red FF6897, Green FF9867, Blue FFB04F, White FF906F, '
      'Orange red FF30CF, Spring green FF18E7, Deep blue FF7A85, '
      'Orange FF10EF, Turquoise FF38C7, Purple FF5AA5, '
      'Amber FF42BD, Cyan FF4AB5, Pink FF52AD, '
      'Flash FFE21D, Strobe FF22DD, Fade FF02FD, Smooth FFC23D',
  '13-key garland remote with 8 modes':
      'On 40BF00FF, Off 40BF40BF, Timer 40BF807F, '
      'Dimmer 40BF28D7, Brighter 40BF6897, '
      'Mode 1 40BF20DF, Mode 2 40BF609F, Mode 3 40BF10EF, Mode 4 40BF50AF, '
      'Mode 5 40BF30CF, Mode 6 40BF708F, Mode 7 40BF08F7, Mode 8 40BF48B7',
  'Garland keypad, 13 to 21 keys':
      'Key 1 FFA25D, Key 2 FF629D, Key 3 FFE21D, Key 4 FF22DD, Key 5 FF02FD, '
      'Key 6 FFC23D, Key 7 FFE01F, Key 8 FFA857, Key 9 FF906F, Key 10 FF6897, '
      'Key 11 FF9867, Key 12 FFB04F, Key 13 FF30CF, Key 14 FF18E7, Key 15 FF7A85, '
      'Key 16 FF10EF, Key 17 FF38C7, Key 18 FF5AA5, Key 19 FF42BD, Key 20 FF4AB5, '
      'Key 21 FF52AD',
  '9-key remote':
      'Power FF629D, A FF22DD, B FF02FD, C FFC23D, Left FF30CF, Right FF7A85, '
      'Up FF9867, Down FF38C7, Select FF18E7',
  '6-key remote':
      'Power FF0FF0, Channel up FF8F70, Channel down FF4FB0, '
      'Volume up FFCF30, Volume down FF2FD0, Mute FFAF50',
};

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('Usage: dart run tool/build_ir_library.dart <Flipper-IRDB folder>');
    exit(64);
  }
  final checkout = args.single;
  final remotes = <IrRemote>[
    for (final entry in _common.entries) _commonRemote(entry.key, entry.value),
  ];
  final commonCount = remotes.length;

  // Renames are detected, so an old file that only moved stays left out.
  final added = _git(checkout, [
    'diff', '-M', '--diff-filter=A', '--name-only', _licenceCommit, 'HEAD', '--', _folder,
  ]).where((path) => path.endsWith('.ir')).toList();
  final all = _git(checkout, [
    'ls-tree', '-r', '--name-only', 'HEAD', '--', _folder,
  ]).where((path) => path.endsWith('.ir')).toList();

  for (final path in added) {
    final file = parseIrFile(File('$checkout/$path').readAsStringSync());
    if (file.skipped.isNotEmpty) {
      stdout.writeln('Unsupported buttons in $path: ${file.skipped.join(', ')}');
    }
    if (file.buttons.isEmpty) {
      stdout.writeln('Skipped $path: no usable buttons');
      continue;
    }
    final name = _productName(path);
    final codes = {for (final button in file.buttons) button.code};
    final same = remotes
        .skip(commonCount)
        .where((remote) => remote.codes.length == codes.length && remote.codes.containsAll(codes))
        .firstOrNull;
    if (same != null) {
      same.names.add(name);
      stdout.writeln('Merged $path into ${same.name}');
      continue;
    }
    remotes.add(IrRemote(id: _slug(name), names: [name], buttons: file.buttons));
  }

  final ids = {for (final remote in remotes) remote.id};
  if (ids.length != remotes.length) throw StateError('Two remotes share an id');

  File(_output)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(
      '${const JsonEncoder.withIndent(' ').convert({
        'remotes': [for (final remote in remotes) remote.toJson()],
      })}\n',
    );

  final left = all.where((path) => !added.contains(path)).toList();
  stdout.writeln('\nLeft out, older than the CC0 licence:');
  left.forEach(stdout.writeln);
  _reportCoverage(checkout, left, remotes);
  stdout.writeln(
    '\nWrote $_output: ${remotes.length} code sets, '
    '${remotes.fold<int>(0, (sum, remote) => sum + remote.buttons.length)} buttons '
    '($commonCount common, ${added.length} CC0 files, ${left.length} files left out)',
  );
}

IrRemote _commonRemote(String name, String codes) {
  return IrRemote(
    id: _slug(name),
    names: [name],
    buttons: [
      for (final item in codes.split(', '))
        IrButton(
          item.substring(0, item.lastIndexOf(' ')),
          IrCode.published(int.parse(item.substring(item.lastIndexOf(' ') + 1), radix: 16)),
        ),
    ],
  );
}

/// Counts the left-out remotes whose buttons a bundled code set can already send.
void _reportCoverage(String checkout, List<String> paths, List<IrRemote> remotes) {
  const discoverable = {'nec:00', 'necExt:EF00', 'nec:02', 'nec:80', 'nec:01', 'nec:04'};
  var full = 0;
  var most = 0;
  var discover = 0;
  for (final path in paths) {
    final codes = {
      for (final button in parseIrFile(File('$checkout/$path').readAsStringSync()).buttons)
        button.code,
    };
    if (codes.isEmpty) continue;
    final best = remotes
        .map((remote) => codes.where(remote.codes.contains).length / codes.length)
        .reduce((a, b) => a > b ? a : b);
    if (best == 1) full++;
    if (best >= 0.8) most++;
    if (codes.every((code) => discoverable.contains(code.id.substring(0, code.id.lastIndexOf(':'))))) {
      discover++;
    }
  }
  stdout.writeln(
    '\nOf ${paths.length} left-out remotes, one bundled set has every code for $full '
    'and at least 80% for $most. Discover buttons can reach every code of $discover.',
  );
}

List<String> _git(String folder, List<String> args) {
  final result = Process.runSync('git', ['-C', folder, '-c', 'core.quotepath=off', ...args]);
  if (result.exitCode != 0) throw StateError('git failed: ${result.stderr}');
  return const LineSplitter().convert(result.stdout as String);
}

String _productName(String path) {
  final parts = path.split('/');
  final file = parts.last.replaceAll('.ir', '').replaceAll(RegExp(r'[_\s]+'), ' ').trim();
  if (parts.length < 3 || parts[1] == 'Unknown') return file;
  final brand = parts[1].replaceAll('_', ' ');
  return file.toLowerCase().startsWith(brand.toLowerCase()) ? file : '$brand $file';
}

String _slug(String name) =>
    name.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');

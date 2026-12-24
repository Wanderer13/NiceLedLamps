import 'ir_protocol.dart';
import 'ir_remote.dart';

enum IrFinderPhase {
  /// Trying one code after another until the garland reacts.
  searching,

  /// Several remotes share that code, so another button tells them apart.
  narrowing,

  /// The remaining remotes cannot be told apart, or only one is left.
  found,

  /// Every code was tried.
  exhausted,
}

class _Step {
  const _Step(this.index, {this.candidates, this.asked = const {}, this.test});

  final int index;
  final List<IrRemote>? candidates;
  final Set<IrCode> asked;
  final IrButton? test;
}

/// Works out which remote a garland uses from yes and no answers.
class IrFinder {
  IrFinder(this.remotes) : _probes = _probesFor(remotes) {
    _steps.add(const _Step(0));
  }

  final List<IrRemote> remotes;
  final List<IrButton> _probes;
  final List<_Step> _steps = [];

  _Step get _step => _steps.last;

  IrFinderPhase get phase {
    if (_step.candidates != null) {
      return _step.test == null ? IrFinderPhase.found : IrFinderPhase.narrowing;
    }
    return _step.index < _probes.length
        ? IrFinderPhase.searching
        : IrFinderPhase.exhausted;
  }

  /// The button to try now.
  IrButton? get button => switch (phase) {
    IrFinderPhase.searching => _probes[_step.index],
    IrFinderPhase.narrowing => _step.test,
    IrFinderPhase.found || IrFinderPhase.exhausted => null,
  };

  List<IrRemote> get candidates => _step.candidates ?? const [];
  int get position => _step.index + 1;
  int get total => _probes.length;
  bool get canGoBack => _steps.length > 1;

  void back() {
    if (canGoBack) _steps.removeLast();
  }

  void answer({required bool reacted}) {
    final sent = button?.code;
    if (sent == null) return;
    if (phase == IrFinderPhase.searching) {
      if (!reacted) {
        _steps.add(_Step(_step.index + 1));
        return;
      }
      _narrow(remotes.where((remote) => remote.codes.contains(sent)).toList(), {sent});
      return;
    }
    _narrow(
      candidates.where((remote) => remote.codes.contains(sent) == reacted).toList(),
      {..._step.asked, sent},
    );
  }

  /// None of the found remotes was right, so the search goes on.
  void keepSearching() => _steps.add(_Step(_step.index + 1));

  void _narrow(List<IrRemote> left, Set<IrCode> asked) {
    _steps.add(
      _Step(_step.index, candidates: left, asked: asked, test: _splitter(left, asked)),
    );
  }

  /// The visible button that splits the remotes most evenly.
  static IrButton? _splitter(List<IrRemote> left, Set<IrCode> asked) {
    const visible = [IrGroup.colors, IrGroup.modes, IrGroup.brightness, IrGroup.other];
    IrButton? best;
    var bestScore = double.infinity;
    for (final remote in left) {
      for (final button in remote.buttons) {
        final rank = visible.indexOf(button.group);
        if (rank < 0 || asked.contains(button.code)) continue;
        final count = left.where((item) => item.codes.contains(button.code)).length;
        if (count == left.length) continue;
        final score = (count - left.length / 2).abs() + rank * 0.1;
        if (score < bestScore) {
          best = button;
          bestScore = score;
        }
      }
    }
    return best;
  }

  /// One off code per remote, most widely shared first.
  static List<IrButton> _probesFor(List<IrRemote> remotes) {
    final probes = <IrCode, IrButton>{};
    for (final remote in remotes) {
      final power = remote.buttons.where((button) => button.group == IrGroup.power);
      final off = power.where((button) => button.name.toLowerCase().contains('off'));
      final chosen = off.isNotEmpty
          ? off.take(1)
          : power.isNotEmpty
          ? power.take(1)
          : remote.buttons.take(3);
      for (final button in chosen) {
        probes.putIfAbsent(button.code, () => button);
      }
    }
    final order = probes.values.toList();
    final position = {for (var i = 0; i < order.length; i++) order[i].code: i};
    int shared(IrButton button) =>
        remotes.where((remote) => remote.codes.contains(button.code)).length;
    order.sort((a, b) {
      final difference = shared(b).compareTo(shared(a));
      return difference != 0 ? difference : position[a.code]!.compareTo(position[b.code]!);
    });
    return order;
  }
}

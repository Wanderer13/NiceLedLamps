import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../protocol/magic_home_protocol.dart';

class MagicHomeClient {
  Socket? _socket;
  StreamSubscription<Uint8List>? _subscription;
  final List<int> _received = <int>[];
  void Function()? _onData;

  /// Called when the lamp or the network ends the connection.
  void Function()? onClosed;

  int model = 0;
  bool nineByte = false;
  int? pixelCount;

  bool get isConnected => _socket != null;

  Future<void> connect(String ip, {int port = MagicHomeProtocol.controlPort}) async {
    await disconnect();
    final socket = await Socket.connect(
      ip,
      port,
      timeout: const Duration(seconds: 4),
    );
    socket.setOption(SocketOption.tcpNoDelay, true);
    _socket = socket;
    // A socket can be listened to only once, so one listener stays for its life.
    _subscription = socket.listen(
      (data) {
        _received.addAll(data);
        if (_received.length > 1024) {
          _received.removeRange(0, _received.length - 1024);
        }
        _onData?.call();
      },
      onError: (_) => _dropped(socket),
      onDone: () => _dropped(socket),
    );
    final state = await readState();
    if (state != null) {
      model = state.model;
      nineByte = MagicHomeProtocol.usesNineByteColor(state.model);
    }
    if (MagicHomeProtocol.isAddressable(model)) {
      pixelCount = await readPixelCount();
    }
  }

  void _dropped(Socket socket) {
    if (!identical(_socket, socket)) return;
    _socket = null;
    _subscription = null;
    socket.destroy();
    _onData?.call();
    onClosed?.call();
  }

  Future<void> disconnect() async {
    final socket = _socket;
    final subscription = _subscription;
    _socket = null;
    _subscription = null;
    if (socket == null) return;
    await subscription?.cancel();
    socket.destroy();
  }

  Future<void> send(Uint8List frame) async {
    final socket = _socket;
    if (socket == null) {
      throw StateError('Wi-Fi lamp is not connected');
    }
    socket.add(frame);
    await socket.flush();
  }

  Future<int?> readPixelCount() {
    return _ask(MagicHomeProtocol.requestStripSetting(), MagicHomeProtocol.parsePixelCount);
  }

  Future<MagicHomeState?> readState() {
    return _ask(MagicHomeProtocol.stateQuery(), MagicHomeProtocol.parseState);
  }

  /// Sends a query and waits for a reply that [parse] understands.
  Future<T?> _ask<T>(Uint8List query, T? Function(List<int> bytes) parse) async {
    if (_socket == null) return null;
    _received.clear();
    final done = Completer<T?>();
    _onData = () {
      if (done.isCompleted) return;
      final reply = parse(_received);
      if (reply != null || _socket == null) done.complete(reply);
    };
    try {
      await send(query);
      return await done.future.timeout(
        const Duration(milliseconds: 900),
        onTimeout: () => null,
      );
    } finally {
      _onData = null;
    }
  }
}

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../protocol/magic_home_protocol.dart';

class MagicHomeClient {
  Socket? _socket;
  int model = 0;
  bool nineByte = false;

  bool get isConnected => _socket != null;

  Future<void> connect(String ip) async {
    await disconnect();
    final socket = await Socket.connect(
      ip,
      MagicHomeProtocol.controlPort,
      timeout: const Duration(seconds: 4),
    );
    socket.setOption(SocketOption.tcpNoDelay, true);
    _socket = socket;
    final state = await readState();
    if (state != null) {
      model = state.model;
      nineByte = MagicHomeProtocol.usesNineByteColor(state.model);
    }
    if (MagicHomeProtocol.isAddressable(model)) {
      pixelCount = await readPixelCount();
    }
  }

  int? pixelCount;

  Future<void> disconnect() async {
    final socket = _socket;
    _socket = null;
    if (socket == null) return;
    try {
      await socket.close();
    } on SocketException {
      // The lamp may already have dropped the only allowed TCP session.
    }
  }

  Future<void> send(Uint8List frame) async {
    final socket = _socket;
    if (socket == null) {
      throw StateError('Wi-Fi lamp is not connected');
    }
    socket.add(frame);
    await socket.flush();
  }

  Future<int?> readPixelCount() async {
    final socket = _socket;
    if (socket == null) return null;
    final buffer = BytesBuilder(copy: false);
    final done = Completer<int?>();
    late StreamSubscription<Uint8List> subscription;
    subscription = socket.listen(
      (data) {
        buffer.add(data);
        final count = MagicHomeProtocol.parsePixelCount(buffer.toBytes());
        if (count != null && !done.isCompleted) {
          done.complete(count);
        }
      },
      onError: (_) {
        if (!done.isCompleted) done.complete(null);
      },
      onDone: () {
        if (!done.isCompleted) done.complete(null);
      },
    );
    try {
      await send(MagicHomeProtocol.requestStripSetting());
      return await done.future.timeout(
        const Duration(milliseconds: 900),
        onTimeout: () => MagicHomeProtocol.parsePixelCount(buffer.toBytes()),
      );
    } finally {
      await subscription.cancel();
    }
  }

  Future<MagicHomeState?> readState() async {
    final socket = _socket;
    if (socket == null) return null;
    final buffer = BytesBuilder(copy: false);
    final done = Completer<MagicHomeState?>();
    late StreamSubscription<Uint8List> subscription;
    subscription = socket.listen(
      (data) {
        buffer.add(data);
        final state = MagicHomeProtocol.parseState(buffer.toBytes());
        if (state != null && !done.isCompleted) {
          done.complete(state);
        }
      },
      onError: (_) {
        if (!done.isCompleted) done.complete(null);
      },
      onDone: () {
        if (!done.isCompleted) done.complete(null);
      },
    );
    try {
      await send(MagicHomeProtocol.stateQuery());
      return await done.future.timeout(
        const Duration(milliseconds: 900),
        onTimeout: () => MagicHomeProtocol.parseState(buffer.toBytes()),
      );
    } finally {
      await subscription.cancel();
    }
  }
}

import 'package:flutter/foundation.dart';

import '../../core/layout.dart' show isDesktopNative;
import 'discord_activity.dart';

export 'discord_activity.dart' show NowWatching, discordImage;

class PresenceSlot<T extends Object> extends ChangeNotifier {
  final _by = <Object, T>{};

  T? get value => _by.isEmpty ? null : _by.values.last;

  void show(Object owner, T v) {
    _by.remove(owner);
    _by[owner] = v;
    notifyListeners();
  }

  void hide(Object owner) {
    if (_by.remove(owner) == null) return;
    notifyListeners();
  }

  void clear() {
    if (_by.isEmpty) return;
    _by.clear();
    notifyListeners();
  }
}

abstract final class DiscordStatus {
  /// Discord's desktop app takes a status from apps on the same computer: Windows, macOS and
  /// Linux. Phones and TVs (an LG or a Samsung says Linux too) have no way to set one.
  static bool get here => debugHere ?? isDesktopNative;

  @visibleForTesting
  static bool? debugHere;

  static final section = ValueNotifier<String>('home');

  static final inSettings = ValueNotifier<bool>(false);

  static final video = PresenceSlot<NowWatching>();

  static final Listenable changes = Listenable.merge([section, inSettings, video]);
}

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';

import 'player.dart';

/// The system side of playback: the notification, the lock screen and headset
/// buttons. It mirrors [Player] and hands button presses back to it.
class MediaControls extends BaseAudioHandler with SeekHandler {
  MediaControls._(this._player) {
    _player.addListener(_publish);
    _publish();
  }

  final Player _player;
  int? _item;

  static Future<void> attach(Player player) async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    await AudioService.init(
      builder: () => MediaControls._(player),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'dev.muse.muse.playback',
        androidNotificationChannelName: 'Muse',
        androidNotificationIcon: 'drawable/ic_stat_muse',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
      ),
    );
  }

  void _publish() {
    final t = _player.current;
    // Nothing is shown until something has really been started.
    if (!_player.started) return;
    final duration = _player.canSeek ? _player.duration : null;
    if (_item != t.id || mediaItem.value?.duration != duration) {
      _item = t.id;
      mediaItem.add(
        MediaItem(
          id: '${t.id}',
          title: t.title,
          artist: t.artist,
          duration: duration,
          artUri: t.art == null ? null : Uri.parse(t.art!),
        ),
      );
    }
    final playing = _player.playing;
    final liked = _player.isLiked(t);
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.custom(
            androidIcon: liked ? 'drawable/ic_heart_on' : 'drawable/ic_heart',
            label: liked ? 'Убрать из любимого' : 'В любимое',
            name: 'like',
          ),
        ],
        androidCompactActionIndices: const [0, 1, 2],
        systemActions: {if (_player.canSeek) MediaAction.seek},
        // Reported as "playing" while a track loads, so that Android keeps the
        // service in the foreground between songs.
        playing: playing,
        processingState: _player.waiting
            ? AudioProcessingState.buffering
            : AudioProcessingState.ready,
        updatePosition: _player.position,
        speed: _player.waiting ? 0 : _player.rate,
      ),
    );
  }

  @override
  Future<void> play() async {
    if (!_player.playing) _player.toggle();
  }

  @override
  Future<void> pause() async {
    if (_player.playing) _player.toggle();
  }

  @override
  Future<void> skipToNext() async => _player.skip(1);

  @override
  Future<void> skipToPrevious() async => _player.previous();

  @override
  Future<void> seek(Duration position) async {
    if (_player.canSeek)
      _player.seek(position.inMilliseconds / _player.duration.inMilliseconds);
  }

  @override
  Future<dynamic> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async {
    if (name == 'like') _player.like(_player.current);
  }

  @override
  Future<void> stop() async {
    await pause();
    await super.stop();
  }
}

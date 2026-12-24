import 'youtube_audio.dart';
import 'downloads.dart';

import 'package:clock/clock.dart' as timing;

import 'dart:async';
import 'dart:math';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show PlatformException;
import 'package:just_audio/just_audio.dart';

import 'data.dart';
import 'sound.dart';
import 'store.dart';
import 'streaming.dart';
import 'taste.dart';

/// Playback state. Network tracks play through the audio engine; the invented
/// demo tracks have no audio and are timed by a stopwatch. Either way a widget
/// can read a smooth `position` on every frame.
class Player extends ChangeNotifier {
  Player(List<Track> tracks, {List<Track> liked = const []})
    : _queue = [...tracks],
      _current = tracks.first,
      likedTracks = [...liked];

  List<Track> _queue;
  Track _current;
  final _clock = Stopwatch();
  Duration _base = Duration.zero;
  static const rates = [.8, 1.0, 1.25, 1.5, 2.0];
  double _rate = 1;
  double get rate => _rate;

  void changeRate(double value) {
    if (_disposed || !rates.contains(value) || value == _rate) return;
    if (!_current.live) {
      _base = position;
      _clock.reset();
    }
    final previous = _rate;
    _rate = value;
    final engine = _audio_;
    if (engine != null) unawaited(_applyRate(engine, value, previous));
    _saveSession();
    notifyListeners();
  }

  Future<void> _applyRate(
    AudioPlayer engine,
    double value,
    double previous,
  ) async {
    try {
      await engine.setSpeed(value);
    } catch (error) {
      if (_disposed || _rate != value) return;
      debugPrint('muse: speed change failed: $error');
      _rate = previous;
      _saveSession();
      notifyListeners();
      try {
        await engine.setSpeed(previous);
      } catch (_) {}
    }
  }

  Timer? _watch;
  Timer? _listen;
  Timer? _early;

  Timer? _autosave;

  AudioPlayer? _audio_;
  AudioPlayer get _audio => _audio_ ??= _createAudio();
  int _token = 0;

  /// The track whose stream the audio engine holds right now.
  int? _loaded;

  /// Where to start when the current track gets loaded.
  Duration _startAt = Duration.zero;

  /// What has been played from this queue, oldest first. Shuffle uses it to
  /// avoid repeats and to find its way back.
  final _heard = <int>[];

  /// True once the listener has started anything.
  bool started = false;

  /// True while the stream of a network track is being fetched.
  bool loading = false;
  bool get waiting =>
      _current.live &&
      _wantPlay &&
      !failed &&
      (loading ||
          (_loaded == _current.id &&
              _audio_?.processingState == ProcessingState.buffering));
  int _retries = 0;
  Duration? _stableFrom;
  bool _tryOther = false;

  /// Services already asked for a stand-in of the current track.
  final _tried = <String>{};

  /// A short word about the track, shown in place of the artist for a few
  /// seconds: which service it plays from when its own one failed.
  String? notice;
  Timer? _noticeTimer;

  void _tell(String text) {
    notice = text;
    _noticeTimer?.cancel();
    _noticeTimer = Timer(const Duration(seconds: 6), () {
      notice = null;
      if (!_disposed) notifyListeners();
    });
  }

  final _level = ValueNotifier<double>(1);
  ValueListenable<double> get volume => _level;
  double _fadeGain = 1;
  double _audible = 1;
  Timer? _saveLevel;
  void restoreVolume(Object? saved) {
    if (saved is num && saved.isFinite) {
      _level.value = saved.clamp(0, 1).toDouble();
      if (_level.value > 0) _audible = _level.value;
    }
  }

  void setVolume(double value) {
    if (!value.isFinite || _disposed) return;
    _level.value = value.clamp(0.0, 1.0);
    if (_level.value > 0) _audible = _level.value;
    _mix(_fadeGain);
    _saveLevel?.cancel();
    _saveLevel = Timer(
      const Duration(milliseconds: 220),
      () => Store.write('music_level', _level.value),
    );
  }

  void muteMusic() => setVolume(_level.value > 0 ? 0 : _audible);
  void _mix(double factor) {
    _fadeGain = factor;
    final engine = _audio_;
    if (engine != null)
      unawaited(
        engine.setVolume(_level.value * factor).catchError((Object e) {
          debugPrint('muse: music level: $e');
        }),
      );
  }

  Timer? _stall;
  Duration _lastGood = Duration.zero;
  int? _prepared;
  DateTime? _preparedAt;
  bool _disposed = false;

  void _watchBuffer() {
    if (loading || !waiting) {
      _stall?.cancel();
      return;
    }
    if (_stall?.isActive == true) return;
    final token = _token;
    _stall = Timer(const Duration(seconds: 14), () {
      if (token == _token && waiting && !loading) {
        _failPlayback(token, TimeoutException('buffer stalled'));
      }
    });
  }

  /// Set when the last track could not be played.
  bool failed = false;

  /// What to tell the listener when it failed.
  String failure = '';

  static String explain(Object error) {
    final s = '$error';
    if (s.contains('NotBot') || s.contains('LOGIN_REQUIRED')) {
      return 'YouTube временно не пускает с этого IP';
    }
    if (s.contains('SocketException') || s.contains('TimeoutException')) {
      return 'Нет связи с сервером';
    }
    final status = RegExp(
      r'(?:HTTP |response code: |status code: )(\d{3})',
      caseSensitive: false,
    ).firstMatch(s);
    if (status != null) return 'Ошибка потока · HTTP ${status[1]}';
    if (error is PlayerException) return 'Ошибка аудио · код ${error.code}';
    if (s.contains('HandshakeException')) {
      // Which part of the handshake failed says whether it is the clock, a
      // filter on the network or the server.
      final why = RegExp(
        r'(CERTIFICATE_VERIFY_FAILED|certificate has expired|'
        r'Connection terminated during handshake|WRONG_VERSION_NUMBER|'
        r'HANDSHAKE_FAILURE_ON_CLIENT_HELLO)',
      ).firstMatch(s)?[1];
      return why == null
          ? 'Ошибка защищённого соединения'
          : 'Ошибка защищённого соединения · $why';
    }
    if (s.contains('MissingPluginException')) {
      final channel = RegExp(r'on channel ([\w/.]+)').firstMatch(s)?[1];
      return channel == null ? 'Аудиомодуль недоступен' : 'Нет модуля $channel';
    }
    if (s.contains('no stream url')) return 'Нет ссылки на аудио';
    return 'Не удалось воспроизвести';
  }

  /// Direction of the last track change: 1 forward, -1 back. Drives motion.
  int direction = 1;

  /// Favourites, newest first. The whole track is kept (not just its id), so
  /// that songs found through search survive a restart.
  final List<Track> likedTracks;
  bool isLiked(Track t) => likedTracks.any((e) => e.id == t.id);

  bool shuffle = false;
  bool repeat = false;

  /// True while the queue is Muse Wave, which never runs out.
  bool wave = false;
  Future<void>? _extending;
  List<Track>? _extendingQueue;
  bool _askedForMore = false;

  /// The wave grows out of one song rather than out of the listener's taste.
  bool _radio = false;

  Future<void> startWave(List<Track> opening, {bool radio = false}) async {
    if (opening.isEmpty) return;
    shuffle = false;
    repeat = false;
    _radio = radio;
    await play(opening.first, opening, Duration.zero, true);
  }

  /// An endless mix that grows out of one song. If that song is already on,
  /// it keeps playing and only what comes after changes.
  Future<void> radio(Track seed) async {
    if (seed.id != _current.id || !started) {
      return startWave([seed], radio: true);
    }
    shuffle = false;
    repeat = false;
    wave = true;
    _radio = true;
    _playlistOrigin = null;
    _queue = [_current];
    notifyListeners();
    await _extend();
  }

  /// Adds music similar to the end of the queue.
  Future<void> _extend() {
    if (Downloads.instance.offline || !_current.live || _disposed)
      return Future.value();
    if (identical(_queue, _extendingQueue) && _extending != null)
      return _extending!;
    _extendingQueue = _queue;
    return _extending = _fetchMore(_queue);
  }

  Future<void> _fetchMore(List<Track> queue) async {
    try {
      // Muse Wave goes on with what was picked for the listener; a radio,
      // or a wave with nothing picked yet, with songs like the last one.
      final picked = wave && !_radio
          ? Taste.instance.more(queue, likedTracks)
          : const <Track>[];
      final more = picked.isNotEmpty
          ? picked
          : await Streaming.related(_queue.last)
                .timeout(const Duration(seconds: 10));
      // Another queue may have been started meanwhile.
      if (!_disposed && identical(queue, _queue)) {
        final have = {for (final t in queue) songKey(t)};
        queue.addAll([
          for (final t in more)
            if (!t.locked && have.add(songKey(t))) t,
        ]);
        notifyListeners();
      }
    } catch (e) {
      debugPrint('muse: autoplay found nothing: $e');
    } finally {
      if (identical(queue, _extendingQueue)) _extending = null;
    }
  }

  final _random = Random();

  List<Track> get queue => _queue;

  Track get current => _current;
  AudioInfo? _activeAudio;
  AudioInfo infoFor(Track track) {
    if (track.id == current.id && _activeAudio != null) return _activeAudio!;
    return audioInfo(Downloads.instance.saved[track.id] ?? track);
  }

  bool get playing => _current.live ? _wantPlay : _clock.isRunning;
  bool _wantPlay = false;

  Duration? _measured;
  Duration get duration => _measured ?? current.length;
  bool get canSeek => duration.inMilliseconds > 0;
  Duration get position {
    final Duration raw;
    if (!_current.live) {
      raw = _base + _clock.elapsed * _rate;
    } else {
      if (_loaded != _current.id) return _startAt;
      final a = _audio;
      final event = a.playbackEvent;
      // Some streams report zero instead of null, so just_audio itself
      // bounds its position at zero even while the decoder is running.
      if (event.duration == Duration.zero) {
        raw =
            event.updatePosition +
            (a.playing && a.processingState == ProcessingState.ready
                ? DateTime.now().difference(event.updateTime) * a.speed
                : Duration.zero);
      } else {
        raw = a.position;
      }
    }
    if (raw.isNegative) return Duration.zero;
    return canSeek && raw > duration ? duration : raw;
  }

  double get progress => !canSeek
      ? 0
      : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);

  AudioPlayer _createAudio() {
    final a = AudioPlayer(
      // Android Media3 supports headers directly, including for HLS segments.
      useProxyForRequestHeaders: false,
      // Start as soon as there is a little to play, not after the default
      // two and a half seconds of music.
      audioLoadConfiguration: const AudioLoadConfiguration(
        androidLoadControl: AndroidLoadControl(
          minBufferDuration: Duration(seconds: 55),
          maxBufferDuration: Duration(seconds: 90),
          backBufferDuration: Duration(seconds: 12),
          prioritizeTimeOverSizeThresholds: true,
          bufferForPlaybackDuration: Duration(milliseconds: 950),
          bufferForPlaybackAfterRebufferDuration: Duration(seconds: 4),
        ),
      ),
      // just_audio has no equalizer on iOS: asking for one there leaves
      // the player without its channel and nothing plays.
      audioPipeline: Platform.isAndroid
          ? AudioPipeline(androidAudioEffects: [Sound.instance.equalizer])
          : null,
    );
    a.durationStream.listen((value) {
      if (_disposed ||
          loading ||
          _loaded != _current.id ||
          a.duration != value ||
          value == null ||
          value.inMilliseconds <= 0 ||
          value == _measured)
        return;
      _measured = value;
      notifyListeners();
    });
    a.errorStream.listen((error) {
      if (!loading && _loaded == _current.id) _failPlayback(_token, error);
    });
    a.positionStream.listen((pos) {
      if (_disposed) return;
      if (_loaded == _current.id &&
          a.processingState == ProcessingState.ready &&
          pos > Duration.zero)
        _lastGood = pos;
      if (!loading && _wantPlay && _loaded == _current.id) {
        if (a.processingState == ProcessingState.ready && _retries > 0) {
          _stableFrom ??= pos;
          if (pos - _stableFrom! >= const Duration(seconds: 12)) {
            _retries = 0;
            _tried.clear();
          }
        }
        _lookAhead();
      }
    });
    a.processingStateStream.listen((s) {
      if (_disposed) return;
      _watchBuffer();
      if (s == ProcessingState.completed &&
          _current.live &&
          !loading &&
          !failed &&
          _loaded == _current.id) {
        _finished();
      }
      if (s == ProcessingState.ready || s == ProcessingState.buffering) {
        notifyListeners();
      }
    });
    // The system can pause or resume us: a call, unplugged headphones.
    a.playingStream.listen((on) {
      if (_disposed || loading || !_current.live || _loaded != _current.id)
        return;
      if (on != _wantPlay) {
        _wantPlay = on;
        _watchBuffer();
        notifyListeners();
        _saveSession();
      }
    });
    if (_level.value * _fadeGain != 1)
      unawaited(a.setVolume(_level.value * _fadeGain));
    if (_rate != 1) unawaited(_applyRate(a, _rate, 1));
    return a;
  }

  // ---------------------------------------------------------- sleep timer

  Timer? _sleep;

  /// When playback will stop by the timer, if it is set.
  DateTime? sleepAt;

  /// Stop when the current song ends.
  bool sleepAfterTrack = false;

  Duration sleepTotal = Duration.zero;
  Duration? heldSleep;
  bool get sleeping => sleepAt != null || sleepAfterTrack || heldSleep != null;
  Duration get remainingSleep {
    final left = sleepAfterTrack
        ? duration - position
        : heldSleep ?? sleepAt?.difference(timing.clock.now()) ?? Duration.zero;
    return left.isNegative ? Duration.zero : left;
  }

  void holdSleep() {
    if (!sleeping || sleepAfterTrack) return;
    final left = remainingSleep;
    if (left == Duration.zero) return;
    if (heldSleep == null) {
      _sleep?.cancel();
      heldSleep = left;
      sleepAt = null;
      _mix(1);
      notifyListeners();
    } else {
      final total = sleepTotal;
      sleep(after: left, span: total);
    }
  }

  void extendSleep(int minutes) {
    if (!sleeping || sleepAfterTrack) return;
    final delta = Duration(minutes: minutes);
    final left = remainingSleep + delta;
    if (left.inSeconds < 1) return;
    final span = sleepTotal + delta;
    if (heldSleep != null) {
      heldSleep = left;
      sleepTotal = span;
      notifyListeners();
    } else {
      sleep(after: left, span: span);
    }
  }

  /// How long the music takes to fade away when the timer runs out.
  static const fade = Duration(seconds: 10);

  /// Sets the timer; with no arguments, switches it off.
  void sleep({Duration? after, bool endOfTrack = false, Duration? span}) {
    heldSleep = null;
    sleepTotal = span ?? after ?? Duration.zero;
    _sleep?.cancel();
    // In case the old timer was already turning the music down.
    _mix(1);
    sleepAfterTrack = endOfTrack;
    sleepAt = after == null ? null : timing.clock.now().add(after);
    if (after != null) {
      _sleep = Timer(after > fade ? after - fade : Duration.zero, _fadeOut);
    }
    notifyListeners();
  }

  /// Turns the volume down step by step, then pauses.
  void _fadeOut() {
    const steps = 20;
    var step = 0;
    final window = remainingSleep;
    _sleep = Timer.periodic(
      Duration(
        microseconds: max(
          1,
          min(fade.inMicroseconds, window.inMicroseconds) ~/ steps,
        ),
      ),
      (timer) {
        // Counted apart: a `?.` call skips its arguments when there is no
        // audio engine yet.
        step++;
        _mix(1 - step / steps);
        if (step < steps && remainingSleep > Duration.zero) return;
        timer.cancel();
        sleepAt = null;
        if (playing) {
          toggle();
        } else {
          notifyListeners();
        }
        _mix(1);
      },
    );
  }

  /// A track ran to its end.
  Future<void> _finished() async {
    if (sleepAfterTrack) {
      sleepAfterTrack = false;
      toggle();
      seek(0);
      return;
    }
    if (repeat) return play(_current);
    // The queue ran out: carry on with similar music instead of looping.
    if (!shuffle && _at(_current) == _queue.length - 1) {
      final token = _token;
      await _extend();
      if (_token != token || !_wantPlay) return;
    }
    skip(1);
  }

  String? _playlistOrigin;
  String? get playlistOrigin => _playlistOrigin;

  Future<void> play(
    Track track, [
    List<Track>? queue,
    Duration from = Duration.zero,
    bool asWave = false,
    String? playlistOrigin,
  ]) async {
    if (track.locked) return;
    if (Downloads.instance.offline &&
        !Downloads.instance.saved.containsKey(track.id)) {
      if (_current.id == track.id) {
        failed = true;
        failure = 'Нет на устройстве';
        notifyListeners();
      }
      return;
    }
    // Moving on within the first half minute says the song did not fit.
    final previous = _current;
    final skipped =
        wave &&
        queue == null &&
        started &&
        !failed &&
        previous.live &&
        previous.id != track.id &&
        _loaded == previous.id &&
        _listen?.isActive == true &&
        _at(track) > _at(previous);
    // Picking another list leaves the wave.
    if (queue != null) wave = asWave;
    // A copy: playlists on screen must not change when the queue does.
    if (queue != null) {
      _playlistOrigin = playlistOrigin;
      _queue = [...queue];
      _heard.clear();
    }
    _heard
      ..remove(track.id)
      ..add(track.id);
    _current = track;
    if (skipped) {
      Taste.instance.skipped(previous);
      _adaptWave();
    }
    _measured = null;
    _activeAudio = null;
    _base = Duration.zero;
    _startAt = from;
    _lastGood = from;
    _retries = 0;
    _stableFrom = null;
    _tried.clear();
    _tryOther = false;
    notice = null;
    _prepared = null;
    _askedForMore = false;
    _stall?.cancel();
    loading = false;
    _loaded = null;
    failed = false;
    started = true;
    final token = ++_token;

    _listen?.cancel();
    _early?.cancel();
    _clock
      ..stop()
      ..reset();
    if (!track.live) {
      _wantPlay = false;
      _audio_?.stop();
      _clock.start();
      _keepWatching();
      notifyListeners();
      return;
    }
    _watch?.cancel();
    _watch = null;
    _wantPlay = true;
    loading = true;
    // Silence the previous song while the next one is being fetched.
    unawaited(_audio_?.pause().catchError((Object _) {}));
    notifyListeners();
    // Keep the wave ahead of the listener, so skipping never hits its end.
    if (wave && _at(track) >= _queue.length - 3) unawaited(_extend());
    await _load(track, token);
  }

  Future<void> _load(Track track, int token) async {
    try {
      final d = Downloads.instance;
      final local = d.saved[track.id];
      final source = local == null
          ? (_tryOther
                ? await Streaming.alternative(track, _tried)
                : await Streaming.resolve(track))
          : (
              url: local.hls
                  ? d.file(track.id).uri.toString()
                  : await playableFile(d.file(track.id)),
              hls: local.hls,
              info: audioInfo(local),
            );
      if (token != _token) return;
      final uri = Uri.parse(source.url);
      // The stream host mislabels some responses as gzip, which breaks
      // the audio engine's decoder: ask for them uncompressed.
      // AVPlayer copes on its own; headers would route every stream through
      // just_audio's local proxy on the iPhone.
      final headers = local == null && !Platform.isIOS
          ? Streaming.headersFor(track)
          : null;
      final initial = _startAt;
      final reported = await _audio
          .setAudioSource(
            source.hls
                ? HlsAudioSource(uri, headers: headers)
                : (Platform.isAndroid || Platform.isIOS) &&
                      local == null &&
                      source.info.provider == 'YouTube'
                ? YouTubeAudio.open(uri, headers)
                : AudioSource.uri(uri, headers: headers),
            initialPosition: initial,
          )
          .timeout(const Duration(seconds: 20));
      if (token != _token) return;
      if (initial != _startAt) {
        await _audio.seek(_startAt).timeout(const Duration(seconds: 5));
        if (token != _token) return;
      }
      _stableFrom = null;
      _activeAudio = source.info;
      // SoundCloud names the uploader as the provider: compare services.
      String? service(String? p) => p == null
          ? null
          : p == 'YouTube' || p == 'Яндекс Музыка' || p == 'ВК'
          ? p
          : 'SoundCloud';
      final own = Streaming.sourceName(track);
      final from = local == null ? service(source.info.provider) : null;
      // Once a stand-in is remembered, it is simply where the song plays from.
      if (from != null &&
          own != null &&
          from != own &&
          !Streaming.fromMemory(track)) {
        _tell('Не заиграл в $own · играет из $from');
      }
      _loaded = track.id;
      for (final length in [_audio.duration, reported, local?.length]) {
        if (length != null && length.inMilliseconds > 0) {
          _measured = length;
          break;
        }
      }
      _lastGood = _startAt;
      loading = false;

      notifyListeners();
      _watchBuffer();
      if (_wantPlay) unawaited(_resume(token));
      unawaited(Sound.instance.apply());
      _saveSession();
      _keepInQueue(track);
      // Have the next song's address ready well before it is wanted, once
      // this one has had a head start.
      _early = Timer(const Duration(seconds: 3), () {
        if (token != _token || _loaded != track.id || waiting) return;
        // It plays: a stand-in that made it play is the one to start from
        // next time.
        if (local == null) Streaming.playedWell(track);
        if (_wantPlay) _prepareNext();
      });
      if (_retries == 0) Taste.instance.record(track);
      // Counts towards taste only if it was not skipped right away.
      _listen = Timer(const Duration(seconds: 30), () {
        if (token == _token && _wantPlay) {
          Taste.instance.record(track, listened: true);
          _adaptWave();
        }
      });
    } catch (e) {
      await _failPlayback(token, e);
    }
  }

  Future<void> _resume(int token) async {
    try {
      await _audio.play();
    } catch (e) {
      await _failPlayback(token, e);
    }
  }

  Future<void> _failPlayback(int token, Object error) async {
    if (token != _token || failed || _disposed) return;
    _stall?.cancel();
    final track = _current;
    final endpoint = track.endpoint ?? '';
    final renewable =
        endpoint.startsWith('yt:') ||
        endpoint.startsWith('vk:') ||
        endpoint.startsWith('ya:') ||
        endpoint.startsWith('https://api-v2.soundcloud.com/');
    final transient =
        error is TimeoutException ||
        error is SocketException ||
        RegExp(
          r'HTTP 5[0-9]{2}|timed out|connection reset|network is unreachable',
          caseSensitive: false,
        ).hasMatch('$error') ||
        (error is PlayerException &&
            [2000, 2001, 2002, 2003].contains(error.code));
    if (_loaded == track.id) {
      final now = position;
      _startAt = now > Duration.zero ? now : _lastGood;
    }
    Streaming.invalidate(track);
    // A network hiccup says nothing about the source; a refusal does.
    if (!transient) Streaming.playedBadly(track);
    final remote =
        renewable &&
        !Downloads.instance.offline &&
        !Downloads.instance.saved.containsKey(track.id);
    final retryable =
        transient ||
        (renewable &&
            error is PlayerException &&
            [2004, 2005, 2008].contains(error.code));
    // Not playing from its own service: the same recording from another.
    // Any song from the net, whatever service it came from (a Spotify
    // import has none of its own): never give up before the others are asked.
    final streamed =
        (Streaming.sourceName(track) != null ||
            endpoint.startsWith('sp:') ||
            endpoint.contains('audius.co/')) &&
        !Downloads.instance.offline &&
        !Downloads.instance.saved.containsKey(track.id);
    final switchSource =
        streamed &&
        Streaming.standIns(track, _tried).isNotEmpty &&
        (_retries >= 1 || !retryable);
    if (_wantPlay &&
        (switchSource ||
            (retryable && _retries < (remote ? 4 : 2)) ||
            (_tryOther && retryable && _retries < 4))) {
      _tryOther = switchSource || (_tryOther && retryable);
      final next = ++_token;
      _retries++;
      _loaded = null;
      loading = true;
      _early?.cancel();
      _listen?.cancel();
      notifyListeners();
      unawaited(_audio_?.pause().catchError((Object _) {}));
      await Future<void>.delayed(
        Duration(
          milliseconds: switchSource
              ? 150
              : switch (_retries) {
                  1 => 400,
                  2 => 1300,
                  3 => 3000,
                  _ => 6000,
                },
        ),
      );
      if (next != _token || _disposed) return;
      if (!_wantPlay) {
        loading = false;
        notifyListeners();
        return;
      }
      return _load(track, next);
    }
    ++_token;
    _loaded = null;
    _wantPlay = false;
    loading = false;
    failed = true;
    _early?.cancel();
    _listen?.cancel();
    failure = explain(error);
    if (failure == 'Не удалось воспроизвести') {
      final service = _current.endpoint?.startsWith('local:') == true
          ? 'Файл'
          : _current.endpoint?.startsWith('yt:') == true
          ? 'YouTube'
          : 'SoundCloud';
      final text = error is HttpException
          ? error.message
          : error is PlatformException
          ? (error.message ?? error.code)
          : '${error.runtimeType}';
      failure = '$service · ${text.length > 60 ? text.substring(0, 60) : text}';
    }
    debugPrint('muse: playback failed: $failure');
    unawaited(_audio_?.stop().catchError((Object _) {}));
    notifyListeners();
  }

  /// A song started on its own (from search, say) joins the queue.
  void _keepInQueue(Track t) {
    final i = _at(t);
    if (i < 0 || _queue.length < 2) return;
    final next = _queue[(i + 1) % _queue.length];
    if (next.art != null) {
      onArtwork?.call(next.art!);
    }
  }

  /// Reorders what is left of the wave after the listener's reaction.
  void _adaptWave() {
    if (!wave || _radio) return;
    final i = _at(_current);
    if (i < 0 || i >= _queue.length - 1) return;
    _queue.replaceRange(
      i + 1,
      _queue.length,
      Taste.instance.adapt(_queue.sublist(i + 1)),
    );
    _prepared = null;
    notifyListeners();
  }

  /// Where a track stands in the queue. By id: the same song can be a
  /// different object after a restart.
  int _at(Track t) => _queue.indexWhere((e) => e.id == t.id);

  /// Fetches the next song's address as the current one nears its end.
  void _lookAhead() {
    if (shuffle || repeat || waiting || !canSeek) return;
    final left = duration - position;
    if (left < const Duration(seconds: 30) && !left.isNegative) _prepareNext();
  }

  void _prepareNext() {
    if (Downloads.instance.offline || shuffle || repeat || sleepAfterTrack)
      return;
    final i = _at(_current);
    if (i < 0) return;
    final next = _queue.skip(i + 1).where((t) => !t.locked).firstOrNull;
    if (next == null) {
      if (canSeek &&
          !_askedForMore &&
          duration - position < const Duration(seconds: 30)) {
        _askedForMore = true;
        final token = _token;
        _extend().then((_) {
          if (token == _token && _wantPlay && _at(_current) < _queue.length - 1)
            _prepareNext();
        });
      }
      return;
    }
    final now = DateTime.now();
    if (_prepared == next.id &&
        now.difference(_preparedAt!) < const Duration(seconds: 65))
      return;
    _prepared = next.id;
    _preparedAt = now;
    if (!Downloads.instance.saved.containsKey(next.id))
      Streaming.prefetch(next);
  }

  /// Set by the app to precache images (needs a BuildContext).
  void Function(String url)? onArtwork;

  void toggle() {
    if (_current.live) {
      if (failed) {
        play(_current, null, _startAt);
        return;
      }
      if (loading) {
        _wantPlay = !_wantPlay;
      } else if (_loaded != _current.id) {
        // Restored from the last session: fetch the stream now.
        play(_current, null, _startAt);
        return;
      } else {
        _wantPlay = !_wantPlay;
        _wantPlay ? unawaited(_resume(_token)) : unawaited(_audio.pause());
      }
      _watchBuffer();
      notifyListeners();
      _saveSession();
      return;
    }
    started = true;
    if (playing) {
      _base = position;
      _clock
        ..stop()
        ..reset();
      _watch?.cancel();
      _watch = null;
    } else {
      _clock.start();
      _keepWatching();
    }
    notifyListeners();
  }

  void skip(int by) {
    if (_queue.isEmpty) return;
    direction = by.sign;
    var i = _at(_current);
    if (shuffle && by > 0 && _queue.length > 1) {
      final others = [
        for (final t in _queue)
          if (!t.locked &&
              t.id != _current.id &&
              (!Downloads.instance.offline ||
                  Downloads.instance.saved.containsKey(t.id)))
            t,
      ];
      var open = [
        for (final t in others)
          if (!_heard.contains(t.id)) t,
      ];
      // Everything has had its turn: start another round.
      if (open.isEmpty) {
        _heard.clear();
        open = others;
      }
      if (open.isNotEmpty) play(open[_random.nextInt(open.length)]);
      return;
    }
    // Back in shuffle means the song that was really on before.
    if (shuffle && by < 0) {
      _heard.remove(_current.id);
      while (_heard.isNotEmpty) {
        final id = _heard.removeLast();
        final j = _queue.indexWhere((t) => t.id == id && !t.locked);
        if (j >= 0) {
          play(_queue[j]);
          return;
        }
      }
    }
    // Step over protected tracks, which cannot be played.
    for (var n = 0; n < _queue.length; n++) {
      i = (i + by) % _queue.length;
      if (!_queue[i].locked &&
          (!Downloads.instance.offline ||
              Downloads.instance.saved.containsKey(_queue[i].id))) {
        play(_queue[i]);
        return;
      }
    }
  }

  /// The "back" button: restarts the song unless it has only just begun.
  void previous() {
    if (position > const Duration(seconds: 4)) {
      seek(0);
    } else {
      skip(-1);
    }
  }

  void seek(double fraction) {
    if (!fraction.isFinite || (!canSeek && fraction != 0)) return;
    final to = duration * fraction.clamp(0.0, 1.0);
    if (!_current.live) {
      _base = to;
      _clock.reset();
    } else if (_loaded == _current.id) {
      _stableFrom = null;
      _lastGood = to;
      final token = _token;
      unawaited(
        _audio.seek(to).catchError((Object e) => _failPlayback(token, e)),
      );
    } else {
      _startAt = to;
    }
    notifyListeners();
    _saveSession();
  }

  void playNext(Track t) {
    if (t.locked || t.id == _current.id) return;
    _queue.removeWhere((e) => e.id == t.id);
    _queue.insert(_at(_current) + 1, t);
    notifyListeners();
    _saveSession();
  }

  /// Takes a track out of the queue; the one playing stays.
  void removeFromQueue(Track t) {
    if (t.id == _current.id) return;
    _queue.removeWhere((e) => e.id == t.id);
    notifyListeners();
    _saveSession();
  }

  /// The current song and everything after it.
  List<Track> get upcoming {
    final i = _at(_current);
    return i < 0 ? [_current, ..._queue] : _queue.sublist(i);
  }

  /// Moves a track within [upcoming]; the current one stays first.
  void moveUpcoming(int from, int to) {
    final base = _at(_current);
    if (base < 0 || from <= 0 || from >= _queue.length - base) return;
    final t = _queue.removeAt(base + from);
    _queue.insert((base + to.clamp(1, _queue.length - base)), t);
    notifyListeners();
    _saveSession();
  }

  void addToQueue(Track t) {
    if (t.locked || _queue.any((e) => e.id == t.id)) return;
    _queue.add(t);
    notifyListeners();
    _saveSession();
  }

  void toggleShuffle() {
    shuffle = !shuffle;
    // The current song counts as heard from the start.
    _heard
      ..clear()
      ..add(_current.id);
    notifyListeners();
    _saveSession();
  }

  void toggleRepeat() {
    repeat = !repeat;
    notifyListeners();
    _saveSession();
  }

  void like(Track track) {
    if (isLiked(track)) {
      likedTracks.removeWhere((e) => e.id == track.id);
    } else {
      likedTracks.insert(0, track);
      if (wave && track.id == _current.id) {
        Taste.instance.loved(track);
        _adaptWave();
      }
    }
    Store.write('likes', [for (final t in likedTracks) t.toJson()]);
    notifyListeners();
  }

  // ------------------------------------------------------------- session

  /// Remembers the queue and the place in the song, so that the next launch
  /// continues where this one stopped.
  void _saveSession() {
    if (!_current.live || !started) return;
    _autosave ??= Timer.periodic(const Duration(seconds: 10), (_) {
      if (_wantPlay && !loading) _saveSession();
    });
    final i = _queue.indexWhere((t) => t.id == _current.id);
    // At most 60 tracks around the current one.
    final start = max(0, i - 20);
    final part = _queue.skip(start).take(60);
    Store.write('session', {
      'queue': [for (final t in part) t.toJson()],
      'current': _current.toJson(),
      'position': position.inMilliseconds,
      'rate': _rate,
      'shuffle': shuffle,
      'repeat': repeat,
      'wave': wave,
      'playlistOrigin': _playlistOrigin,
    });
  }

  /// Puts back a saved session, paused.
  void restore(Object? saved) {
    if (saved is! Map) return;
    try {
      final current = Track.fromJson(saved['current'] as Map);
      final queue = Track.listFrom(saved['queue']);
      final i = queue.indexWhere((t) => t.id == current.id);
      if (i < 0) {
        queue.insert(0, current);
      } else {
        queue[i] = current;
      }
      final position = saved['position'];
      if (position is! int) return;
      _queue = queue;
      _current = current;
      _startAt = Duration(milliseconds: max(0, position));
      final speed = saved['rate'];
      if (speed is num && rates.contains(speed)) _rate = speed.toDouble();
      shuffle = saved['shuffle'] == true;
      repeat = saved['repeat'] == true;
      wave = saved['wave'] == true;
      final origin = saved['playlistOrigin'];
      _playlistOrigin = !wave && origin is String ? origin : null;
    } catch (e) {
      debugPrint('muse: cannot restore the session: $e');
    }
  }

  void _keepWatching() {
    _watch ??= Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (position >= _current.length) {
        repeat ? play(_current) : skip(1);
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    if (_saveLevel?.isActive == true)
      unawaited(Store.write('music_level', _level.value));
    _saveLevel?.cancel();
    _level.dispose();
    _stall?.cancel();
    ++_token;
    _loaded = null;
    _watch?.cancel();
    _listen?.cancel();
    _early?.cancel();
    _noticeTimer?.cancel();

    _autosave?.cancel();
    _sleep?.cancel();
    _audio_?.dispose();
    super.dispose();
  }
}

class PlayerScope extends InheritedNotifier<Player> {
  const PlayerScope({super.key, required Player player, required super.child})
    : super(notifier: player);

  static Player of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerScope>()!.notifier!;
}

/// The address to play a saved file from. Saved songs are kept as
/// `audio.bin`; Android looks inside the file, but the iPhone's player goes
/// by the extension and refuses `.bin` (error -11828). There the file gets a
/// link beside it named after what the first bytes say it is.
Future<String> playableFile(File file) async {
  if (!Platform.isIOS) return file.uri.toString();
  try {
    final ext = await sniffAudio(file);
    if (ext == null) return file.uri.toString();
    final link = Link('${file.parent.path}/audio.$ext');
    if (!await link.exists()) {
      // Relative, so it survives the app's folder moving on an update.
      await link.create('audio.bin');
    }
    return Uri.file(link.path).toString();
  } catch (e) {
    debugPrint('muse: no playable name for ${file.path}: $e');
    return file.uri.toString();
  }
}

/// The audio format from a file's first bytes, as a file extension.
Future<String?> sniffAudio(File file) async {
  final raf = await file.open();
  try {
    return audioExtension(await raf.read(16));
  } finally {
    await raf.close();
  }
}

String? audioExtension(List<int> b) {
  bool at(int i, String s) =>
      b.length >= i + s.length &&
      String.fromCharCodes(b.sublist(i, i + s.length)) == s;
  if (at(0, 'ID3')) return 'mp3';
  if (at(4, 'ftyp')) return 'm4a';
  if (at(0, 'fLaC')) return 'flac';
  if (at(0, 'RIFF') && at(8, 'WAVE')) return 'wav';
  if (at(0, 'FORM')) return 'aiff';
  if (at(0, 'caff')) return 'caf';
  if (at(0, 'OggS')) return 'ogg';
  if (b.length >= 2 && b[0] == 0xFF && (b[1] & 0xE0) == 0xE0) {
    // A bare frame: layer bits 00 mean AAC in ADTS, anything else is MPEG.
    return (b[1] & 0x06) == 0 ? 'aac' : 'mp3';
  }
  return null;
}

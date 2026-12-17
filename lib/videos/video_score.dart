import 'dart:math' as math;
import 'dart:typed_data';

import 'video_storyboard.dart';

const scoreRate = 48000;

/// Original stereo score, synthesized offline. Each cut lands on a downbeat,
/// with a short pickup leading into the closing title. No samples or network.
Float32List composeScore(VideoSettings settings, VideoBoard board) {
  final length = settings.seconds * scoreRate;
  final pcm = Float32List(length * 2);
  final mountain = settings.music == MusicStyle.mountain;

  // A damped sinusoid with a soft attack. Rotate a complex oscillator instead
  // of evaluating trigonometric functions for every sample of every partial.
  void tone(
    double time,
    double hz,
    double level,
    double decay,
    double pan, {
    double attack = .008,
    double duration = 4,
  }) {
    final start = (time * scoreRate).round();
    final samples = math.min((duration * scoreRate).round(), length - start);
    if (samples <= 0) return;
    final left = level * math.sqrt((1 - pan) / 2),
        right = level * math.sqrt((1 + pan) / 2);
    final step = 2 * math.pi * hz / scoreRate;
    final fall = math.exp(-1 / (scoreRate * decay));
    final c = math.cos(step) * fall, s = math.sin(step) * fall;
    var re = 1.0, im = 0.0;
    final rise = 1 / (scoreRate * attack);
    final release = 1 / math.min(samples * .28, scoreRate * .36);
    for (var i = 0; i < samples; i++) {
      final env =
          math.min(1.0, i * rise) * math.min(1.0, (samples - i) * release);
      final v = im * env;
      final k = 2 * (i + start);
      pcm[k] += left * v;
      pcm[k + 1] += right * v;
      final prev = re;
      re = c * prev - s * im;
      im = s * prev + c * im;
    }
  }

  // D pentatonic. Detuned upper partials give the struck bell its tail.
  double pitch(int degree) => 146.8324 * math.pow(2, degree / 12);
  void strike(
    double t,
    int degree,
    double level,
    double pan, {
    bool bell = false,
  }) {
    final f = pitch(degree);
    final decay = bell
        ? 1.38
        : mountain
        ? .43
        : .82;
    tone(t, f, level, decay, pan);
    tone(
      t,
      f * (bell ? 2.034 : 2.002),
      level * .4,
      decay * .64,
      -pan,
      attack: .003,
    );
    tone(
      t,
      f * (bell ? 2.71 : 3.007),
      level * .18,
      decay * .36,
      pan,
      attack: .002,
    );
    if (bell) tone(t, f * 4.19, level * .09, .67, -pan);
    if (!mountain) tone(t, f * 1.003, level * .42, decay, -pan);
  }

  final boundaries = <double>[
    0,
    for (final shot in board.shots.skip(1))
      (shot.start + board.overlap / 2) / VideoSettings.fps,
    settings.seconds.toDouble(),
  ];
  const patterns = [
    [12, 19, 21, 19, 16, 14],
    [16, 19, 24, 26, 24, 21],
    [19, 21, 26, 28, 26, 24],
    [21, 19, 16, 14, 16, 19],
  ];
  const basses = [0, -3, -5, -5];
  var phrase = 0;
  for (var i = 0; i < boundaries.length - 1; i++) {
    final start = boundaries[i], span = boundaries[i + 1] - start;
    // Split long holds into phrases, avoid a cascade of notes on fast cuts.
    final parts = math.max(1, (span / 3.6).round());
    final bar = span / parts;
    for (var part = 0; part < parts; part++, phrase++) {
      final time = start + part * bar;
      final last = i == boundaries.length - 2 && part == parts - 1;
      final root = last ? 0 : basses[phrase % 4];
      final chord = root == -3
          ? [root, 4, 9]
          : root == -5
          ? [root, 2, 7]
          : [0, 7, 16];
      for (final (v, degree) in chord.indexed) {
        final f = pitch(degree);
        final side = (v - 1) * .48;
        tone(
          time,
          f,
          .26,
          bar * 2,
          side,
          attack: math.min(.34, bar * .25),
          duration: bar + .4,
        );
        tone(
          time,
          f * 1.004,
          .16,
          bar * 2,
          -side,
          attack: .19,
          duration: bar + .42,
        );
      }
      tone(
        time,
        pitch(root) / 2,
        .42,
        bar * .71,
        0,
        attack: .055,
        duration: bar + .2,
      );
      if (phrase == 0 || last) {
        strike(time + .025, last ? 12 : 0, .66, -.12, bell: mountain);
      }
      final notes = last
          ? const [24, 19, 16, 12]
          : patterns[phrase % patterns.length];
      final n = math.min(notes.length, math.max(1, (bar / .52).round()));
      for (var j = 0; j < n; j++) {
        final beat = (last ? .70 : .92) * bar / n;
        final note = last && j == n - 1 ? 12 : notes[j];
        strike(
          time + beat * (j + .14),
          note,
          j == 0 ? .48 : .34,
          j.isEven ? .31 : -.29,
        );
      }
    }
  }

  // Short cross-channel reflections, then a common peak limiter and fade.
  final delay = (scoreRate * .177).round() * 2;
  var peak = .001;
  for (var i = 0; i < pcm.length; i++) {
    if (i >= delay) pcm[i] += pcm[(i - delay) ^ 1] * .24;
    final sample = i ~/ 2;
    pcm[i] *=
        math.min(1, sample / (scoreRate * .055)) *
        math.min(1, (length - 1 - sample) / (scoreRate * .75));
    peak = math.max(peak, pcm[i].abs());
  }
  final gain = .91 * settings.volume.clamp(0, 1) / peak;
  for (var i = 0; i < pcm.length; i++) {
    pcm[i] *= gain;
  }
  return pcm;
}

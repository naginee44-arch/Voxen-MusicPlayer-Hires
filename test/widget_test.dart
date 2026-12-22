import 'package:flutter_test/flutter_test.dart';
import 'package:sonic_flow_player/models/track.dart';
import 'package:sonic_flow_player/services/lyrics_service.dart';

void main() {
  test('Track Hi-Res detection and formatting', () {
    const flacTrack = Track(
      id: '/music/test.flac',
      path: '/music/test.flac',
      folderPath: '/music',
      title: 'Test Song',
      artist: 'Test Artist',
      album: 'Test Album',
      format: 'FLAC',
      bitrate: 1411000,
      sampleRate: 96000,
      fileSizeBytes: 31457280,
      duration: Duration(minutes: 4, seconds: 12),
    );

    expect(flacTrack.isHiRes, true);
    expect(flacTrack.formattedSampleRate, '96 kHz');
    expect(flacTrack.formattedBitrate, '1411 kbps');
    expect(flacTrack.formattedFileSize, '30.00 MB');
  });

  test('EqPreset defaults are available', () {
    expect(EqPreset.defaults.length, greaterThanOrEqualTo(5));
    expect(EqPreset.defaults.first.name, 'Flat');
  });

  test('LyricsService parses synced LRC timestamps accurately', () {
    const sampleLrc = '''
[00:12.50] First synced line
[01:05.20] Second synced line
''';
    final result = LyricsService.parseLyricsText(
      sampleLrc,
      sourceLabel: 'test',
    );
    expect(result.isSynced, true);
    expect(result.lines.length, 2);
    expect(result.lines[0].text, 'First synced line');
    expect(result.lines[0].timestamp, const Duration(seconds: 12, milliseconds: 500));
    expect(result.lines[1].timestamp, const Duration(minutes: 1, seconds: 5, milliseconds: 200));
  });
}

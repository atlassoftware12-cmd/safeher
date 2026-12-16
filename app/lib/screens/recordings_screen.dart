import 'package:material_ui/material_ui.dart';

import '../services/native.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Audio recorded during her SOS alerts, kept only on this phone (the server copy is
/// deleted when she ends the SOS). She can play clips, save them to Downloads for the
/// police, or delete them.
class RecordingsScreen extends StatefulWidget {
  const RecordingsScreen({super.key});
  @override
  State<RecordingsScreen> createState() => _RecordingsScreenState();
}

class _RecordingsScreenState extends State<RecordingsScreen> {
  List<RecordingSession>? _sessions;
  String? _playing;

  @override
  void initState() {
    super.initState();
    Native.playbackDone.addListener(_onDone);
    _load();
  }

  @override
  void dispose() {
    Native.playbackDone.removeListener(_onDone);
    Native.stopClip();
    super.dispose();
  }

  void _onDone() {
    if (mounted) setState(() => _playing = null);
  }

  Future<void> _load() async {
    final list = await Native.recordings();
    if (mounted) setState(() => _sessions = list.where((s) => s.clips.isNotEmpty || s.recording).toList());
  }

  Future<void> _toggle(RecordingClip c) async {
    if (_playing == c.path) {
      await Native.stopClip();
      setState(() => _playing = null);
      return;
    }
    final ok = await Native.playClip(c.path);
    if (!mounted) return;
    if (ok) {
      setState(() => _playing = c.path);
    } else {
      showInfo(context, 'This clip could not be played.');
    }
  }

  Future<void> _save(RecordingSession s) async {
    final n = await Native.saveRecording(s.id);
    if (!mounted) return;
    showInfo(context, switch (n) {
      -1 => 'Saving to Downloads needs Android 10 or newer.',
      0 => 'Nothing to save yet.',
      _ => 'Saved $n clip${n == 1 ? '' : 's'} to Downloads/SafeHer',
    });
  }

  Future<void> _delete(RecordingSession s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this recording?'),
        content: Text('${s.clips.length} clip${s.clips.length == 1 ? '' : 's'} from ${formatDate(s.startedAt)} '
            'will be removed from this phone. Copies you saved to Downloads stay.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.sos),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete recording'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await Native.stopClip();
    await Native.deleteRecording(s.id);
    _playing = null;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final sessions = _sessions;
    return Scaffold(
      appBar: AppBar(title: const Text('My recordings')),
      body: sessions == null
          ? const Center(child: CircularProgressIndicator())
          : sessions.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text('No recordings yet. When an SOS is sent, SafeHer records the sound around you here.',
                        textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted, height: 1.45)),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
                    for (final s in sessions) ...[
                      Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('SOS · ${formatDate(s.startedAt)}', style: Theme.of(context).textTheme.titleMedium),
                            Text(s.recording ? 'Recording now…' : '${formatDuration(s.total)} in ${s.clips.length} clips',
                                style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                          ]),
                        ),
                        IconButton(
                          tooltip: 'Save to Downloads',
                          onPressed: () => _save(s),
                          icon: const Icon(Icons.download_outlined),
                        ),
                        IconButton(
                          tooltip: 'Delete recording',
                          onPressed: s.recording ? null : () => _delete(s),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ]),
                      const SizedBox(height: 8),
                      Card(
                        child: Column(children: [
                          for (final (i, c) in s.clips.indexed) ...[
                            if (i > 0) const Divider(indent: 56),
                            ListTile(
                              leading: IconButton(
                                tooltip: _playing == c.path ? 'Stop' : 'Play',
                                onPressed: () => _toggle(c),
                                icon: Icon(_playing == c.path ? Icons.stop_circle_outlined : Icons.play_circle_outline,
                                    color: AppColors.sos, size: 30),
                              ),
                              title: Text('Clip ${c.seq + 1} · ${formatTime(c.recordedAt)}'),
                              subtitle: Text('${formatDuration(c.duration)} · ${(c.bytes / 1024).round()} KB'),
                            ),
                          ],
                        ]),
                      ),
                      const SizedBox(height: 24),
                    ],
                  ]),
                ),
    );
  }
}

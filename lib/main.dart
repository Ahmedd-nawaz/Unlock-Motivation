import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

const _launchChannel = MethodChannel('com.example.unlock_motivation/launch');
final navigatorKey = GlobalKey<NavigatorState>();

void main() {
  runApp(const UnlockMotivationApp());
}

class UnlockMotivationApp extends StatelessWidget {
  const UnlockMotivationApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      title: 'Unlock Motivation',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.deepPurple,
          brightness: Brightness.dark,
        ),
      ),
      home: const LaunchDecider(),
    );
  }
}

// ---------------------------------------------------------------------------
// PLAYLIST MANAGER
// ---------------------------------------------------------------------------

class PlaylistManager {
  static const _keyPaths = 'playlist_paths';
  static const _keyIndex = 'playlist_current_index';
  static const _keyShuffle = 'shuffle_enabled';

  static Future<List<String>> loadPaths() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_keyPaths) ?? [];
  }

  static Future<void> savePaths(List<String> paths) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_keyPaths, paths);
  }

  static Future<bool> isShuffleEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyShuffle) ?? false;
  }

  static Future<void> setShuffleEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyShuffle, value);
  }

  static Future<String?> pickNextAndAdvance() async {
    final prefs = await SharedPreferences.getInstance();
    final paths = prefs.getStringList(_keyPaths) ?? [];
    if (paths.isEmpty) return null;
    if (paths.length == 1) return paths.first;

    final shuffle = prefs.getBool(_keyShuffle) ?? false;
    final lastIndex = prefs.getInt(_keyIndex) ?? -1;

    int nextIndex;
    if (shuffle) {
      final random = Random();
      do {
        nextIndex = random.nextInt(paths.length);
      } while (nextIndex == lastIndex);
    } else {
      nextIndex = (lastIndex + 1) % paths.length;
    }

    await prefs.setInt(_keyIndex, nextIndex);
    return paths[nextIndex];
  }
}

// ---------------------------------------------------------------------------
// VOLUME SETTINGS
// ---------------------------------------------------------------------------

class VolumeSettings {
  static const _keyVolume = 'playback_volume';

  static Future<double> load() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_keyVolume) ?? 1.0;
  }

  static Future<void> save(double value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyVolume, value);
  }
}

// ---------------------------------------------------------------------------
// TRIGGER SETTINGS
// ---------------------------------------------------------------------------

enum TriggerMode {
  everyUnlock,
  everyXUnlocks,
  oncePerDay,
  betweenHours,
  everyXMinutes,
}

extension TriggerModeLabel on TriggerMode {
  String get label {
    switch (this) {
      case TriggerMode.everyUnlock:
        return 'Every unlock';
      case TriggerMode.everyXUnlocks:
        return 'Every X unlocks';
      case TriggerMode.oncePerDay:
        return 'Once per day';
      case TriggerMode.betweenHours:
        return 'Between selected hours';
      case TriggerMode.everyXMinutes:
        return 'Every X minutes';
    }
  }

  IconData get icon {
    switch (this) {
      case TriggerMode.everyUnlock:
        return Icons.lock_open;
      case TriggerMode.everyXUnlocks:
        return Icons.repeat;
      case TriggerMode.oncePerDay:
        return Icons.today;
      case TriggerMode.betweenHours:
        return Icons.schedule;
      case TriggerMode.everyXMinutes:
        return Icons.timer;
    }
  }
}

class TriggerSettings {
  static const _keyMode = 'trigger_mode';
  static const _keyXUnlocks = 'trigger_x_unlocks';
  static const _keyStartHour = 'trigger_start_hour';
  static const _keyEndHour = 'trigger_end_hour';
  static const _keyXMinutes = 'trigger_x_minutes';

  final TriggerMode mode;
  final int xUnlocks;
  final int startHour;
  final int endHour;
  final int xMinutes;

  TriggerSettings({
    required this.mode,
    required this.xUnlocks,
    required this.startHour,
    required this.endHour,
    required this.xMinutes,
  });

  TriggerSettings copyWith({
    TriggerMode? mode,
    int? xUnlocks,
    int? startHour,
    int? endHour,
    int? xMinutes,
  }) {
    return TriggerSettings(
      mode: mode ?? this.mode,
      xUnlocks: xUnlocks ?? this.xUnlocks,
      startHour: startHour ?? this.startHour,
      endHour: endHour ?? this.endHour,
      xMinutes: xMinutes ?? this.xMinutes,
    );
  }

  static Future<TriggerSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final modeName = prefs.getString(_keyMode) ?? TriggerMode.everyUnlock.name;
    final mode = TriggerMode.values.firstWhere(
      (m) => m.name == modeName,
      orElse: () => TriggerMode.everyUnlock,
    );
    return TriggerSettings(
      mode: mode,
      xUnlocks: prefs.getInt(_keyXUnlocks) ?? 3,
      startHour: prefs.getInt(_keyStartHour) ?? 8,
      endHour: prefs.getInt(_keyEndHour) ?? 22,
      xMinutes: prefs.getInt(_keyXMinutes) ?? 30,
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyMode, mode.name);
    await prefs.setInt(_keyXUnlocks, xUnlocks);
    await prefs.setInt(_keyStartHour, startHour);
    await prefs.setInt(_keyEndHour, endHour);
    await prefs.setInt(_keyXMinutes, xMinutes);
  }
}

// ---------------------------------------------------------------------------
// LAUNCH ROUTING
// ---------------------------------------------------------------------------

class LaunchDecider extends StatefulWidget {
  const LaunchDecider({super.key});

  @override
  State<LaunchDecider> createState() => _LaunchDeciderState();
}

class _LaunchDeciderState extends State<LaunchDecider> {
  bool _checked = false;
  bool _showVideo = false;
  String? _videoToPlay;

  @override
  void initState() {
    super.initState();
    _listenForRelaunch();
    _decide();
  }

  void _listenForRelaunch() {
    _launchChannel.setMethodCallHandler((call) async {
      if (call.method == 'onUnlockRelaunch') {
        final path = await PlaylistManager.pickNextAndAdvance();
        if (path != null) {
          navigatorKey.currentState?.push(
            MaterialPageRoute(
              builder: (_) => FullscreenVideoPlayer(videoPath: path),
            ),
          );
        }
      }
    });
  }

  Future<void> _decide() async {
    bool launchedByUnlock = false;
    try {
      launchedByUnlock =
          await _launchChannel.invokeMethod<bool>('wasLaunchedByUnlock') ??
              false;
    } on PlatformException {
      launchedByUnlock = false;
    }

    String? path;
    if (launchedByUnlock) {
      path = await PlaylistManager.pickNextAndAdvance();
    }

    setState(() {
      _showVideo = launchedByUnlock && path != null;
      _videoToPlay = path;
      _checked = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_checked) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: SizedBox.shrink(),
      );
    }

    if (_showVideo && _videoToPlay != null) {
      return FullscreenVideoPlayer(videoPath: _videoToPlay!);
    }

    return const HomeScreen();
  }
}

// ---------------------------------------------------------------------------
// HOME SCREEN
// ---------------------------------------------------------------------------

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<String> _playlist = [];
  bool _shuffle = false;
  double _volume = 1.0;
  TriggerSettings? _settings;

  @override
  void initState() {
    super.initState();
    _loadPlaylist();
    _loadShuffle();
    _loadVolume();
    _loadSettings();
  }

  Future<void> _loadPlaylist() async {
    final paths = await PlaylistManager.loadPaths();
    setState(() => _playlist = paths);
  }

  Future<void> _loadShuffle() async {
    final value = await PlaylistManager.isShuffleEnabled();
    setState(() => _shuffle = value);
  }

  Future<void> _loadVolume() async {
    final value = await VolumeSettings.load();
    setState(() => _volume = value);
  }

  Future<void> _onVolumeChanged(double value) async {
    setState(() => _volume = value);
    await VolumeSettings.save(value);
  }

  Future<void> _loadSettings() async {
    final settings = await TriggerSettings.load();
    setState(() => _settings = settings);
  }

  Future<void> _addVideos() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.video,
      allowMultiple: true,
    );
    if (result == null) return;

    final newPaths = result.files
        .map((f) => f.path)
        .whereType<String>()
        .where((p) => !_playlist.contains(p))
        .toList();

    if (newPaths.isEmpty) return;

    final updated = [..._playlist, ...newPaths];
    await PlaylistManager.savePaths(updated);
    setState(() => _playlist = updated);
  }

  Future<void> _removeVideo(String path) async {
    final updated = [..._playlist]..remove(path);
    await PlaylistManager.savePaths(updated);
    setState(() => _playlist = updated);
  }

  Future<void> _reorder(int oldIndex, int newIndex) async {
    final updated = [..._playlist];
    if (newIndex > oldIndex) newIndex -= 1;
    final item = updated.removeAt(oldIndex);
    updated.insert(newIndex, item);
    await PlaylistManager.savePaths(updated);
    setState(() => _playlist = updated);
  }

  Future<void> _toggleShuffle(bool value) async {
    await PlaylistManager.setShuffleEnabled(value);
    setState(() => _shuffle = value);
  }

  Future<void> _playNow() async {
    if (_playlist.isEmpty) return;
    final path = await PlaylistManager.pickNextAndAdvance();
    if (path == null || !mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FullscreenVideoPlayer(videoPath: path),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Unlock Motivation'),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _PlaylistCard(
            playlist: _playlist,
            shuffle: _shuffle,
            onAdd: _addVideos,
            onRemove: _removeVideo,
            onReorder: _reorder,
            onShuffleChanged: _toggleShuffle,
            onPlayNow: _playlist.isEmpty ? null : _playNow,
          ),
          const SizedBox(height: 16),
          _VolumeCard(volume: _volume, onChanged: _onVolumeChanged),
          const SizedBox(height: 16),
          if (_settings != null)
            _TriggerSettingsCard(initialSettings: _settings!),
        ],
      ),
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  final List<String> playlist;
  final bool shuffle;
  final VoidCallback onAdd;
  final ValueChanged<String> onRemove;
  final void Function(int, int) onReorder;
  final ValueChanged<bool> onShuffleChanged;
  final VoidCallback? onPlayNow;

  const _PlaylistCard({
    required this.playlist,
    required this.shuffle,
    required this.onAdd,
    required this.onRemove,
    required this.onReorder,
    required this.onShuffleChanged,
    required this.onPlayNow,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.playlist_play,
                    color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                const Text('Playlist',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const Spacer(),
                Text('${playlist.length} video${playlist.length == 1 ? '' : 's'}',
                    style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Shuffle'),
              subtitle: const Text('Play videos in random order'),
              secondary: const Icon(Icons.shuffle),
              value: shuffle,
              onChanged: onShuffleChanged,
            ),
            const SizedBox(height: 8),
            if (playlist.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'No videos yet — tap "Add Videos" below',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: ReorderableListView.builder(
                  shrinkWrap: true,
                  itemCount: playlist.length,
                  onReorder: onReorder,
                  itemBuilder: (context, index) {
                    final path = playlist[index];
                    final name = path.split('/').last;
                    return ListTile(
                      key: ValueKey(path),
                      dense: true,
                      leading: CircleAvatar(
                        radius: 14,
                        child: Text('${index + 1}',
                            style: const TextStyle(fontSize: 12)),
                      ),
                      title: Text(name, overflow: TextOverflow.ellipsis),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => onRemove(path),
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onAdd,
                    icon: const Icon(Icons.add),
                    label: const Text('Add Videos'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onPlayNow,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Play Now'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _VolumeCard extends StatelessWidget {
  final double volume;
  final ValueChanged<double> onChanged;

  const _VolumeCard({required this.volume, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final percent = (volume * 100).round();
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  volume == 0 ? Icons.volume_off : Icons.volume_up,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                const Text('Volume',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const Spacer(),
                Text('$percent%'),
              ],
            ),
            Slider(
              value: volume,
              min: 0.0,
              max: 1.0,
              divisions: 20,
              label: '$percent%',
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}

// Holds a local DRAFT of settings, only persisted when "Save" is tapped.
class _TriggerSettingsCard extends StatefulWidget {
  final TriggerSettings initialSettings;
  const _TriggerSettingsCard({required this.initialSettings});

  @override
  State<_TriggerSettingsCard> createState() => _TriggerSettingsCardState();
}

class _TriggerSettingsCardState extends State<_TriggerSettingsCard> {
  late TriggerSettings _draft;
  late TextEditingController _xUnlocksCtrl;
  late TextEditingController _startHourCtrl;
  late TextEditingController _endHourCtrl;
  late TextEditingController _xMinutesCtrl;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _draft = widget.initialSettings;
    _xUnlocksCtrl = TextEditingController(text: _draft.xUnlocks.toString());
    _startHourCtrl = TextEditingController(text: _draft.startHour.toString());
    _endHourCtrl = TextEditingController(text: _draft.endHour.toString());
    _xMinutesCtrl = TextEditingController(text: _draft.xMinutes.toString());
  }

  @override
  void dispose() {
    _xUnlocksCtrl.dispose();
    _startHourCtrl.dispose();
    _endHourCtrl.dispose();
    _xMinutesCtrl.dispose();
    super.dispose();
  }

  void _markDirty() => setState(() => _dirty = true);

  Future<void> _save() async {
    final settings = _draft.copyWith(
      xUnlocks: int.tryParse(_xUnlocksCtrl.text) ?? _draft.xUnlocks,
      startHour: (int.tryParse(_startHourCtrl.text) ?? _draft.startHour)
          .clamp(0, 23),
      endHour: (int.tryParse(_endHourCtrl.text) ?? _draft.endHour).clamp(0, 23),
      xMinutes: int.tryParse(_xMinutesCtrl.text) ?? _draft.xMinutes,
    );
    await settings.save();
    setState(() {
      _draft = settings;
      _dirty = false;
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Settings saved'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.tune, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                const Text('When to play',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 16),
            ...TriggerMode.values.map((mode) => RadioListTile<TriggerMode>(
                  contentPadding: EdgeInsets.zero,
                  value: mode,
                  groupValue: _draft.mode,
                  onChanged: (m) {
                    if (m == null) return;
                    setState(() => _draft = _draft.copyWith(mode: m));
                    _markDirty();
                  },
                  secondary: Icon(mode.icon),
                  title: Text(mode.label),
                )),
            if (_draft.mode == TriggerMode.everyXUnlocks)
              _buildField(
                controller: _xUnlocksCtrl,
                label: 'Play every N unlocks',
                hint: 'e.g. 3',
              ),
            if (_draft.mode == TriggerMode.betweenHours) ...[
              Row(
                children: [
                  Expanded(
                    child: _buildField(
                      controller: _startHourCtrl,
                      label: 'Start hour (0–23)',
                      hint: 'e.g. 8',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildField(
                      controller: _endHourCtrl,
                      label: 'End hour (0–23)',
                      hint: 'e.g. 22',
                    ),
                  ),
                ],
              ),
            ],
            if (_draft.mode == TriggerMode.everyXMinutes)
              _buildField(
                controller: _xMinutesCtrl,
                label: 'Minimum minutes between plays',
                hint: 'e.g. 30',
              ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.save_outlined),
                label: Text(_dirty ? 'Save Settings*' : 'Save Settings'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildField({
    required TextEditingController controller,
    required String label,
    required String hint,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        onChanged: (_) => _markDirty(),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// FULLSCREEN VIDEO PLAYER
// ---------------------------------------------------------------------------

class FullscreenVideoPlayer extends StatefulWidget {
  final String videoPath;
  const FullscreenVideoPlayer({super.key, required this.videoPath});

  @override
  State<FullscreenVideoPlayer> createState() => _FullscreenVideoPlayerState();
}

class _FullscreenVideoPlayerState extends State<FullscreenVideoPlayer> {
  late VideoPlayerController _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _enterFullscreen();
    _initPlayer();
  }

  void _enterFullscreen() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  void _exitFullscreen() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  Future<void> _initPlayer() async {
    _controller = VideoPlayerController.file(File(widget.videoPath));
    await _controller.initialize();
    final volume = await VolumeSettings.load();
    await _controller.setVolume(volume);
    setState(() => _ready = true);
    _controller.play();
    _controller.addListener(_checkIfFinished);
  }

  void _checkIfFinished() {
    final value = _controller.value;
    if (value.isInitialized &&
        !value.isPlaying &&
        value.position >= value.duration) {
      _closeApp();
    }
  }

  void _closeApp() {
    _exitFullscreen();
    SystemNavigator.pop();
  }

  @override
  void dispose() {
    _controller.removeListener(_checkIfFinished);
    _controller.dispose();
    _exitFullscreen();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: _ready
          ? Center(
              child: AspectRatio(
                aspectRatio: _controller.value.aspectRatio,
                child: VideoPlayer(_controller),
              ),
            )
          : const Center(child: CircularProgressIndicator()),
    );
  }
}
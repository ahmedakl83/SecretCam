import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:intl/intl.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'package:video_trimmer/video_trimmer.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Guard',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        primarySwatch: Colors.red,
        useMaterial3: true,
      ),
      home: const ModeSelectorScreen(),
    );
  }
}

class ModeSelectorScreen extends StatelessWidget {
  const ModeSelectorScreen({super.key});

  void _launchAction(BuildContext context, int mode) async {
    if (mode == 3) {
      Navigator.push(context, MaterialPageRoute(builder: (context) => const MainNavigationScreen()));
    } else {
      const platform = MethodChannel('com.example.cam/background_video');
      int cameraFacing = mode == 1 ? 1 : 0; // Mode 1: Front (QF), Mode 2: Back (QB)
      try {
        final prefs = await SharedPreferences.getInstance();
        final int intervals = prefs.getInt('intervals') ?? 1;
        final String videoQuality = prefs.getString('videoQuality') ?? 'HIGHEST';
        final int durationMs = intervals * 15 * 60 * 1000;

        Map<Permission, PermissionStatus> statuses = await [
          Permission.camera,
          Permission.microphone,
          Permission.notification,
        ].request();

        if (statuses[Permission.camera]!.isGranted && statuses[Permission.microphone]!.isGranted) {
          await platform.invokeMethod('startRecording', {
            'camera_facing': cameraFacing,
            'durationMs': durationMs,
            'split_interval_ms': 15 * 60 * 1000,
            'video_quality': videoQuality,
          });
          SystemChannels.platform.invokeMethod('SystemNavigator.pop');
        }
      } catch (e) {
        debugPrint("Action failed: $e");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 110,
              height: 110,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.red.withOpacity(0.15),
                    blurRadius: 25,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: ClipOval(
                child: Image.asset('Guard.png', fit: BoxFit.cover),
              ),
            ),
            const SizedBox(height: 50),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _buildModeButton(context, "QF", 1),
                const SizedBox(width: 24),
                _buildModeButton(context, "QB", 2),
              ],
            ),
            const SizedBox(height: 20),
            _buildSettingsButton(context),
          ],
        ),
      ),
    );
  }

  Widget _buildModeButton(BuildContext context, String label, int mode) {
    return InkWell(
      onTap: () => _launchAction(context, mode),
      borderRadius: BorderRadius.circular(45),
      child: Container(
        width: 85,
        height: 85,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withOpacity(0.05),
          border: Border.all(color: Colors.white12),
        ),
        child: Center(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Colors.white60,
              letterSpacing: 1.2,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSettingsButton(BuildContext context) {
    return InkWell(
      onTap: () => _launchAction(context, 3),
      borderRadius: BorderRadius.circular(30),
      child: Container(
        width: 194,
        height: 56,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          color: Colors.white.withOpacity(0.05),
          border: Border.all(color: Colors.white12),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.settings, size: 20, color: Colors.white60),
            SizedBox(width: 8),
            Text(
              "Settings",
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: Colors.white60,
                letterSpacing: 1.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  final PageController _pageController = PageController();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: PageView(
        controller: _pageController,
        children: const [
          RecorderScreen(),
          VideoListScreen(),
        ],
      ),
    );
  }
}

class RecorderScreen extends StatefulWidget {
  const RecorderScreen({super.key});

  @override
  State<RecorderScreen> createState() => _RecorderScreenState();
}

class _RecorderScreenState extends State<RecorderScreen> {
  static const platform = MethodChannel('com.example.cam/background_video');

  int _cameraFacing = 0;
  int _intervals = 1;
  String _videoQuality = 'HIGHEST';
  bool _isRecording = false;
  int _remainingSeconds = 0;
  Timer? _statusTimer;

  @override
  void initState() {
    super.initState();
    _loadSettings();
    _checkStatus();
    _statusTimer = Timer.periodic(const Duration(seconds: 1), (timer) => _checkStatus());
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _cameraFacing = prefs.getInt('cameraFacing') ?? 0;
      _intervals = prefs.getInt('intervals') ?? 1;
      _videoQuality = prefs.getString('videoQuality') ?? 'HIGHEST';
    });
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('cameraFacing', _cameraFacing);
    await prefs.setInt('intervals', _intervals);
    await prefs.setString('videoQuality', _videoQuality);
  }

  Future<void> _checkStatus() async {
    try {
      final Map<dynamic, dynamic>? status = await platform.invokeMethod('getStatus');
      if (status != null) {
        bool isRec = status['isRecording'] ?? false;
        int startTime = status['startTime'] ?? 0;
        int duration = status['duration'] ?? 0;

        if (isRec) {
          int elapsed = DateTime.now().millisecondsSinceEpoch - startTime;
          int remaining = (duration - elapsed) ~/ 1000;
          setState(() {
            _isRecording = true;
            _remainingSeconds = remaining > 0 ? remaining : 0;
            if (status['cameraFacing'] != null) _cameraFacing = status['cameraFacing'];
          });
        } else {
          if (_isRecording) {
            setState(() {
              _isRecording = false;
              _remainingSeconds = 0;
            });
          }
        }
      }
    } catch (e) {
      debugPrint("Status check failed: $e");
    }
  }

  Future<void> _startRecording() async {
    await _saveSettings();
    Map<Permission, PermissionStatus> statuses = await [
      Permission.camera,
      Permission.microphone,
      Permission.notification,
    ].request();

    if (statuses[Permission.camera]!.isGranted && statuses[Permission.microphone]!.isGranted) {
      int durationMs = _intervals * 15 * 60 * 1000;
      try {
        await platform.invokeMethod('startRecording', {
          'camera_facing': _cameraFacing,
          'durationMs': durationMs,
          'split_interval_ms': 15 * 60 * 1000,
          'video_quality': _videoQuality,
        });
        SystemChannels.platform.invokeMethod('SystemNavigator.pop');
      } on PlatformException catch (e) {
        debugPrint("Failed to start: '${e.message}'.");
      }
    }
  }

  Future<void> _stopRecording() async {
    try {
      await platform.invokeMethod('stopRecording');
      setState(() {
        _isRecording = false;
        _remainingSeconds = 0;
      });
    } on PlatformException catch (e) {
      debugPrint("Failed to stop: '${e.message}'.");
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white60),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings, color: Colors.white60),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const SettingsScreen()),
              ).then((_) => _loadSettings());
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Column(
            children: [
              _buildLogo(),
              const SizedBox(height: 20),
              if (_isRecording)
                _buildTimerDisplay()
              else ...[
                _buildSectionTitle("CAMERA SOURCE"),
                const SizedBox(height: 10),
                _buildCameraSelector(),
                const SizedBox(height: 30),
                _buildSectionTitle("RECORDING INTERVALS (15 MIN EACH)"),
                const SizedBox(height: 10),
                _buildIntervalPicker(),
              ],
              const Spacer(),
              _buildMainButton(),
              const SizedBox(height: 20),
              const Text("Swipe left for videos →", style: TextStyle(color: Colors.white24, fontSize: 12)),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLogo() {
    return Container(
      width: 130, height: 130,
      decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.red.withOpacity(0.2), blurRadius: 30, spreadRadius: 5)]),
      child: ClipOval(child: Image.asset('Guard.png', fit: BoxFit.cover)),
    ).animate().scale(delay: 200.ms, duration: 600.ms, curve: Curves.easeOutBack);
  }

  Widget _buildTimerDisplay() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.red.withOpacity(0.1), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.red.withOpacity(0.3))),
      child: Column(
        children: [
          const Icon(Icons.timer, color: Colors.red, size: 30),
          const SizedBox(height: 10),
          Text(
            _formatDuration(_remainingSeconds),
            style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Colors.red, letterSpacing: 2),
          ),
          const Text("TOTAL TIME REMAINING", style: TextStyle(color: Colors.redAccent, fontSize: 12, fontWeight: FontWeight.bold)),
        ],
      ),
    ).animate(onPlay: (c) => c.repeat(reverse: true)).fade(duration: 1.seconds);
  }

  Widget _buildCameraSelector() {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(color: Colors.white.withOpacity(0.05), borderRadius: BorderRadius.circular(15)),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _buildCameraButton("BACK", 0, Icons.camera_rear),
          _buildCameraButton("FRONT", 1, Icons.camera_front),
        ],
      ),
    );
  }

  Widget _buildIntervalPicker() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: BoxDecoration(color: Colors.white.withOpacity(0.05), borderRadius: BorderRadius.circular(15)),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(icon: const Icon(Icons.remove), onPressed: () => setState(() { if (_intervals > 1) _intervals--; _saveSettings(); })),
          Text("$_intervals", style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          IconButton(icon: const Icon(Icons.add), onPressed: () => setState(() { _intervals++; _saveSettings(); })),
          const SizedBox(width: 10),
          Text("(${_intervals * 15} MIN)", style: const TextStyle(color: Colors.white38)),
        ],
      ),
    );
  }

  Widget _buildMainButton() {
    return ElevatedButton(
      onPressed: _isRecording ? _stopRecording : _startRecording,
      style: ElevatedButton.styleFrom(
        backgroundColor: _isRecording ? Colors.grey.shade900 : Colors.red.shade700,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(65),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        elevation: 10,
      ),
      child: Text(_isRecording ? "STOP RECORDING" : "START RECORDER", style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 2, color: Colors.white60));
  }

  Widget _buildCameraButton(String label, int value, IconData icon) {
    bool isSelected = _cameraFacing == value;
    return GestureDetector(
      onTap: () { setState(() => _cameraFacing = value); _saveSettings(); },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 12),
        decoration: BoxDecoration(color: isSelected ? Colors.red.withOpacity(0.2) : Colors.transparent, borderRadius: BorderRadius.circular(10)),
        child: Row(children: [Icon(icon, size: 20, color: isSelected ? Colors.red : Colors.white60), const SizedBox(width: 10), Text(label, style: TextStyle(color: isSelected ? Colors.red : Colors.white60, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal))]),
      ),
    );
  }

  String _formatDuration(int totalSeconds) {
    int hours = totalSeconds ~/ 3600;
    int minutes = (totalSeconds % 3600) ~/ 60;
    int seconds = totalSeconds % 60;
    return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _selectedQuality = 'HIGHEST';
  int _intervals = 1;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _selectedQuality = prefs.getString('videoQuality') ?? 'HIGHEST';
      _intervals = prefs.getInt('intervals') ?? 1;
    });
  }

  Future<void> _saveIntervals(int val) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('intervals', val);
    setState(() {
      _intervals = val;
    });
  }

  Future<void> _saveQuality(String quality) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('videoQuality', quality);
    setState(() {
      _selectedQuality = quality;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text("Settings"),
        backgroundColor: Colors.black,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildSectionHeader("RECORDING DURATION"),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.05),
              borderRadius: BorderRadius.circular(15),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "${_intervals * 15} Minutes",
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "$_intervals interval${_intervals > 1 ? 's' : ''} (15m each)",
                      style: const TextStyle(color: Colors.white38, fontSize: 13),
                    ),
                  ],
                ),
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline, color: Colors.red),
                      onPressed: () {
                        if (_intervals > 1) _saveIntervals(_intervals - 1);
                      },
                    ),
                    Text(
                      "$_intervals",
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline, color: Colors.red),
                      onPressed: () {
                        _saveIntervals(_intervals + 1);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 25),
          _buildSectionHeader("VIDEO QUALITY"),
          const SizedBox(height: 10),
          _buildQualityOption("UHD (4K)", "UHD"),
          _buildQualityOption("FHD (1080p)", "FHD"),
          _buildQualityOption("HD (720p)", "HD"),
          _buildQualityOption("SD (480p)", "SD"),
          _buildQualityOption("LOW (Lowest)", "LOW"),
          _buildQualityOption("AUTO (Highest)", "HIGHEST"),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 2, color: Colors.white60));
  }

  Widget _buildQualityOption(String label, String value) {
    bool isSelected = _selectedQuality == value;
    return Card(
      color: isSelected ? Colors.red.withOpacity(0.1) : Colors.white.withOpacity(0.05),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      child: ListTile(
        title: Text(label, style: TextStyle(color: isSelected ? Colors.red : Colors.white)),
        trailing: isSelected ? const Icon(Icons.check_circle, color: Colors.red) : null,
        onTap: () => _saveQuality(value),
      ),
    );
  }
}

class VideoListScreen extends StatefulWidget {
  const VideoListScreen({super.key});

  @override
  State<VideoListScreen> createState() => _VideoListScreenState();
}

class _VideoListScreenState extends State<VideoListScreen> {
  List<File> _videos = [];

  @override
  void initState() {
    super.initState();
    _loadVideos();
  }

  Future<void> _loadVideos() async {
    final directory = await getExternalStorageDirectory();
    if (directory != null) {
      final moviesPath = "${directory.path}/Movies";
      final moviesDir = Directory(moviesPath);
      if (await moviesDir.exists()) {
        final files = moviesDir.listSync().whereType<File>().toList();
        files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
        setState(() { _videos = files; });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: const Text("Recorded Videos"), backgroundColor: Colors.black, elevation: 0),
      body: RefreshIndicator(
        onRefresh: _loadVideos,
        child: _videos.isEmpty
            ? const Center(child: Text("No videos found"))
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _videos.length,
                itemBuilder: (context, index) {
                  final file = _videos[index];
                  final date = file.lastModifiedSync();
                  final formattedDate = DateFormat('yyyy-MM-dd HH:mm:ss').format(date);

                  return Card(
                    color: Colors.white.withOpacity(0.05),
                    margin: const EdgeInsets.only(bottom: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                    child: ListTile(
                      leading: const Icon(Icons.video_file, color: Colors.red),
                      title: Text("Video $formattedDate", style: const TextStyle(fontSize: 14)),
                      subtitle: Text("${(file.lengthSync() / (1024 * 1024)).toStringAsFixed(2)} MB", style: const TextStyle(color: Colors.white38)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(icon: const Icon(Icons.share, size: 20), onPressed: () => Share.shareXFiles([XFile(file.path)])),
                          IconButton(icon: const Icon(Icons.delete, size: 20, color: Colors.grey), onPressed: () async { await file.delete(); _loadVideos(); }),
                        ],
                      ),
                      onTap: () {
                        Navigator.push(context, MaterialPageRoute(builder: (context) => VideoPlayerScreen(file: file))).then((_) => _loadVideos());
                      },
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class VideoPlayerScreen extends StatefulWidget {
  final File file;
  const VideoPlayerScreen({super.key, required this.file});

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  final Trimmer _trimmer = Trimmer();
  double _startValue = 0.0;
  double _endValue = 0.0;
  bool _isPlaying = false;
  bool _isProcessing = false;
  bool _isTrimming = false;

  @override
  void initState() {
    super.initState();
    _loadVideo();
  }

  void _loadVideo() {
    _trimmer.loadVideo(videoFile: widget.file);
  }

  Future<void> _saveVideo() async {
    setState(() => _isProcessing = true);
    await _trimmer.saveTrimmedVideo(
      startValue: _startValue,
      endValue: _endValue,
      onSave: (outputPath) async {
        setState(() => _isProcessing = false);
        if (outputPath != null) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Video saved successfully!")));

          // Move file to our Movies folder to ensure it shows in list
          final dir = await getExternalStorageDirectory();
          final fileName = "Trimmed_" + DateFormat('yyyyMMdd_HHmmss').format(DateTime.now()) + ".mp4";
          final finalPath = "${dir!.path}/Movies/$fileName";
          await File(outputPath).copy(finalPath);

          if (mounted) Navigator.pop(context);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(_isTrimming ? "Trim Video" : "Video Player"),
        backgroundColor: Colors.black,
        actions: [
          IconButton(
            icon: Icon(_isTrimming ? Icons.close : Icons.cut, color: Colors.redAccent),
            onPressed: () => setState(() => _isTrimming = !_isTrimming),
          ),
          if (_isTrimming)
            IconButton(
              icon: const Icon(Icons.save, color: Colors.green),
              onPressed: _isProcessing ? null : _saveVideo,
            ),
        ],
      ),
      body: Center(
        child: Container(
          padding: const EdgeInsets.only(bottom: 30),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (_isProcessing)
                const LinearProgressIndicator(color: Colors.red),
              Expanded(
                child: VideoViewer(trimmer: _trimmer),
              ),
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: TrimViewer(
                    trimmer: _trimmer,
                    viewerHeight: 50.0,
                    viewerWidth: MediaQuery.of(context).size.width,
                    durationStyle: DurationStyle.FORMAT_MM_SS,
                    maxVideoLength: const Duration(hours: 1),
                    onChangeStart: (value) => _startValue = value,
                    onChangeEnd: (value) => _endValue = value,
                    onChangePlaybackState: (value) => setState(() => _isPlaying = value),
                  ),
                ),
              ),
              TextButton(
                child: _isPlaying
                    ? const Icon(Icons.pause, size: 60.0, color: Colors.white)
                    : const Icon(Icons.play_arrow, size: 60.0, color: Colors.white),
                onPressed: () async {
                  bool playbackState = await _trimmer.videoPlaybackControl(
                    startValue: _startValue,
                    endValue: _endValue,
                  );
                  setState(() => _isPlaying = playbackState);
                },
              )
            ],
          ),
        ),
      ),
    );
  }
}

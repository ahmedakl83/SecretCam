import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import 'package:intl/intl.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cam Background Recorder',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        primarySwatch: Colors.red,
        useMaterial3: true,
      ),
      home: const MainNavigationScreen(),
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
  int _minutes = 0;
  int _seconds = 30;
  bool _isRecording = false;
  bool _isSecureMeActive = false;

  bool _motionDetection = false;
  bool _voiceDetection = false;
  bool _alarmOnMotion = false;
  double _motionSensitivity = 0.5;
  String? _alarmUri;

  Timer? _statusTimer;
  int _remainingSeconds = 0;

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
      _minutes = prefs.getInt('minutes') ?? 0;
      _seconds = prefs.getInt('seconds') ?? 30;
      _motionDetection = prefs.getBool('motionDetection') ?? false;
      _voiceDetection = prefs.getBool('voiceDetection') ?? false;
      _alarmOnMotion = prefs.getBool('alarmOnMotion') ?? false;
      _motionSensitivity = prefs.getDouble('motionSensitivity') ?? 0.5;
      _alarmUri = prefs.getString('alarmUri');
    });
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('cameraFacing', _cameraFacing);
    await prefs.setInt('minutes', _minutes);
    await prefs.setInt('seconds', _seconds);
    await prefs.setBool('motionDetection', _motionDetection);
    await prefs.setBool('voiceDetection', _voiceDetection);
    await prefs.setBool('alarmOnMotion', _alarmOnMotion);
    await prefs.setDouble('motionSensitivity', _motionSensitivity);
    if (_alarmUri != null) await prefs.setString('alarmUri', _alarmUri!);
  }

  Future<void> _checkStatus() async {
    try {
      final Map<dynamic, dynamic>? status = await platform.invokeMethod('getStatus');
      if (status != null) {
        bool isRec = status['isRecording'] ?? false;
        bool isSec = status['isSecureMode'] ?? false;
        int startTime = status['startTime'] ?? 0;
        int duration = status['duration'] ?? 0;

        if (isRec || isSec) {
          int elapsed = DateTime.now().millisecondsSinceEpoch - startTime;
          int remaining = (duration - elapsed) ~/ 1000;
          setState(() {
            _isRecording = isRec;
            _isSecureMeActive = isSec;
            _remainingSeconds = remaining > 0 ? remaining : 0;
            if (status['cameraFacing'] != null) _cameraFacing = status['cameraFacing'];
          });
        } else {
          if (_isRecording || _isSecureMeActive) {
            setState(() {
              _isRecording = false;
              _isSecureMeActive = false;
              _remainingSeconds = 0;
            });
          }
        }
      }
    } catch (e) {
      debugPrint("Status check failed: $e");
    }
  }

  Future<void> _pickRingtone() async {
    try {
      final String? uri = await platform.invokeMethod('pickRingtone');
      if (uri != null) {
        setState(() => _alarmUri = uri);
        _saveSettings();
      }
    } catch (e) {
      debugPrint("Ringtone pick failed: $e");
    }
  }

  Future<void> _startRecording({bool secureMeOnly = false}) async {
    await _saveSettings();
    Map<Permission, PermissionStatus> statuses = await [
      Permission.camera,
      Permission.microphone,
      Permission.notification,
    ].request();

    if (statuses[Permission.camera]!.isGranted && statuses[Permission.microphone]!.isGranted) {
      int durationMs = (_minutes * 60 + _seconds) * 1000;
      try {
        await platform.invokeMethod('startRecording', {
          'camera_facing': _cameraFacing,
          'durationMs': durationMs,
          'motionDetection': secureMeOnly ? true : _motionDetection,
          'voiceDetection': secureMeOnly ? false : _voiceDetection,
          'alarmOnMotion': secureMeOnly ? true : _alarmOnMotion,
          'motionSensitivity': _motionSensitivity,
          'secureMeOnly': secureMeOnly,
          'alarm_uri': _alarmUri,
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
        _isSecureMeActive = false;
        _remainingSeconds = 0;
      });
    } on PlatformException catch (e) {
      debugPrint("Failed to stop: '${e.message}'.");
    }
  }

  String _formatDuration(int totalSeconds) {
    int minutes = totalSeconds ~/ 60;
    int seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    bool isActive = _isRecording || _isSecureMeActive;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 10.0),
          child: Column(
            children: [
              _buildLogo(),
              const SizedBox(height: 10),
              if (isActive)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.red.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: Colors.red.withOpacity(0.3)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.timer, color: Colors.red, size: 20),
                      const SizedBox(width: 10),
                      Text(
                        "TIME REMAINING: ${_formatDuration(_remainingSeconds)}",
                        style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.red),
                      ),
                    ],
                  ),
                ).animate().pulse(),
              const SizedBox(height: 20),
              _buildSectionTitle("CAMERA SOURCE"),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: Colors.white.withOpacity(0.05), borderRadius: BorderRadius.circular(15)),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildCameraButton("BACK", 0, Icons.camera_rear),
                    _buildCameraButton("FRONT", 1, Icons.camera_front),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _buildSectionTitle("RECORDING DURATION"),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _buildTimePicker(_minutes, (val) => setState(() => _minutes = val!), "MIN"),
                  const SizedBox(width: 20),
                  _buildTimePicker(_seconds, (val) => setState(() => _seconds = val!), "SEC"),
                ],
              ),
              const SizedBox(height: 20),
              _buildSectionTitle("SMART TRIGGERS"),
              _buildTriggerOption("Record on Motion", _motionDetection, (val) => setState(() => _motionDetection = val)),
              _buildTriggerOption("Record on Voice", _voiceDetection, (val) => setState(() => _voiceDetection = val)),
              _buildTriggerOption("Alarm on Motion", _alarmOnMotion, (val) => setState(() => _alarmOnMotion = val)),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text("Alarm Sound", style: TextStyle(fontSize: 14, color: Colors.white70)),
                subtitle: Text(_alarmUri == null ? "Default System Alarm" : "Custom Selected Tone", style: const TextStyle(fontSize: 12, color: Colors.white38)),
                trailing: const Icon(Icons.music_note, color: Colors.red),
                onTap: _pickRingtone,
              ),
              const SizedBox(height: 10),
              _buildSectionTitle("MOTION SENSITIVITY"),
              Slider(
                value: _motionSensitivity,
                onChanged: (val) => setState(() => _motionSensitivity = val),
                activeColor: Colors.red,
                inactiveColor: Colors.white10,
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _isSecureMeActive ? null : (_isRecording ? _stopRecording : _startRecording),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _isRecording ? Colors.grey.shade900 : Colors.red.shade700,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(60),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                      ),
                      child: Text(_isRecording ? "STOP" : "RECORDER", style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _isRecording ? null : (_isSecureMeActive ? _stopRecording : () => _startRecording(secureMeOnly: true)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _isSecureMeActive ? Colors.grey.shade900 : Colors.blueGrey.shade800,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(60),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                      ),
                      child: Text(_isSecureMeActive ? "STOP SECURE" : "SECURE ME", style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const Text("Swipe left for recorded videos →", style: TextStyle(color: Colors.white24, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 2, color: Colors.white60));
  }

  Widget _buildTriggerOption(String label, bool value, Function(bool) onChanged) {
    return SwitchListTile(
      title: Text(label, style: const TextStyle(fontSize: 14, color: Colors.white70)),
      value: value,
      activeColor: Colors.red,
      onChanged: (v) { onChanged(v); _saveSettings(); },
      contentPadding: EdgeInsets.zero,
    );
  }

  Widget _buildLogo() {
    return Container(
      width: 130, height: 130,
      decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.red.withOpacity(0.2), blurRadius: 30, spreadRadius: 5)]),
      child: ClipOval(child: Image.asset('cam_logo.png', fit: BoxFit.cover)),
    ).animate().scale(delay: 200.ms, duration: 600.ms, curve: Curves.easeOutBack);
  }

  Widget _buildCameraButton(String label, int value, IconData icon) {
    bool isSelected = _cameraFacing == value;
    return GestureDetector(
      onTap: () { setState(() => _cameraFacing = value); _saveSettings(); },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(color: isSelected ? Colors.red.withOpacity(0.2) : Colors.transparent, borderRadius: BorderRadius.circular(10)),
        child: Row(children: [Icon(icon, size: 20, color: isSelected ? Colors.red : Colors.white60), const SizedBox(width: 8), Text(label, style: TextStyle(color: isSelected ? Colors.red : Colors.white60, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal))]),
      ),
    );
  }

  Widget _buildTimePicker(int value, Function(int?) onChanged, String unit) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 15),
      decoration: BoxDecoration(color: Colors.white.withOpacity(0.05), borderRadius: BorderRadius.circular(12)),
      child: Row(children: [DropdownButton<int>(value: value, underline: const SizedBox(), dropdownColor: Colors.grey.shade900, items: List.generate(60, (i) => DropdownMenuItem(value: i, child: Text("$i"))), onChanged: (v) { onChanged(v); _saveSettings(); }), const SizedBox(width: 5), Text(unit, style: const TextStyle(fontSize: 12, color: Colors.white38))]),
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
        setState(() {
          _videos = files;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text("Recorded Videos"),
        backgroundColor: Colors.black,
        elevation: 0,
        leading: const Icon(Icons.chevron_left, color: Colors.white24),
      ),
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
                          IconButton(
                            icon: const Icon(Icons.share, size: 20),
                            onPressed: () => Share.shareXFiles([XFile(file.path)]),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete, size: 20, color: Colors.grey),
                            onPressed: () async {
                              await file.delete();
                              _loadVideos();
                            },
                          ),
                        ],
                      ),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => VideoPlayerScreen(file: file),
                          ),
                        );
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
  late VideoPlayerController _controller;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.file(widget.file)
      ..initialize().then((_) {
        setState(() {});
        _controller.play();
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: const Text("Playback"), backgroundColor: Colors.black),
      body: Center(
        child: _controller.value.isInitialized
            ? AspectRatio(
                aspectRatio: _controller.value.aspectRatio,
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    VideoPlayer(_controller),
                    VideoProgressIndicator(_controller, allowScrubbing: true),
                    Positioned(
                      bottom: 20,
                      child: FloatingActionButton(
                        onPressed: () {
                          setState(() {
                            _controller.value.isPlaying ? _controller.pause() : _controller.play();
                          });
                        },
                        child: Icon(
                          _controller.value.isPlaying ? Icons.pause : Icons.play_arrow,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : const CircularProgressIndicator(color: Colors.red),
      ),
    );
  }
}

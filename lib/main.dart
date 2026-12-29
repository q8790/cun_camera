import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:image/image.dart' as img;

import 'cun_presets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  runApp(const CunCameraApp());
}

class CunCameraApp extends StatelessWidget {
  const CunCameraApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CUN视觉联盟相机',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const CameraPage(),
    );
  }
}

class CameraPage extends StatefulWidget {
  const CameraPage({super.key});
  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> with WidgetsBindingObserver {
  CameraController? _controller;
  bool _ready = false;
  String? _error;

  bool _autoMode = true; // true=自动推荐 false=手动选择
  int _manualIndex = 0;
  int _autoIndex = 0;
  bool _processing = false;
  DateTime _lastAnalysis = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    if (state == AppLifecycleState.inactive) {
      ctrl.dispose();
      setState(() => _ready = false);
    } else if (state == AppLifecycleState.resumed) {
      _initCamera();
    }
  }

  Future<void> _initCamera() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) {
        setState(() => _error = '未找到可用摄像头');
        return;
      }
      final back = cams.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cams.first,
      );
      final ctrl = CameraController(
        back,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.bgra8888,
      );
      await ctrl.initialize();
      try {
        await ctrl.startImageStream(_onFrame);
      } catch (_) {}
      setState(() {
        _controller = ctrl;
        _ready = true;
        _error = null;
      });
    } on CameraException catch (e) {
      setState(() => _error = '相机初始化失败：${e.description}\n请到 设置 授权相机权限');
    } catch (e) {
      setState(() => _error = '相机初始化失败：$e');
    }
  }

  // ---------- 自动推荐：分析取景画面 ----------
  void _onFrame(CameraImage frame) {
    if (!_autoMode) return;
    final now = DateTime.now();
    if (now.difference(_lastAnalysis).inMilliseconds < 700) return;
    _lastAnalysis = now;
    final stats = _analyze(frame);
    if (stats == null) return;
    final best = _pickBest(stats[0], stats[1], stats[2]);
    if (best != _autoIndex && mounted) setState(() => _autoIndex = best);
  }

  List<double>? _analyze(CameraImage frame) {
    final plane = frame.planes.first;
    final bytes = plane.bytes;
    final w = frame.width, h = frame.height;
    double sumLuma = 0, sumWarm = 0, sumSat = 0;
    int n = 0;
    for (int y = 0; y < h; y += 8) {
      final rowStart = y * plane.bytesPerRow;
      for (int x = 0; x < w; x += 8) {
        final i = rowStart + x * 4;
        if (i + 3 >= bytes.length) break;
        final b = bytes[i].toDouble();
        final g = bytes[i + 1].toDouble();
        final r = bytes[i + 2].toDouble(); // BGRA 排列
        final mx = math.max(r, math.max(g, b));
        final mn = math.min(r, math.min(g, b));
        sumLuma += (0.299 * r + 0.587 * g + 0.114 * b) / 255.0;
        sumWarm += (r - b) / 255.0;
        sumSat += mx <= 0 ? 0 : (mx - mn) / mx;
        n++;
      }
    }
    if (n == 0) return null;
    return [sumLuma / n, sumWarm / n, sumSat / n];
  }

  int _pickBest(double luma, double warmth, double sat) {
    int best = 0;
    double bestScore = -1e9;
    for (int i = 0; i < kCunPresets.length; i++) {
      final p = kCunPresets[i];
      double s = 0;
      s -= (p.temperature - warmth * 2.0).abs() * 4.0; // 色温贴合
      s -= (p.saturation - (sat - 0.45) * 1.2).abs() * 2.0; // 饱和互补
      if (luma < 0.35) s += (p.brightness * 2 + p.contrast) * 2.0; // 暗光提亮
      if (luma > 0.70) s += (-p.brightness - p.contrast) * 1.5; // 过曝压暗
      if (s > bestScore) {
        bestScore = s;
        best = i;
      }
    }
    return best;
  }

  CunPreset get _currentPreset =>
      _autoMode ? kCunPresets[_autoIndex] : kCunPresets[_manualIndex];

  // ---------- 拍照 + 滤镜处理 + 保存相册 ----------
  Future<void> _takePhoto() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || _processing) return;
    setState(() => _processing = true);
    try {
      final preset = _currentPreset;
      try {
        await ctrl.stopImageStream();
      } catch (_) {}
      final file = await ctrl.takePicture();
      final bytes = await file.readAsBytes();
      final out = await compute(_processPhoto, _ProcessArgs(bytes, preset));
      try {
        await Gal.putImageBytes(out, album: 'CUN视觉联盟');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('已保存到相册 · ${preset.name}'),
            backgroundColor: Colors.black87,
          ));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('保存失败：$e（请检查相册权限）'),
            backgroundColor: Colors.red.shade900,
          ));
        }
      }
      if (_autoMode) {
        try {
          await ctrl.startImageStream(_onFrame);
        } catch (_) {}
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('拍照失败：$e'),
          backgroundColor: Colors.red.shade900,
        ));
      }
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  // ---------- UI ----------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70)),
              ),
            )
          : Stack(children: [
              Positioned.fill(
                child: (_ready && _controller != null)
                    ? ColorFiltered(
                        colorFilter:
                            ColorFilter.matrix(buildColorMatrix(_currentPreset)),
                        child: CameraPreview(_controller!),
                      )
                    : const Center(child: CircularProgressIndicator()),
              ),
              if (_currentPreset.vignette > 0)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          colors: [
                            Colors.transparent,
                            Colors.black
                                .withOpacity(_currentPreset.vignette * 0.75)
                          ],
                          stops: const [0.55, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),
              _topBar(),
              Align(alignment: Alignment.bottomCenter, child: _bottomBar()),
              if (_processing)
                Positioned.fill(
                  child: Container(
                    color: Colors.black54,
                    child: const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text('正在应用CUN滤镜并保存…',
                              style: TextStyle(color: Colors.white70)),
                        ],
                      ),
                    ),
                  ),
                ),
            ]),
    );
  }

  Widget _topBar() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                  value: true,
                  label: Text('自动推荐'),
                  icon: Icon(Icons.auto_awesome, size: 18)),
              ButtonSegment(
                  value: false,
                  label: Text('手动选择'),
                  icon: Icon(Icons.tune, size: 18)),
            ],
            selected: {_autoMode},
            onSelectionChanged: (s) => setState(() => _autoMode = s.first),
          ),
          const SizedBox(height: 8),
          if (_autoMode)
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.amber, width: 1),
              ),
              child: Text('AI 推荐：${_currentPreset.name}',
                  style: const TextStyle(color: Colors.amber, fontSize: 13)),
            ),
        ]),
      ),
    );
  }

  Widget _bottomBar() {
    final p = _currentPreset;
    return Container(
      padding: const EdgeInsets.only(bottom: 14),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.black54]),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('${p.name} · ${p.desc}',
            style: const TextStyle(color: Colors.white70, fontSize: 12)),
        const SizedBox(height: 8),
        SizedBox(
          height: 64,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: kCunPresets.length,
            itemBuilder: (context, i) {
              final sel = kCunPresets[i].id == p.id;
              return GestureDetector(
                onTap: () =>
                    setState(() { _autoMode = false; _manualIndex = i; }),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: sel ? Colors.amber : Colors.white24,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                        color: sel ? Colors.orangeAccent : Colors.white30),
                  ),
                  child: Text(kCunPresets[i].name,
                      style: TextStyle(
                          color: sel ? Colors.black : Colors.white,
                          fontSize: 13)),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: GestureDetector(
            onTap: _takePhoto,
            child: Container(
              width: 74,
              height: 74,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 4),
              ),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Container(
                  decoration: const BoxDecoration(
                      shape: BoxShape.circle, color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

// ---------- 成片处理（独立 Isolate，AOT 安全） ----------
class _ProcessArgs {
  final Uint8List bytes;
  final CunPreset preset;
  const _ProcessArgs(this.bytes, this.preset);
}

Uint8List _processPhoto(_ProcessArgs args) {
  final image = img.decodeImage(args.bytes);
  if (image == null) throw Exception('照片解码失败');
  final m = buildColorMatrix(args.preset);
  final w = image.width, h = image.height;
  final cx = w / 2.0, cy = h / 2.0;
  final maxD = math.sqrt(cx * cx + cy * cy);
  final vig = args.preset.vignette;
  for (final p in image) {
    final r = p.r.toDouble(), g = p.g.toDouble(), b = p.b.toDouble();
    double nr = m[0] * r + m[1] * g + m[2] * b + m[4];
    double ng = m[5] * r + m[6] * g + m[7] * b + m[9];
    double nb = m[10] * r + m[11] * g + m[12] * b + m[14];
    if (vig > 0) {
      final dx = (p.x - cx) / maxD, dy = (p.y - cy) / maxD;
      final d = math.sqrt(dx * dx + dy * dy).clamp(0.0, 1.0);
      final f = 1.0 - vig * math.pow(d, 2.5).toDouble();
      nr *= f;
      ng *= f;
      nb *= f;
    }
    p.r = nr.clamp(0, 255).toInt();
    p.g = ng.clamp(0, 255).toInt();
    p.b = nb.clamp(0, 255).toInt();
  }
  if (args.preset.sharpen > 0) {
    final k = args.preset.sharpen;
    img.convolution(image,
        filter: [0, -k, 0, -k, 1 + 4 * k, -k, 0, -k, 0], div: 1);
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 95));
}

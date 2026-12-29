import 'dart:math' as math;

/// CUN 视觉联盟风格预设
class CunPreset {
  final String id;
  final String name;
  final String desc;
  final double brightness;  // -1 .. 1（偏移量）
  final double contrast;    // -1 .. 1
  final double saturation;  // -1 .. 1
  final double temperature; // -1 冷 .. 1 暖
  final double hue;         // -180 .. 180 度
  final double sharpen;     // 0 .. 1（仅作用于成片）
  final double vignette;    // 0 .. 1 暗角

  const CunPreset({
    required this.id,
    required this.name,
    required this.desc,
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.temperature = 0,
    this.hue = 0,
    this.sharpen = 0,
    this.vignette = 0,
  });
}

/// 内置 CUN 视觉联盟风格滤镜（全部写死在本地，无需联网）
const List<CunPreset> kCunPresets = [
  CunPreset(id: 'cun_01', name: 'CUN清透人像', desc: '干净通透 肤色自然',
      brightness: 0.06, contrast: 0.12, saturation: -0.08, temperature: 0.05, sharpen: 0.35, vignette: 0.12),
  CunPreset(id: 'cun_02', name: 'CUN胶片复古', desc: '颗粒质感 怀旧暖调',
      brightness: 0.02, contrast: 0.18, saturation: -0.22, temperature: 0.28, hue: 6, sharpen: 0.20, vignette: 0.40),
  CunPreset(id: 'cun_03', name: 'CUN港风夜色', desc: '浓郁暗调 都市夜感',
      brightness: -0.05, contrast: 0.30, saturation: 0.12, temperature: -0.15, hue: -8, sharpen: 0.45, vignette: 0.55),
  CunPreset(id: 'cun_04', name: 'CUN日系奶白', desc: '低对比 奶油日系',
      brightness: 0.12, contrast: -0.06, saturation: -0.18, temperature: 0.05, hue: 4, sharpen: 0.15, vignette: 0.08),
  CunPreset(id: 'cun_05', name: 'CUN赛博霓虹', desc: '高饱和 赛博冷调',
      brightness: -0.02, contrast: 0.25, saturation: 0.40, temperature: -0.20, hue: -14, sharpen: 0.30, vignette: 0.35),
  CunPreset(id: 'cun_06', name: 'CUN黑白胶片', desc: '经典黑白 强对比',
      brightness: 0.02, contrast: 0.22, saturation: -1.0, sharpen: 0.40, vignette: 0.45),
  CunPreset(id: 'cun_07', name: 'CUN森林绿调', desc: '绿意氛围 自然清新',
      contrast: 0.10, saturation: 0.05, temperature: -0.12, hue: 18, sharpen: 0.30, vignette: 0.30),
  CunPreset(id: 'cun_08', name: 'CUN落日暖橙', desc: '夕阳暖调 金橙氛围',
      brightness: 0.04, contrast: 0.15, saturation: 0.20, temperature: 0.45, hue: 10, sharpen: 0.25, vignette: 0.30),
];

// ---------- 4x5 颜色矩阵引擎（实时预览与成片共用同一套参数） ----------

List<double> _identity() =>
    <double>[1,0,0,0,0, 0,1,0,0,0, 0,0,1,0,0, 0,0,0,1,0];

List<double> _mul(List<double> a, List<double> b) {
  final out = List<double>.filled(20, 0);
  for (int i = 0; i < 4; i++) {
    for (int j = 0; j < 5; j++) {
      double v = 0;
      for (int k = 0; k < 4; k++) {
        v += a[i * 5 + k] * b[k * 5 + j];
      }
      if (j == 4) v += a[i * 5 + 4];
      out[i * 5 + j] = v;
    }
  }
  return out;
}

List<double> _brightnessMatrix(double offset) =>
    <double>[1,0,0,0,offset, 0,1,0,0,offset, 0,0,1,0,offset, 0,0,0,1,0];

List<double> _contrastMatrix(double c) {
  final s = 1.0 + c;
  final o = 128.0 * (1.0 - s);
  return <double>[s,0,0,0,o, 0,s,0,0,o, 0,0,s,0,o, 0,0,0,1,0];
}

List<double> _temperatureMatrix(double t) {
  final r = t * 45.0, g = t * 10.0, b = -t * 45.0;
  return <double>[1,0,0,0,r, 0,1,0,0,g, 0,0,1,0,b, 0,0,0,1,0];
}

List<double> _saturationMatrix(double s) {
  final a = 1.0 + s;
  return <double>[
    0.213 + 0.787 * a, 0.715 - 0.715 * a, 0.072 - 0.072 * a, 0, 0,
    0.213 - 0.213 * a, 0.715 + 0.285 * a, 0.072 - 0.072 * a, 0, 0,
    0.213 - 0.213 * a, 0.715 - 0.715 * a, 0.072 + 0.928 * a, 0, 0,
    0, 0, 0, 1, 0,
  ];
}

List<double> _hueMatrix(double deg) {
  final rad = deg * math.pi / 180.0;
  final c = math.cos(rad), s = math.sin(rad);
  return <double>[
    0.213 + c*0.787 - s*0.213, 0.715 - c*0.715 - s*0.715, 0.072 - c*0.072 + s*0.928, 0, 0,
    0.213 - c*0.213 + s*0.143, 0.715 + c*0.285 + s*0.140, 0.072 - c*0.072 - s*0.283, 0, 0,
    0.213 - c*0.213 - s*0.787, 0.715 - c*0.715 + s*0.715, 0.072 + c*0.928 + s*0.072, 0, 0,
    0, 0, 0, 1, 0,
  ];
}

/// 合成 CUN 预设的 20 元素颜色矩阵（可直接传给 ColorFilter.matrix）
List<double> buildColorMatrix(CunPreset p) {
  var m = _identity();
  m = _mul(m, _brightnessMatrix(p.brightness * 70));
  m = _mul(m, _contrastMatrix(p.contrast));
  m = _mul(m, _temperatureMatrix(p.temperature));
  m = _mul(m, _hueMatrix(p.hue));
  m = _mul(m, _saturationMatrix(p.saturation));
  return m;
}

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef GearSlotMap = Map<String, GearItem>;

class GearSaveResult {
  final bool success;
  final GearSlotMap gears;

  const GearSaveResult({required this.success, required this.gears});
}

class GearItem {
  final String category; // '헤어밴드', '러닝 복장', '신발'
  final String name;
  final double accumulatedKm;
  final double maxLifeKm;
  final String registeredDate;
  final Uint8List? photoBytes;
  final String? photoPath;

  const GearItem({
    required this.category,
    required this.name,
    this.accumulatedKm = 0.0,
    this.maxLifeKm = 600.0,
    this.registeredDate = '2026.12.01',
    this.photoBytes,
    this.photoPath,
  });

  bool get needsReplacement => category == '신발' && accumulatedKm >= maxLifeKm;

  GearItem copyWith({
    String? category,
    String? name,
    double? accumulatedKm,
    double? maxLifeKm,
    String? registeredDate,
    Uint8List? photoBytes,
    bool clearPhotoBytes = false,
    String? photoPath,
    bool clearPhotoPath = false,
  }) {
    return GearItem(
      category: category ?? this.category,
      name: name ?? this.name,
      accumulatedKm: accumulatedKm ?? this.accumulatedKm,
      maxLifeKm: maxLifeKm ?? this.maxLifeKm,
      registeredDate: registeredDate ?? this.registeredDate,
      photoBytes: clearPhotoBytes ? null : (photoBytes ?? this.photoBytes),
      photoPath: clearPhotoPath ? null : (photoPath ?? this.photoPath),
    );
  }

  Map<String, dynamic> toJson() => {
    'category': category,
    'name': name,
    'accumulatedKm': accumulatedKm,
    'maxLifeKm': maxLifeKm,
    'registeredDate': registeredDate,
    'photoPath': photoPath,
    'photoBase64': photoBytes != null ? base64Encode(photoBytes!) : null,
  };

  factory GearItem.fromJson(
    Map<String, dynamic> json, {
    Uint8List? loadedPhotoBytes,
  }) {
    Uint8List? resolvedBytes = loadedPhotoBytes;
    if (resolvedBytes == null) {
      final b64 = json['photoBase64'] as String?;
      if (b64 != null && b64.isNotEmpty) {
        try {
          resolvedBytes = base64Decode(b64);
        } catch (_) {}
      }
    }

    return GearItem(
      category: json['category'] as String? ?? '신발',
      name: json['name'] as String? ?? '러닝 장비',
      accumulatedKm: (json['accumulatedKm'] as num?)?.toDouble() ?? 0.0,
      maxLifeKm: (json['maxLifeKm'] as num?)?.toDouble() ?? 600.0,
      registeredDate: json['registeredDate'] as String? ?? '2026.12.01',
      photoBytes: resolvedBytes,
      photoPath: json['photoPath'] as String?,
    );
  }
}

class GearStorageService {
  static const String _prefsKey = 'pace_running_app_equipped_gears_v1';
  static const List<String> _categories = ['헤어밴드', '러닝 복장', '신발'];

  static GearSlotMap defaultGears() => {
    '헤어밴드': const GearItem(
      category: '헤어밴드',
      name: '나이키 드라이핏 헤어밴드',
      accumulatedKm: 120.0,
      maxLifeKm: 1000.0,
      registeredDate: '2026.10.15',
    ),
    '러닝 복장': const GearItem(
      category: '러닝 복장',
      name: '에어로스위프트 싱글렛 세트',
      accumulatedKm: 245.0,
      maxLifeKm: 1000.0,
      registeredDate: '2026.09.20',
    ),
    '신발': const GearItem(
      category: '신발',
      name: '나이키 페가수스 41',
      accumulatedKm: 612.4,
      maxLifeKm: 600.0,
      registeredDate: '2026.06.10',
    ),
  };

  static String _sanitizeFileName(String category) {
    final safe = category.replaceAll(RegExp(r'[^a-zA-Z0-9가-힣_-]'), '_');
    return 'gear_$safe.jpg';
  }

  static Future<String?> _persistPhoto(
    String category,
    Uint8List? bytes,
    String? previousPath,
  ) async {
    if (kIsWeb) return null;

    try {
      if (bytes == null) {
        if (previousPath != null && previousPath.isNotEmpty) {
          final prevFile = File(previousPath);
          if (await prevFile.exists()) {
            try {
              await prevFile.delete();
            } catch (_) {}
          }
        }
        return null;
      }

      final appDir = await getApplicationDocumentsDirectory();
      final gearDir = Directory('${appDir.path}/gear_photos');
      if (!await gearDir.exists()) {
        await gearDir.create(recursive: true);
      }

      final targetFile = File('${gearDir.path}/${_sanitizeFileName(category)}');
      await targetFile.writeAsBytes(bytes, flush: true);
      return targetFile.path;
    } catch (_) {
      return previousPath;
    }
  }

  static Future<bool> hasSavedGears() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final raw = prefs.getString(_prefsKey);
      return raw != null && raw.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<GearSlotMap> loadGears() async {
    final fallback = defaultGears();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) {
        return fallback;
      }

      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final loadedMap = <String, GearItem>{};

      for (final category in _categories) {
        final entry = decoded[category];
        if (entry is Map<String, dynamic>) {
          Uint8List? bytes;
          final path = entry['photoPath'] as String?;
          if (!kIsWeb && path != null && path.isNotEmpty) {
            try {
              final file = File(path);
              if (await file.exists()) {
                bytes = await file.readAsBytes();
              }
            } catch (_) {}
          }
          loadedMap[category] = GearItem.fromJson(
            entry,
            loadedPhotoBytes: bytes,
          );
        } else {
          loadedMap[category] = fallback[category]!;
        }
      }
      return loadedMap;
    } catch (_) {
      return fallback;
    }
  }

  static Future<GearSaveResult> saveGears(GearSlotMap gears) async {
    final fallback = defaultGears();
    final savedMap = <String, GearItem>{};
    final jsonMap = <String, dynamic>{};

    for (final category in _categories) {
      final item = gears[category] ?? fallback[category]!;
      Uint8List? effectiveBytes = item.photoBytes;
      if (!kIsWeb &&
          effectiveBytes == null &&
          item.photoPath != null &&
          item.photoPath!.isNotEmpty) {
        try {
          final existingFile = File(item.photoPath!);
          if (await existingFile.exists()) {
            effectiveBytes = await existingFile.readAsBytes();
          }
        } catch (_) {}
      }

      final photoPath = await _persistPhoto(
        category,
        effectiveBytes,
        item.photoPath,
      );
      final updatedItem = item.copyWith(
        photoBytes: effectiveBytes,
        photoPath: photoPath,
        clearPhotoPath: photoPath == null,
      );
      savedMap[category] = updatedItem;
      jsonMap[category] = updatedItem.toJson();
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(jsonMap);
      final ok = await prefs.setString(_prefsKey, encoded);
      await prefs.reload();
      return GearSaveResult(success: ok, gears: savedMap);
    } catch (_) {
      return GearSaveResult(success: false, gears: savedMap);
    }
  }
}

class GearManagementSheet extends StatefulWidget {
  final double lastWeekKm;
  final double thisWeekKm;
  final GearSlotMap? initialGears;

  const GearManagementSheet({
    super.key,
    this.lastWeekKm = 15.0,
    this.thisWeekKm = 19.5,
    this.initialGears,
  });

  @override
  State<GearManagementSheet> createState() => _GearManagementSheetState();
}

class _GearManagementSheetState extends State<GearManagementSheet> {
  static const Color _bgDark = Color(0xFF0E1D16);
  static const Color _cardDark = Color(0xFF13261D);
  static const Color _goldBorder = Color(0xFFB8964E);
  static const Color _goldBright = Color(0xFFE5C57B);
  static const Color _mintGlow = Color(0xFF8BE8A5);

  String _selectedSlot = '신발';
  GearSlotMap _gears = GearStorageService.defaultGears();
  bool _isLoading = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _loadInitialGears();
  }

  Future<void> _loadInitialGears() async {
    final alreadySaved = await GearStorageService.hasSavedGears();
    final loaded = await GearStorageService.loadGears();

    if (!alreadySaved &&
        widget.initialGears != null &&
        widget.initialGears!.isNotEmpty) {
      loaded.addAll(widget.initialGears!);
      final persisted = await GearStorageService.saveGears(loaded);
      if (!mounted) return;
      setState(() {
        _gears = persisted.gears;
        _isLoading = false;
      });
      return;
    }

    if (!mounted) return;
    setState(() {
      _gears = loaded;
      _isLoading = false;
    });
  }

  Future<void> _openCameraCaptureScreen({String? initialCategory}) async {
    if (_isSaving) return;
    final targetCategory = initialCategory ?? _selectedSlot;
    final currentGear =
        _gears[targetCategory] ??
        GearStorageService.defaultGears()[targetCategory]!;

    final result = await Navigator.of(context).push<GearItem>(
      MaterialPageRoute(
        builder: (_) => _GearCameraCaptureScreen(
          initialCategory: targetCategory,
          existingGear: currentGear,
        ),
      ),
    );

    if (result != null && mounted) {
      final nextGears = GearSlotMap.from(_gears)..[result.category] = result;
      setState(() {
        _selectedSlot = result.category;
        _gears = nextGears;
        _isSaving = true;
      });

      final saveResult = await GearStorageService.saveGears(nextGears);
      if (!mounted) return;
      setState(() {
        _gears = saveResult.gears;
        _isSaving = false;
      });

      if (!saveResult.success) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('장비 저장에 실패했습니다. 사진 용량이나 저장소를 확인해 주세요.')),
        );
      }
    }
  }

  Future<void> _openRegisteredGearListScreen() async {
    final saveResult = await GearStorageService.saveGears(_gears);
    if (!mounted) return;
    setState(() {
      _gears = saveResult.gears;
      _isSaving = false;
    });

    if (!saveResult.success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('저장 확인 중 문제가 발생했습니다. 현재 장비 목록을 표시합니다.')),
      );
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _RegisteredGearListScreen(
          gears: List<GearItem>.from(_gears.values),
          lastWeekKm: widget.lastWeekKm,
          thisWeekKm: widget.thisWeekKm,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Container(
        height: MediaQuery.of(context).size.height * 0.92,
        decoration: const BoxDecoration(
          color: _bgDark,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: const Center(
          child: CircularProgressIndicator(color: _goldBright),
        ),
      );
    }

    final selectedGear =
        _gears[_selectedSlot] ?? GearStorageService.defaultGears()['신발']!;
    final shoe = _gears['신발'] ?? GearStorageService.defaultGears()['신발']!;
    final ratio =
        (selectedGear.accumulatedKm /
                (selectedGear.maxLifeKm > 0 ? selectedGear.maxLifeKm : 600.0))
            .clamp(0.0, 1.25);

    return Container(
      height: MediaQuery.of(context).size.height * 0.92,
      decoration: const BoxDecoration(
        color: _bgDark,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: _goldBorder.withValues(alpha: 0.7),
                      width: 1.5,
                    ),
                  ),
                  padding: const EdgeInsets.all(4),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: _goldBorder.withValues(alpha: 0.35),
                        width: 1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 22),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: _cardDark,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _goldBorder.withValues(alpha: 0.6),
                          ),
                        ),
                        child: const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          size: 16,
                          color: _goldBright,
                        ),
                      ),
                    ),
                    if (shoe.needsReplacement)
                      GestureDetector(
                        onTap: _openRegisteredGearListScreen,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFF6B5B),
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFFFF6B5B)
                                    .withValues(alpha: 0.35),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.warning_amber_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                              SizedBox(width: 8),
                              Text(
                                '신발 600km 초과\n· 교체 알림',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                  height: 1.25,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  flex: 6,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final w = constraints.maxWidth;
                      final h = constraints.maxHeight;

                      final headbandCenter = Offset(w * 0.14, h * 0.24);
                      final outfitCenter = Offset(w * 0.14, h * 0.61);
                      final shoeCenter = Offset(w * 0.86, h * 0.44);

                      return Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned(
                            top: h * 0.17,
                            child: SizedBox(
                              width: w * 0.56,
                              height: h * 0.72,
                              child: CustomPaint(
                                painter: _PedestalRunnerPainter(
                                  glowColor: _mintGlow,
                                  photoBytes: selectedGear.photoBytes,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: h * 0.03,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: _cardDark,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _goldBorder,
                                  width: 1.4,
                                ),
                              ),
                              child: Text(
                                '${selectedGear.category} : ${selectedGear.name}',
                                style: const TextStyle(
                                  color: _goldBright,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: shoeCenter.dx - 24,
                            top: shoeCenter.dy - 68,
                            width: 48,
                            height: 136,
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: _ShoeBracketPainter(
                                  color: _goldBorder,
                                ),
                              ),
                            ),
                          ),
                          _DarkGearSlot(
                            center: headbandCenter,
                            label: '헤어밴드',
                            icon: Icons.radio_button_unchecked_rounded,
                            photoBytes: _gears['헤어밴드']?.photoBytes,
                            isSelected: _selectedSlot == '헤어밴드',
                            onTap: () => setState(() => _selectedSlot = '헤어밴드'),
                            onDoubleTap: () => _openCameraCaptureScreen(
                              initialCategory: '헤어밴드',
                            ),
                          ),
                          _DarkGearSlot(
                            center: outfitCenter,
                            label: '러닝 복장',
                            icon: Icons.checkroom_rounded,
                            photoBytes: _gears['러닝 복장']?.photoBytes,
                            isSelected: _selectedSlot == '러닝 복장',
                            onTap: () =>
                                setState(() => _selectedSlot = '러닝 복장'),
                            onDoubleTap: () => _openCameraCaptureScreen(
                              initialCategory: '러닝 복장',
                            ),
                          ),
                          _DarkGearSlot(
                            center: shoeCenter,
                            label: '신발',
                            icon: Icons.directions_run_rounded,
                            photoBytes: _gears['신발']?.photoBytes,
                            isSelected: _selectedSlot == '신발',
                            hasWarning: shoe.needsReplacement,
                            onTap: () => setState(() => _selectedSlot = '신발'),
                            onDoubleTap: () =>
                                _openCameraCaptureScreen(initialCategory: '신발'),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  decoration: BoxDecoration(
                    color: _cardDark,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: _goldBorder.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        selectedGear.name,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          height: 14,
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: _bgDark,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _goldBorder.withValues(alpha: 0.6),
                            ),
                          ),
                          child: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: ratio.clamp(0.0, 1.0),
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                gradient: LinearGradient(
                                  colors: selectedGear.needsReplacement
                                      ? const [
                                          Color(0xFF7CE8A6),
                                          Color(0xFFFF8A65),
                                        ]
                                      : const [
                                          Color(0xFF69F0AE),
                                          Color(0xFF26C6DA),
                                        ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${selectedGear.accumulatedKm.toStringAsFixed(1)} / ${selectedGear.maxLifeKm.toStringAsFixed(0)} km',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          GestureDetector(
                            onTap: () => _openCameraCaptureScreen(),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.camera_alt_outlined,
                                  size: 16,
                                  color: Colors.white70,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '$_selectedSlot 사진 찍기 및 등록 (${selectedGear.accumulatedKm.toStringAsFixed(1)}km)',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    GestureDetector(
                      onTap: () => _openCameraCaptureScreen(),
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: _cardDark,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _goldBorder.withValues(alpha: 0.55),
                          ),
                        ),
                        child: const Icon(
                          Icons.camera_alt_outlined,
                          color: _goldBright,
                          size: 24,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: GestureDetector(
                        onTap: _openRegisteredGearListScreen,
                        child: Container(
                          height: 56,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            gradient: const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFFE7CA83), Color(0xFFC59E4E)],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFFD6B263)
                                    .withValues(alpha: 0.25),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: const Center(
                            child: Text(
                              '장비 등록 및 기록 시작',
                              style: TextStyle(
                                color: Color(0xFF14211A),
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DarkGearSlot extends StatelessWidget {
  final Offset center;
  final String label;
  final IconData icon;
  final Uint8List? photoBytes;
  final bool isSelected;
  final bool hasWarning;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;

  const _DarkGearSlot({
    required this.center,
    required this.label,
    required this.icon,
    this.photoBytes,
    required this.isSelected,
    this.hasWarning = false,
    required this.onTap,
    required this.onDoubleTap,
  });

  @override
  Widget build(BuildContext context) {
    const double circleSize = 68;
    return Positioned(
      left: center.dx - 44,
      top: center.dy - circleSize / 2,
      width: 88,
      child: GestureDetector(
        onTap: onTap,
        onDoubleTap: onDoubleTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: circleSize,
              height: circleSize,
              decoration: BoxDecoration(
                color: const Color(0xFF162B21),
                shape: BoxShape.circle,
                border: Border.all(
                  color: hasWarning
                      ? const Color(0xFFFF6B5B)
                      : (isSelected
                            ? const Color(0xFFE5C57B)
                            : const Color(0xFFB8964E).withValues(alpha: 0.65)),
                  width: isSelected ? 2.4 : 1.5,
                ),
                image: photoBytes != null
                    ? DecorationImage(
                        image: MemoryImage(photoBytes!),
                        fit: BoxFit.cover,
                      )
                    : null,
              ),
              child: photoBytes != null
                  ? null
                  : Icon(
                      icon,
                      size: 30,
                      color: hasWarning
                          ? const Color(0xFFFF8A80)
                          : Colors.white70,
                    ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                color: isSelected ? const Color(0xFFE5C57B) : Colors.white70,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PedestalRunnerPainter extends CustomPainter {
  final Color glowColor;
  final Uint8List? photoBytes;

  _PedestalRunnerPainter({required this.glowColor, this.photoBytes});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height * 0.44;
    final radius = math.min(size.width, size.height) * 0.44;

    canvas.drawCircle(
      Offset(cx, cy),
      radius,
      Paint()..color = const Color(0xFF152920),
    );

    final baseY = size.height * 0.78;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, baseY + 12),
        width: size.width * 0.92,
        height: 36,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.45),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx, baseY),
          width: size.width * 0.86,
          height: 28,
        ),
        const Radius.circular(14),
      ),
      Paint()..color = const Color(0xFF1B2E25),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx, baseY - 14),
          width: size.width * 0.74,
          height: 22,
        ),
        const Radius.circular(11),
      ),
      Paint()..color = const Color(0xFF233A2F),
    );

    final runnerPaint = Paint()
      ..color = glowColor
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);

    canvas.drawCircle(Offset(cx + 14, baseY - 132), 11, runnerPaint);

    final body = Path()
      ..moveTo(cx + 8, baseY - 118)
      ..lineTo(cx + 22, baseY - 112)
      ..lineTo(cx + 10, baseY - 76)
      ..lineTo(cx - 4, baseY - 76)
      ..close();
    canvas.drawPath(body, runnerPaint);

    canvas.drawLine(
      Offset(cx + 18, baseY - 110),
      Offset(cx + 38, baseY - 94),
      runnerPaint..strokeWidth = 7,
    );
    canvas.drawLine(
      Offset(cx + 9, baseY - 110),
      Offset(cx - 12, baseY - 92),
      runnerPaint..strokeWidth = 7,
    );

    canvas.drawLine(
      Offset(cx + 6, baseY - 76),
      Offset(cx + 26, baseY - 48),
      runnerPaint..strokeWidth = 8.5,
    );
    canvas.drawLine(
      Offset(cx + 26, baseY - 48),
      Offset(cx + 20, baseY - 22),
      runnerPaint..strokeWidth = 7.5,
    );
    canvas.drawLine(
      Offset(cx - 2, baseY - 76),
      Offset(cx - 28, baseY - 54),
      runnerPaint..strokeWidth = 8.5,
    );
    canvas.drawLine(
      Offset(cx - 28, baseY - 54),
      Offset(cx - 44, baseY - 34),
      runnerPaint..strokeWidth = 7.5,
    );
  }

  @override
  bool shouldRepaint(covariant _PedestalRunnerPainter oldDelegate) {
    return oldDelegate.glowColor != glowColor ||
        oldDelegate.photoBytes != photoBytes;
  }
}

class _ShoeBracketPainter extends CustomPainter {
  final Color color;

  _ShoeBracketPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.7)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    const len = 18.0;
    canvas.drawLine(const Offset(0, 0), const Offset(len, 0), paint);
    canvas.drawLine(const Offset(0, 0), const Offset(0, len), paint);
    canvas.drawLine(Offset(size.width, 0), Offset(size.width - len, 0), paint);
    canvas.drawLine(Offset(size.width, 0), Offset(size.width, len), paint);

    canvas.drawLine(Offset(0, size.height), Offset(len, size.height), paint);
    canvas.drawLine(
      Offset(0, size.height),
      Offset(0, size.height - len),
      paint,
    );
    canvas.drawLine(
      Offset(size.width, size.height),
      Offset(size.width - len, size.height),
      paint,
    );
    canvas.drawLine(
      Offset(size.width, size.height),
      Offset(size.width, size.height - len),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _ShoeBracketPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _GearCameraCaptureScreen extends StatefulWidget {
  final String initialCategory;
  final GearItem existingGear;

  const _GearCameraCaptureScreen({
    required this.initialCategory,
    required this.existingGear,
  });

  @override
  State<_GearCameraCaptureScreen> createState() =>
      _GearCameraCaptureScreenState();
}

class _GearCameraCaptureScreenState extends State<_GearCameraCaptureScreen> {
  late String _category;
  late TextEditingController _nameController;
  late TextEditingController _kmController;
  Uint8List? _capturedBytes;
  bool _isCapturing = false;

  @override
  void initState() {
    super.initState();
    _category = widget.initialCategory;
    _nameController = TextEditingController(text: widget.existingGear.name);
    _kmController = TextEditingController(
      text: widget.existingGear.accumulatedKm.toStringAsFixed(1),
    );
    _capturedBytes = widget.existingGear.photoBytes;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _kmController.dispose();
    super.dispose();
  }

  Future<void> _onShutterPressed() async {
    if (_isCapturing) return;
    setState(() => _isCapturing = true);

    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 400,
        imageQuality: 55,
      );

      if (picked != null) {
        final bytes = await picked.readAsBytes();
        if (mounted) {
          setState(() => _capturedBytes = bytes);
        }
      }
    } catch (_) {
      try {
        final picker = ImagePicker();
        final picked = await picker.pickImage(
          source: ImageSource.gallery,
          maxWidth: 400,
          imageQuality: 55,
        );
        if (picked != null) {
          final bytes = await picked.readAsBytes();
          if (mounted) {
            setState(() => _capturedBytes = bytes);
          }
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('사진을 불러오지 못했습니다: $e')));
        }
      }
    } finally {
      if (mounted) setState(() => _isCapturing = false);
    }
  }

  void _saveAndReturn() {
    final now = DateTime.now();
    final formattedDate =
        '${now.year}.${now.month.toString().padLeft(2, '0')}.${now.day.toString().padLeft(2, '0')}';
    final isShoe = _category == '신발';

    final item = GearItem(
      category: _category,
      name: _nameController.text.trim().isEmpty
          ? '새 $_category'
          : _nameController.text.trim(),
      accumulatedKm: isShoe
          ? (double.tryParse(_kmController.text.trim()) ?? 0.0)
          : 0.0,
      maxLifeKm: isShoe ? 600.0 : 1000.0,
      registeredDate: formattedDate,
      photoBytes: _capturedBytes ?? widget.existingGear.photoBytes,
      photoPath: widget.existingGear.photoPath,
    );

    Navigator.of(context).pop(item);
  }

  @override
  Widget build(BuildContext context) {
    final isShoe = _category == '신발';

    return Scaffold(
      backgroundColor: const Color(0xFF0E1D16),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: const Color(0xFF13261D),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFFB8964E).withValues(alpha: 0.6),
                        ),
                      ),
                      child: const Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 16,
                        color: Color(0xFFE5C57B),
                      ),
                    ),
                  ),
                  const Text(
                    '장비 사진 찍기',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  TextButton(
                    onPressed: _saveAndReturn,
                    child: const Text(
                      '등록 완료',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFFE5C57B),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return const Color(0xFFE5C57B);
                    }
                    return const Color(0xFF13261D);
                  }),
                  foregroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return const Color(0xFF14211A);
                    }
                    return Colors.white;
                  }),
                  side: WidgetStateProperty.all(
                    BorderSide(
                      color: const Color(0xFFB8964E).withValues(alpha: 0.55),
                    ),
                  ),
                ),
                segments: const [
                  ButtonSegment(value: '헤어밴드', label: Text('헤어밴드')),
                  ButtonSegment(value: '러닝 복장', label: Text('러닝 복장')),
                  ButtonSegment(value: '신발', label: Text('신발')),
                ],
                selected: {_category},
                onSelectionChanged: (val) {
                  setState(() {
                    _category = val.first;
                  });
                },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: isShoe ? 2 : 1,
                    child: TextField(
                      controller: _nameController,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        labelText: '장비 모델명',
                        labelStyle: const TextStyle(color: Colors.white60),
                        isDense: true,
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(
                            color: const Color(0xFFB8964E)
                                .withValues(alpha: 0.45),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(
                            color: Color(0xFFE5C57B),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (isShoe) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _kmController,
                        style: const TextStyle(color: Colors.white),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: '거리(km)',
                          labelStyle: const TextStyle(color: Colors.white60),
                          isDense: true,
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(
                              color: const Color(0xFFB8964E)
                                  .withValues(alpha: 0.45),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(
                              color: Color(0xFFE5C57B),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF13261D),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: const Color(0xFFB8964E).withValues(alpha: 0.45),
                      width: 1.5,
                    ),
                  ),
                  child: _capturedBytes != null
                      ? Stack(
                          fit: StackFit.expand,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                color: const Color(0xFF0A140F),
                                alignment: Alignment.center,
                                child: Image.memory(
                                  _capturedBytes!,
                                  fit: BoxFit.contain,
                                ),
                              ),
                            ),
                            Positioned(
                              top: 8,
                              right: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black54,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Text(
                                  '촬영 완료 · 하단 버튼으로 재촬영',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        )
                      : Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.camera_alt_outlined,
                              size: 64,
                              color: Color(0xFFB8964E),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              '아래 동그라미 버튼을 눌러\n$_category 사진을 촬영하세요',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13,
                                color: Colors.white70,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: 22),
              Center(
                child: GestureDetector(
                  onTap: _onShutterPressed,
                  child: Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                      color: const Color(0xFF13261D),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFFE5C57B),
                        width: 3,
                      ),
                    ),
                    child: Center(
                      child: _isCapturing
                          ? const CircularProgressIndicator(
                              color: Color(0xFFE5C57B),
                            )
                          : const Icon(
                              Icons.camera_alt_rounded,
                              size: 38,
                              color: Color(0xFFE5C57B),
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RegisteredGearListScreen extends StatelessWidget {
  final List<GearItem> gears;
  final double lastWeekKm;
  final double thisWeekKm;

  const _RegisteredGearListScreen({
    required this.gears,
    required this.lastWeekKm,
    required this.thisWeekKm,
  });

  @override
  Widget build(BuildContext context) {
    final double weeklyIncreaseRate = lastWeekKm > 0
        ? ((thisWeekKm - lastWeekKm) / lastWeekKm) * 100
        : 0.0;
    final bool showKneeTapingGuide = weeklyIncreaseRate >= 20.0;

    return Scaffold(
      backgroundColor: const Color(0xFF0E1D16),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: const Color(0xFF13261D),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFFB8964E).withValues(alpha: 0.6),
                        ),
                      ),
                      child: const Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 16,
                        color: Color(0xFFE5C57B),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Text(
                    '등록된 장비 및 주행 기록',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Expanded(
                child: ListView(
                  children: [
                    ...gears.map(
                      (gear) => Padding(
                        padding: const EdgeInsets.only(bottom: 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              height: 175,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFF13261D),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: gear.needsReplacement
                                      ? const Color(0xFFFF6B5B)
                                      : const Color(0xFFB8964E)
                                            .withValues(alpha: 0.45),
                                  width: gear.needsReplacement ? 2 : 1.2,
                                ),
                              ),
                              child: gear.photoBytes != null
                                  ? ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: Container(
                                        color: const Color(0xFF0A140F),
                                        alignment: Alignment.center,
                                        child: Image.memory(
                                          gear.photoBytes!,
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    )
                                  : Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          gear.category == '신발'
                                              ? Icons.directions_run_rounded
                                              : (gear.category == '러닝 복장'
                                                    ? Icons.checkroom_rounded
                                                    : Icons
                                                          .radio_button_unchecked_rounded),
                                          size: 48,
                                          color: const Color(0xFFE5C57B),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          '[${gear.category}] ${gear.name}',
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF13261D),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFB8964E)
                                      .withValues(alpha: 0.35),
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      '[${gear.category}] ${gear.name} · ${gear.registeredDate}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    gear.category == '신발'
                                        ? '${gear.accumulatedKm.toStringAsFixed(1)} / 600.0 km'
                                        : '${gear.accumulatedKm.toStringAsFixed(1)} km',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w900,
                                      color: gear.needsReplacement
                                          ? const Color(0xFFFF8A80)
                                          : const Color(0xFFE5C57B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (gear.needsReplacement) ...[
                              const SizedBox(height: 6),
                              const Text(
                                '※ 누적 거리 600km 초과: 미드솔 쿠션 수명 만료로 새 러닝화 교체를 권장합니다.',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFFFF8A80),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (showKneeTapingGuide)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1B2B22),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE5C57B)),
                        ),
                        child: const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '주간 거리 급증 · 무릎 테이핑 가이드',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 13,
                                color: Color(0xFFE5C57B),
                              ),
                            ),
                            SizedBox(height: 6),
                            Text(
                              '• 무릎을 30도 굽힌 상태에서 슬개골 아래 I자 테이프 가로 부착\n'
                              '• 허벅지 외측(장경인대)에서 무릎 바깥쪽까지 Y자 테이프 부착',
                              style: TextStyle(
                                fontSize: 11,
                                height: 1.5,
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

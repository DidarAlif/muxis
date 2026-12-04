import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../storage/preferences_service.dart';

const List<String> kBuiltInStudioPresets = [
  'Flat',
  'Prismatic Neon',
  'Sub-Bass Thump',
  'Vocal Clarity',
  'Electronic & EDM',
  'Rock & Metal',
  'Jazz & Acoustic',
  'Lo-Fi Warmth',
  'Custom',
];

class EqualizerBand {
  final int frequencyHz;
  final double gainDb; // -12.0 to +12.0 dB

  const EqualizerBand({required this.frequencyHz, required this.gainDb});

  EqualizerBand copyWith({double? gainDb}) {
    return EqualizerBand(
      frequencyHz: frequencyHz,
      gainDb: gainDb ?? this.gainDb,
    );
  }
}

/// Captures a complete EQ + Analog Drive configuration for A/B compare, Undo/Redo, and Custom Presets.
class DspSnapshot {
  final String activePreset;
  final List<double> gainsDb;
  final double preampGainDb;
  final double bassBoost;
  final double trebleBoost;
  final double virtualizer;
  final double masterGainDb;

  const DspSnapshot({
    required this.activePreset,
    required this.gainsDb,
    required this.preampGainDb,
    required this.bassBoost,
    required this.trebleBoost,
    required this.virtualizer,
    required this.masterGainDb,
  });

  Map<String, dynamic> toJson() => {
    'activePreset': activePreset,
    'gainsDb': gainsDb,
    'preampGainDb': preampGainDb,
    'bassBoost': bassBoost,
    'trebleBoost': trebleBoost,
    'virtualizer': virtualizer,
    'masterGainDb': masterGainDb,
  };

  factory DspSnapshot.fromJson(Map<String, dynamic> m) {
    final rawGains = (m['gainsDb'] as List?) ?? const [];
    final gains = List<double>.generate(
      EqualizerState.defaultFrequencies.length,
      (i) => i < rawGains.length
          ? ((rawGains[i] as num?)?.toDouble() ?? 0.0).clamp(-12.0, 12.0)
          : 0.0,
    );
    return DspSnapshot(
      activePreset: (m['activePreset'] as String?) ?? 'Custom',
      gainsDb: gains,
      preampGainDb: ((m['preampGainDb'] as num?)?.toDouble() ?? 0.0).clamp(-6.0, 6.0),
      bassBoost: ((m['bassBoost'] as num?)?.toDouble() ?? 0.35).clamp(0.0, 1.0),
      trebleBoost: ((m['trebleBoost'] as num?)?.toDouble() ?? 0.25).clamp(0.0, 1.0),
      virtualizer: ((m['virtualizer'] as num?)?.toDouble() ?? 0.30).clamp(0.0, 1.0),
      masterGainDb: ((m['masterGainDb'] as num?)?.toDouble() ?? 0.0).clamp(-12.0, 6.0),
    );
  }

  bool matchesSettings(DspSnapshot other) {
    if (preampGainDb != other.preampGainDb ||
        bassBoost != other.bassBoost ||
        trebleBoost != other.trebleBoost ||
        virtualizer != other.virtualizer ||
        masterGainDb != other.masterGainDb ||
        gainsDb.length != other.gainsDb.length) {
      return false;
    }
    for (int i = 0; i < gainsDb.length; i++) {
      if ((gainsDb[i] - other.gainsDb[i]).abs() > 0.01) return false;
    }
    return true;
  }
}

class StudioCustomPreset {
  final String id;
  final String name;
  final DspSnapshot snapshot;

  const StudioCustomPreset({
    required this.id,
    required this.name,
    required this.snapshot,
  });

  StudioCustomPreset copyWith({String? name, DspSnapshot? snapshot}) =>
      StudioCustomPreset(
        id: id,
        name: name ?? this.name,
        snapshot: snapshot ?? this.snapshot,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'snapshot': snapshot.toJson(),
  };

  factory StudioCustomPreset.fromJson(Map<String, dynamic> m) =>
      StudioCustomPreset(
        id: (m['id'] as String?) ?? DateTime.now().microsecondsSinceEpoch.toString(),
        name: (m['name'] as String?) ?? 'Custom Preset',
        snapshot: DspSnapshot.fromJson(
          (m['snapshot'] as Map?)?.cast<String, dynamic>() ?? const {},
        ),
      );
}

class EqualizerState {
  final bool isEnabled;
  final String activePreset;
  final List<EqualizerBand> bands;
  final double preampGainDb; // -6.0 to +6.0 dB
  final double bassBoost; // 0.0 to 1.0
  final double trebleBoost; // 0.0 to 1.0
  final double virtualizer; // 0.0 to 1.0 (Spatial width)
  final double masterGainDb; // -12.0 to +6.0 dB (Master Output Trim)
  final List<StudioCustomPreset> customPresets;
  final String activeAbSlot; // 'A' or 'B'
  final DspSnapshot? inactiveSlotSnapshot;
  final List<DspSnapshot> undoStack;
  final List<DspSnapshot> redoStack;

  const EqualizerState({
    this.isEnabled = true,
    this.activePreset = 'Prismatic Neon',
    required this.bands,
    this.preampGainDb = 0.0,
    this.bassBoost = 0.35,
    this.trebleBoost = 0.25,
    this.virtualizer = 0.30,
    this.masterGainDb = 0.0,
    this.customPresets = const [],
    this.activeAbSlot = 'A',
    this.inactiveSlotSnapshot,
    this.undoStack = const [],
    this.redoStack = const [],
  });

  /// 10-Band Professional Studio Standard Frequencies
  static const List<int> defaultFrequencies = [
    32,
    64,
    125,
    250,
    500,
    1000,
    2000,
    4000,
    8000,
    16000,
  ];

  static EqualizerState initial() {
    final state = EqualizerState(
      bands: defaultFrequencies
          .map((f) => EqualizerBand(frequencyHz: f, gainDb: 0.0))
          .toList(),
    );
    return state.applyPresetValues('Prismatic Neon');
  }

  DspSnapshot toSnapshot() => DspSnapshot(
    activePreset: activePreset,
    gainsDb: bands.map((b) => b.gainDb).toList(growable: false),
    preampGainDb: preampGainDb,
    bassBoost: bassBoost,
    trebleBoost: trebleBoost,
    virtualizer: virtualizer,
    masterGainDb: masterGainDb,
  );

  bool get canUndo => undoStack.isNotEmpty;
  bool get canRedo => redoStack.isNotEmpty;

  /// Effective peak worst-case stage sum (dB) to alert user before digital overload.
  double get estimatedPeakHeadroomDb {
    if (!isEnabled) return masterGainDb;
    final maxBand = bands.fold<double>(0.0, (m, b) => max(m, b.gainDb));
    return preampGainDb + masterGainDb + maxBand + bassBoost * 4.5 + trebleBoost * 3.5;
  }

  bool get isOverloadWarning => isEnabled && estimatedPeakHeadroomDb >= 11.5;

  EqualizerState copyWith({
    bool? isEnabled,
    String? activePreset,
    List<EqualizerBand>? bands,
    double? preampGainDb,
    double? bassBoost,
    double? trebleBoost,
    double? virtualizer,
    double? masterGainDb,
    List<StudioCustomPreset>? customPresets,
    String? activeAbSlot,
    DspSnapshot? inactiveSlotSnapshot,
    bool clearInactiveSlot = false,
    List<DspSnapshot>? undoStack,
    List<DspSnapshot>? redoStack,
  }) {
    return EqualizerState(
      isEnabled: isEnabled ?? this.isEnabled,
      activePreset: activePreset ?? this.activePreset,
      bands: bands ?? this.bands,
      preampGainDb: preampGainDb ?? this.preampGainDb,
      bassBoost: bassBoost ?? this.bassBoost,
      trebleBoost: trebleBoost ?? this.trebleBoost,
      virtualizer: virtualizer ?? this.virtualizer,
      masterGainDb: masterGainDb ?? this.masterGainDb,
      customPresets: customPresets ?? this.customPresets,
      activeAbSlot: activeAbSlot ?? this.activeAbSlot,
      inactiveSlotSnapshot: clearInactiveSlot
          ? null
          : (inactiveSlotSnapshot ?? this.inactiveSlotSnapshot),
      undoStack: undoStack ?? this.undoStack,
      redoStack: redoStack ?? this.redoStack,
    );
  }

  /// Calculates composite gain multiplier for platforms using scalar output trim.
  double computeAcousticGainMultiplier() {
    final masterMult = pow(10.0, masterGainDb / 20.0).toDouble();
    if (!isEnabled) return masterMult.clamp(0.2, 2.0);

    final preampMultiplier = pow(10.0, preampGainDb / 20.0).toDouble();
    double lowEndSum = 0.0;
    for (int i = 0; i < min(4, bands.length); i++) {
      lowEndSum += bands[i].gainDb;
    }
    final avgLowDb = (lowEndSum / 4.0) + (bassBoost * 6.0);
    final bassEnergy = pow(10.0, (avgLowDb * 0.15) / 20.0).toDouble();

    double highEndSum = 0.0;
    for (int i = max(0, bands.length - 3); i < bands.length; i++) {
      highEndSum += bands[i].gainDb;
    }
    final avgHighDb = (highEndSum / 3.0) + (trebleBoost * 4.0);
    final trebleEnergy = pow(10.0, (avgHighDb * 0.1) / 20.0).toDouble();

    return (masterMult * preampMultiplier * (0.6 + 0.25 * bassEnergy + 0.15 * trebleEnergy))
        .clamp(0.15, 2.0);
  }

  EqualizerState applySnapshot(DspSnapshot snap) {
    final nextBands = List<EqualizerBand>.generate(
      defaultFrequencies.length,
      (i) => EqualizerBand(
        frequencyHz: defaultFrequencies[i],
        gainDb: i < snap.gainsDb.length ? snap.gainsDb[i].clamp(-12.0, 12.0) : 0.0,
      ),
    );
    return copyWith(
      activePreset: snap.activePreset,
      bands: nextBands,
      preampGainDb: snap.preampGainDb,
      bassBoost: snap.bassBoost,
      trebleBoost: snap.trebleBoost,
      virtualizer: snap.virtualizer,
      masterGainDb: snap.masterGainDb,
    );
  }

  EqualizerState applyPresetValues(String presetName) {
    // Check user custom preset first
    for (final custom in customPresets) {
      if (custom.name == presetName) {
        return applySnapshot(custom.snapshot).copyWith(activePreset: custom.name);
      }
    }

    if (presetName == 'Custom') {
      return copyWith(activePreset: 'Custom');
    }

    List<double> gains;
    double bass = bassBoost;
    double treble = trebleBoost;

    switch (presetName) {
      case 'Prismatic Neon':
        gains = [4.5, 4.0, 2.0, -0.5, 0.5, 1.5, 3.0, 4.5, 5.5, 6.0];
        bass = 0.45;
        treble = 0.40;
        break;
      case 'Sub-Bass Thump':
        gains = [9.0, 7.5, 5.0, 2.5, 0.0, -1.0, -0.5, 0.5, 1.5, 2.0];
        bass = 0.85;
        treble = 0.15;
        break;
      case 'Vocal Clarity':
        gains = [-3.0, -2.0, -0.5, 1.0, 3.5, 5.0, 4.0, 2.5, 1.0, 0.0];
        bass = 0.10;
        treble = 0.35;
        break;
      case 'Electronic & EDM':
        gains = [6.5, 5.5, 3.0, -1.0, -1.5, 1.0, 2.5, 4.0, 5.5, 6.5];
        bass = 0.65;
        treble = 0.50;
        break;
      case 'Rock & Metal':
        gains = [5.5, 4.0, 2.0, -1.5, -2.0, 1.0, 3.5, 5.0, 4.5, 4.0];
        bass = 0.50;
        treble = 0.40;
        break;
      case 'Jazz & Acoustic':
        gains = [2.5, 2.0, 1.5, 1.0, 2.0, 2.5, 2.0, 1.5, 1.0, 0.5];
        bass = 0.25;
        treble = 0.20;
        break;
      case 'Lo-Fi Warmth':
        gains = [4.0, 4.5, 3.0, 1.0, 0.0, -1.5, -3.0, -4.5, -6.5, -9.0];
        bass = 0.55;
        treble = 0.05;
        break;
      case 'Flat':
      default:
        gains = List.filled(defaultFrequencies.length, 0.0);
        bass = 0.0;
        treble = 0.0;
        break;
    }

    final newBands = List<EqualizerBand>.generate(
      defaultFrequencies.length,
      (i) => EqualizerBand(
        frequencyHz: defaultFrequencies[i],
        gainDb: gains[i],
      ),
    );

    return copyWith(
      activePreset: presetName,
      bands: newBands,
      bassBoost: bass,
      trebleBoost: treble,
    );
  }
}

final equalizerProvider =
    StateNotifierProvider<EqualizerNotifier, EqualizerState>((ref) {
      return EqualizerNotifier(ref.read(preferencesServiceProvider));
    });

class EqualizerNotifier extends StateNotifier<EqualizerState> {
  final PreferencesService _prefs;
  Timer? _persistDebounce;
  bool _checkpointOpen = false;

  EqualizerNotifier(this._prefs) : super(EqualizerState.initial()) {
    unawaited(_restoreFromPrefs());
  }

  @override
  void dispose() {
    _persistDebounce?.cancel();
    super.dispose();
  }

  Future<void> _restoreFromPrefs() async {
    try {
      final presetsJson = await _prefs.getStudioCustomPresetsJson();
      List<StudioCustomPreset> loadedPresets = const [];
      if (presetsJson != null && presetsJson.isNotEmpty) {
        final decoded = jsonDecode(presetsJson) as List<dynamic>;
        loadedPresets = decoded
            .whereType<Map>()
            .map((m) => StudioCustomPreset.fromJson(m.cast<String, dynamic>()))
            .toList(growable: false);
      }

      final stateJson = await _prefs.getStudioEqStateJson();
      if (stateJson != null && stateJson.isNotEmpty) {
        final m = jsonDecode(stateJson) as Map<String, dynamic>;
        final snap = DspSnapshot.fromJson(m);
        final isEnabled = (m['isEnabled'] as bool?) ?? true;
        final activeSlot = (m['activeAbSlot'] as String?) ?? 'A';
        final rawOther = m['inactiveSlotSnapshot'];
        final otherSnap = rawOther is Map
            ? DspSnapshot.fromJson(rawOther.cast<String, dynamic>())
            : null;
        state = state
            .copyWith(
              customPresets: loadedPresets,
              isEnabled: isEnabled,
              activeAbSlot: activeSlot,
              inactiveSlotSnapshot: otherSnap,
            )
            .applySnapshot(snap);
      } else if (loadedPresets.isNotEmpty) {
        state = state.copyWith(customPresets: loadedPresets);
      }
    } catch (_) {}
  }

  void _schedulePersist() {
    _persistDebounce?.cancel();
    _persistDebounce = Timer(const Duration(milliseconds: 350), () {
      unawaited(saveNow());
    });
  }

  Future<void> saveNow() async {
    try {
      final payload = {
        ...state.toSnapshot().toJson(),
        'isEnabled': state.isEnabled,
        'activeAbSlot': state.activeAbSlot,
        if (state.inactiveSlotSnapshot != null)
          'inactiveSlotSnapshot': state.inactiveSlotSnapshot!.toJson(),
      };
      await _prefs.saveStudioEqStateJson(jsonEncode(payload));
      await _prefs.saveStudioCustomPresetsJson(
        jsonEncode(state.customPresets.map((p) => p.toJson()).toList()),
      );
    } catch (_) {}
  }

  /// Marks the start of a continuous drag gesture so one Undo entry covers the sweep.
  void beginGestureCheckpoint() {
    if (_checkpointOpen) return;
    _checkpointOpen = true;
    _pushUndo(state.toSnapshot());
  }

  void endGestureCheckpoint() {
    _checkpointOpen = false;
  }

  void _pushUndo(DspSnapshot snap) {
    final stack = state.undoStack;
    if (stack.isNotEmpty && stack.last.matchesSettings(snap)) return;
    final nextUndo = [...stack, snap];
    if (nextUndo.length > 30) {
      nextUndo.removeRange(0, nextUndo.length - 30);
    }
    state = state.copyWith(undoStack: nextUndo, redoStack: const []);
  }

  void _recordDiscreteEdit() {
    if (!_checkpointOpen) {
      _pushUndo(state.toSnapshot());
    }
  }

  void toggleEnabled() {
    state = state.copyWith(isEnabled: !state.isEnabled);
    _schedulePersist();
  }

  void setBandGain(int index, double gainDb) {
    if (index < 0 || index >= state.bands.length) return;
    _recordDiscreteEdit();
    final updatedBands = List<EqualizerBand>.from(state.bands);
    updatedBands[index] = updatedBands[index].copyWith(
      gainDb: gainDb.clamp(-12.0, 12.0),
    );
    state = state.copyWith(bands: updatedBands, activePreset: 'Custom');
    _schedulePersist();
  }

  void zeroAllBands() {
    _pushUndo(state.toSnapshot());
    final zeroBands = state.bands
        .map((b) => b.copyWith(gainDb: 0.0))
        .toList(growable: false);
    state = state.copyWith(bands: zeroBands, activePreset: 'Flat');
    _schedulePersist();
  }

  void setPreampGain(double gainDb) {
    _recordDiscreteEdit();
    state = state.copyWith(preampGainDb: gainDb.clamp(-6.0, 6.0));
    _schedulePersist();
  }

  void setBassBoost(double value) {
    _recordDiscreteEdit();
    state = state.copyWith(bassBoost: value.clamp(0.0, 1.0));
    _schedulePersist();
  }

  void setTrebleBoost(double value) {
    _recordDiscreteEdit();
    state = state.copyWith(trebleBoost: value.clamp(0.0, 1.0));
    _schedulePersist();
  }

  void setVirtualizer(double value) {
    _recordDiscreteEdit();
    state = state.copyWith(virtualizer: value.clamp(0.0, 1.0));
    _schedulePersist();
  }

  void setMasterGainDb(double gainDb) {
    _recordDiscreteEdit();
    state = state.copyWith(masterGainDb: gainDb.clamp(-12.0, 6.0));
    _schedulePersist();
  }

  void applyPreset(String presetName) {
    _pushUndo(state.toSnapshot());
    state = state.applyPresetValues(presetName);
    _schedulePersist();
  }

  void resetToFlat() {
    _pushUndo(state.toSnapshot());
    state = state
        .applyPresetValues('Flat')
        .copyWith(preampGainDb: 0.0, virtualizer: 0.30, masterGainDb: 0.0);
    _schedulePersist();
  }

  void undo() {
    if (!state.canUndo) return;
    final prev = state.undoStack.last;
    final nextUndo = state.undoStack.sublist(0, state.undoStack.length - 1);
    final nextRedo = [...state.redoStack, state.toSnapshot()];
    state = state
        .applySnapshot(prev)
        .copyWith(undoStack: nextUndo, redoStack: nextRedo);
    _schedulePersist();
  }

  void redo() {
    if (!state.canRedo) return;
    final nextSnap = state.redoStack.last;
    final nextRedo = state.redoStack.sublist(0, state.redoStack.length - 1);
    final nextUndo = [...state.undoStack, state.toSnapshot()];
    state = state
        .applySnapshot(nextSnap)
        .copyWith(undoStack: nextUndo, redoStack: nextRedo);
    _schedulePersist();
  }

  void switchAbSlot(String slot) {
    final target = slot == 'B' ? 'B' : 'A';
    if (target == state.activeAbSlot) return;
    final currentSnap = state.toSnapshot();
    final otherSnap = state.inactiveSlotSnapshot ?? currentSnap;
    state = state
        .applySnapshot(otherSnap)
        .copyWith(activeAbSlot: target, inactiveSlotSnapshot: currentSnap);
    _schedulePersist();
  }

  void copyActiveSlotToInactive() {
    state = state.copyWith(inactiveSlotSnapshot: state.toSnapshot());
    _schedulePersist();
  }

  void saveCustomPreset(String rawName) {
    final clean = rawName.trim();
    if (clean.isEmpty) return;
    final snap = state.toSnapshot().copyWithName(clean);
    final existingIdx = state.customPresets.indexWhere(
      (p) => p.name.toLowerCase() == clean.toLowerCase(),
    );
    final list = List<StudioCustomPreset>.from(state.customPresets);
    if (existingIdx >= 0) {
      list[existingIdx] = list[existingIdx].copyWith(name: clean, snapshot: snap);
    } else {
      list.add(
        StudioCustomPreset(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          name: clean,
          snapshot: snap,
        ),
      );
    }
    state = state.copyWith(customPresets: list, activePreset: clean);
    unawaited(saveNow());
  }

  void renameCustomPreset(String id, String nextName) {
    final clean = nextName.trim();
    if (clean.isEmpty) return;
    String? oldName;
    final list = state.customPresets.map((p) {
      if (p.id == id) {
        oldName = p.name;
        return p.copyWith(name: clean, snapshot: p.snapshot.copyWithName(clean));
      }
      return p;
    }).toList(growable: false);
    final updatedActive =
        (oldName != null && state.activePreset == oldName) ? clean : state.activePreset;
    state = state.copyWith(customPresets: list, activePreset: updatedActive);
    unawaited(saveNow());
  }

  void deleteCustomPreset(String id) {
    String? removedName;
    final list = <StudioCustomPreset>[];
    for (final p in state.customPresets) {
      if (p.id == id) {
        removedName = p.name;
      } else {
        list.add(p);
      }
    }
    final nextActive =
        (removedName != null && state.activePreset == removedName)
            ? 'Custom'
            : state.activePreset;
    state = state.copyWith(customPresets: list, activePreset: nextActive);
    unawaited(saveNow());
  }
}

extension on DspSnapshot {
  DspSnapshot copyWithName(String name) => DspSnapshot(
    activePreset: name,
    gainsDb: gainsDb,
    preampGainDb: preampGainDb,
    bassBoost: bassBoost,
    trebleBoost: trebleBoost,
    virtualizer: virtualizer,
    masterGainDb: masterGainDb,
  );
}

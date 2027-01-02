import 'dart:convert';

import '../../core/l10n/strings.dart';
import 'adjust_params.dart';
import 'filter_recipe.dart';

enum FilterPresetType { builtin, custom }

enum FilterBrand { fujifilm, leica }

FilterBrand? _filterBrandFromName(Object? raw) {
  if (raw is! String) return null;
  for (final brand in FilterBrand.values) {
    if (brand.name == raw) return brand;
  }
  return null;
}

class FilterPreset {
  final String id;
  final String name;
  final FilterPresetType type;
  final String lutPath;
  final AdjustParams params;
  final double defaultIntensity;
  final String thumbnailPath;
  final DateTime createdAt;
  final DateTime updatedAt;
  final FilterRecipe? recipe;
  final FilterBrand? brand;

  const FilterPreset({
    required this.id,
    required this.name,
    required this.type,
    required this.lutPath,
    required this.params,
    required this.defaultIntensity,
    required this.thumbnailPath,
    required this.createdAt,
    required this.updatedAt,
    this.recipe,
    this.brand,
  });

  FilterPreset copyWith({
    String? id,
    String? name,
    FilterPresetType? type,
    String? lutPath,
    AdjustParams? params,
    double? defaultIntensity,
    String? thumbnailPath,
    DateTime? createdAt,
    DateTime? updatedAt,
    FilterRecipe? recipe,
    FilterBrand? brand,
  }) {
    return FilterPreset(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      lutPath: lutPath ?? this.lutPath,
      params: params ?? this.params,
      defaultIntensity: defaultIntensity ?? this.defaultIntensity,
      thumbnailPath: thumbnailPath ?? this.thumbnailPath,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      recipe: recipe ?? this.recipe,
      brand: brand ?? this.brand,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type.name,
        'lut_path': lutPath,
        'params': params.toJson(),
        'default_intensity': defaultIntensity,
        'thumbnail_path': thumbnailPath,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        'recipe': effectiveRecipe.toJson(),
        if (brand != null) 'brand': brand!.name,
      };

  factory FilterPreset.fromJson(Map<String, dynamic> json) {
    final type = json['type'] == 'custom'
        ? FilterPresetType.custom
        : FilterPresetType.builtin;
    final lutPath = json['lut_path'] as String;
    final recipeJson = json['recipe'];
    return FilterPreset(
      id: json['id'] as String,
      name: json['name'] as String,
      type: type,
      lutPath: lutPath,
      params: AdjustParams.fromJson(json['params'] as Map<String, dynamic>),
      defaultIntensity: (json['default_intensity'] as num).toDouble(),
      thumbnailPath: json['thumbnail_path'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      recipe: recipeJson is Map
          ? FilterRecipe.fromJson(Map<String, dynamic>.from(recipeJson))
          : FilterRecipe.legacy(
              hasLut: lutPath.isNotEmpty,
              presetType: type.name,
            ),
      brand: _filterBrandFromName(json['brand']),
    );
  }

  String toJsonString() => jsonEncode(toJson());

  bool get isCustom => type == FilterPresetType.custom;
  bool get isBuiltin => type == FilterPresetType.builtin;

  /// Legacy presets acquire this deterministic v0 descriptor on read and are
  /// serialized as v1 on their next repository write.
  FilterRecipe get effectiveRecipe =>
      recipe ??
      FilterRecipe.legacy(
        hasLut: lutPath.isNotEmpty,
        presetType: type.name,
      );
}

/// Product-visible built-in filters.
///
/// '기본' 묶음은 tool/make_basic_filters.py가 만들고, 나머지는 Fujifilm과 Leica 계열이다.
/// 맨 앞의 Original은 필터를 벗기는 칸이다. Each thumbnail is generated from one fixed scene with
/// the preset LUT applied so users compare color intent instead of scene content.
class BuiltinPresets {
  static const originalId = 'original';

  static FilterPreset _lut({
    required String id,
    required String name,
    FilterBrand? brand,
    double intensity = 0.9,
  }) =>
      FilterPreset(
        id: id,
        name: name,
        type: FilterPresetType.builtin,
        lutPath: 'assets/luts/$id.bin',
        params: AdjustParams.zero,
        defaultIntensity: intensity,
        thumbnailPath: 'assets/images/${id}_thumb.jpg',
        createdAt: DateTime(2026, 5, 3),
        updatedAt: DateTime(2026, 5, 3),
        brand: brand,
      );

  static FilterPreset get original => FilterPreset(
        id: originalId,
        name: 'Original',
        type: FilterPresetType.builtin,
        lutPath: '',
        params: AdjustParams.zero,
        defaultIntensity: 1,
        thumbnailPath: 'assets/images/original_thumb.jpg',
        createdAt: DateTime(2026, 5, 3),
        updatedAt: DateTime(2026, 5, 3),
      );

  static const _basicIds = [
    'clear',
    'vivid',
    'warm',
    'pastel',
    'pink',
    'faded',
    'cinema',
    'calm',
    'sunset',
    'dawn',
    'food',
    'night',
    'mono',
  ];

  /// 어떤 사진에나 쓰는 필터. 이름은 앱의 언어를 따른다.
  static List<FilterPreset> get basic => [
        for (final id in _basicIds)
          _lut(
            id: 'basic_$id',
            name: S.get('filter.$id'),
            // 덜 입힌 흑백은 색이 옅게 남아 흑백으로 보이지 않는다.
            intensity: id == 'mono' ? 1.0 : 0.9,
          ),
      ];

  static FilterPreset get fujiProvia =>
      _lut(id: 'fuji_provia', name: 'Provia', brand: FilterBrand.fujifilm);
  static FilterPreset get fujiVelvia => _lut(
      id: 'fuji_velvia',
      name: 'Velvia',
      brand: FilterBrand.fujifilm,
      intensity: 0.85);
  static FilterPreset get fujiAstia =>
      _lut(id: 'fuji_astia', name: 'Astia', brand: FilterBrand.fujifilm);
  static FilterPreset get fujiClassicChrome => _lut(
      id: 'fuji_classic_chrome',
      name: 'Classic Chrome',
      brand: FilterBrand.fujifilm);
  static FilterPreset get fujiClassicNegative => _lut(
      id: 'fuji_classic_neg',
      name: 'Classic Negative',
      brand: FilterBrand.fujifilm);
  static FilterPreset get fujiNostalgicNegative => _lut(
      id: 'fuji_nostalgic_neg',
      name: 'Nostalgic Negative',
      brand: FilterBrand.fujifilm);
  static FilterPreset get fujiProNegativeHigh => _lut(
      id: 'fuji_pro_neg_hi', name: 'Pro Neg. Hi', brand: FilterBrand.fujifilm);
  static FilterPreset get fujiProNegativeStandard => _lut(
      id: 'fuji_pro_neg_std',
      name: 'Pro Neg. Std',
      brand: FilterBrand.fujifilm);
  static FilterPreset get fujiEterna =>
      _lut(id: 'fuji_eterna', name: 'Eterna', brand: FilterBrand.fujifilm);
  static FilterPreset get fujiAcros => _lut(
      id: 'fuji_acros',
      name: 'ACROS',
      brand: FilterBrand.fujifilm,
      intensity: 1);
  static FilterPreset get fujiAcrosYellow => _lut(
      id: 'fuji_acros_ye',
      name: 'ACROS + Ye',
      brand: FilterBrand.fujifilm,
      intensity: 1);
  static FilterPreset get fujiAcrosRed => _lut(
      id: 'fuji_acros_r',
      name: 'ACROS + R',
      brand: FilterBrand.fujifilm,
      intensity: 1);
  static FilterPreset get fujiAcrosGreen => _lut(
      id: 'fuji_acros_g',
      name: 'ACROS + G',
      brand: FilterBrand.fujifilm,
      intensity: 1);
  static FilterPreset get fujiSepia => _lut(
      id: 'fuji_sepia',
      name: 'Sepia',
      brand: FilterBrand.fujifilm,
      intensity: 0.85);
  static FilterPreset get leicaM8 =>
      _lut(id: 'leica_m8', name: 'M8', brand: FilterBrand.leica);
  static FilterPreset get leicaM8BlackAndWhite => _lut(
      id: 'leica_m8_bw',
      name: 'M8 Monochrom',
      brand: FilterBrand.leica,
      intensity: 1);
  static FilterPreset get leicaChocolate =>
      _lut(id: 'leica_chocolate', name: 'Chocolate', brand: FilterBrand.leica);
  static FilterPreset get leicaChocolateHighContrast => _lut(
      id: 'leica_chocolate_hc', name: 'Chocolate HC', brand: FilterBrand.leica);
  static FilterPreset get leicaChocolateExtraHighContrast => _lut(
      id: 'leica_chocolate_ehc',
      name: 'Chocolate EHC',
      brand: FilterBrand.leica,
      intensity: 0.85);

  static List<FilterPreset> get all => [
        original,
        ...basic,
        fujiProvia,
        fujiVelvia,
        fujiAstia,
        fujiClassicChrome,
        fujiClassicNegative,
        fujiNostalgicNegative,
        fujiProNegativeHigh,
        fujiProNegativeStandard,
        fujiEterna,
        fujiAcros,
        fujiAcrosYellow,
        fujiAcrosRed,
        fujiAcrosGreen,
        fujiSepia,
        leicaM8,
        leicaM8BlackAndWhite,
        leicaChocolate,
        leicaChocolateHighContrast,
        leicaChocolateExtraHighContrast,
      ];
}

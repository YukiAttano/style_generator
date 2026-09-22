import "package:analyzer/dart/analysis/results.dart";
import "package:analyzer/dart/analysis/session.dart";
import "package:analyzer/dart/element/element.dart";
import "package:analyzer/dart/element/type.dart";
import "package:build/build.dart";
import "package:style_generator_annotation/copy_with_generator_annotation.dart";
import "package:style_generator_annotation/equality_generator_annotation.dart";
import "package:style_generator_annotation/style_generator_annotation.dart";
import "package:style_generator_annotation/to_string_generator_annotation.dart";

import "../annotations/copy_with_config.dart";
import "../annotations/copy_with_key_internal.dart";
import "../annotations/equality_config.dart";
import "../annotations/equality_key_internal.dart";
import "../annotations/style_config.dart";
import "../annotations/style_key_internal.dart";
import "../annotations/to_string_config.dart";
import "../annotations/to_string_key_internal.dart";
import "annotation_converter/annotation_converter.dart";
import "annotation_converter/json_annotation_converter.dart";

class LookupStore {
  static const String styleAnnotationPackage = "package:style_generator_annotation/style_generator_annotation.dart";
  static const String copyWithAnnotationPackage = "package:style_generator_annotation/copy_with_generator_annotation.dart";
  static const String equalityAnnotationPackage = "package:style_generator_annotation/equality_generator_annotation.dart";
  static const String toStringAnnotationPackage = "package:style_generator_annotation/to_string_generator_annotation.dart";
  static const String widgetsPackage = "package:flutter/widgets.dart";

  static const String styleKeyName = StyleKeyInternal.srcAnnotationName;
  static const String styleName = StyleConfig.srcAnnotationName;
  static const String copyWithName = CopyWithConfig.srcAnnotationName;
  static const String copyWithKeyName = CopyWithKeyInternal.srcAnnotationName;
  static const String equalityName = EqualityConfig.srcAnnotationName;
  static const String equalityKeyName = EqualityKeyInternal.srcAnnotationName;
  static const String toStringName = ToStringConfig.srcAnnotationName;
  static const String toStringKeyName = ToStringKeyInternal.srcAnnotationName;
  static const String buildContextName = "BuildContext";

  final Map<String, AnnotationConverter> _libraryAnnotations = {};

  final Map<String, DartType> _dartTypes = {};

  bool _isInitialized = false;

  AnnotationConverter<Style> get styleAnnoConverter => _libraryAnnotations[styleName]! as AnnotationConverter<Style>;
  AnnotationConverter<StyleKeyInternal> get styleKeyAnnoConverter => _libraryAnnotations[styleKeyName]! as AnnotationConverter<StyleKeyInternal>;

  AnnotationConverter<CopyWith> get copyWithAnnoConverter => _libraryAnnotations[copyWithName]! as AnnotationConverter<CopyWith>;
  AnnotationConverter<CopyWithKeyInternal> get copyWithKeyAnnoConverter => _libraryAnnotations[copyWithKeyName]! as AnnotationConverter<CopyWithKeyInternal>;

  AnnotationConverter<Equality> get equalityAnnoConverter => _libraryAnnotations[equalityName]! as AnnotationConverter<Equality>;
  AnnotationConverter<EqualityKeyInternal> get equalityKeyAnnoConverter => _libraryAnnotations[equalityKeyName]! as AnnotationConverter<EqualityKeyInternal>;

  AnnotationConverter<ToString> get toStringAnnoConverter => _libraryAnnotations[toStringName]! as AnnotationConverter<ToString>;
  AnnotationConverter<ToStringKeyInternal> get toStringKeyAnnoConverter => _libraryAnnotations[toStringKeyName]! as AnnotationConverter<ToStringKeyInternal>;

  DartType get buildContextType => _dartTypes[buildContextName]!;

  late ResolvedLibraryResult _resolvedLibrary;
  ResolvedLibraryResult get resolvedLibrary {
    assert(_isInitialized, "You must initialize this object first with init()");
    return _resolvedLibrary;
  }

  LookupStore();

  Future<void> init(BuildStep buildStep) async {
    await _initResolvedLibrary(buildStep);

    if (_isInitialized) return Future.value();

    await _initStyle(buildStep);
    await _initBuildContext(buildStep);

    _isInitialized = true;
  }

  /// Resolves the current library and all its references to existing elements
  ///
  /// This result should not be cached to avoid stale references
  Future<void> _initResolvedLibrary(BuildStep buildStep) async {
    LibraryElement lib = await buildStep.inputLibrary;

    AnalysisSession session = lib.session;
    _resolvedLibrary = await session.getResolvedLibraryByElement(lib) as ResolvedLibraryResult;
  }

  Future<void> _initStyle(BuildStep buildStep) async {
    AssetId styleAsset = AssetId.resolve(Uri.parse(styleAnnotationPackage));
    AssetId copyWithAsset = AssetId.resolve(Uri.parse(copyWithAnnotationPackage));
    AssetId equalityAsset = AssetId.resolve(Uri.parse(equalityAnnotationPackage));
    AssetId toStringAsset = AssetId.resolve(Uri.parse(toStringAnnotationPackage));
    LibraryElement styleLib = await buildStep.resolver.libraryFor(styleAsset);
    LibraryElement copyWithLib = await buildStep.resolver.libraryFor(copyWithAsset);
    LibraryElement equalityLib = await buildStep.resolver.libraryFor(equalityAsset);
    LibraryElement toStringLib = await buildStep.resolver.libraryFor(toStringAsset);

    // create ClassElements of our annotations and
    // create converter for the ClassElements to read the configured Annotations from real DartObjects
    _createAnnotationFromJson<Style>(styleLib, styleName, Style.fromJson);
    _createAnnotationFromMap<StyleKeyInternal>(styleLib, styleKeyName, (map) => createStyleKey(resolvedLibrary, map));
    _createAnnotationFromJson<CopyWith>(copyWithLib, copyWithName, CopyWith.fromJson);
    _createAnnotationFromJson<CopyWithKeyInternal>(copyWithLib, copyWithKeyName, CopyWithKeyInternal.fromJson);
    _createAnnotationFromJson<Equality>(equalityLib, equalityName, Equality.fromJson);
    _createAnnotationFromJson<EqualityKeyInternal>(equalityLib, equalityKeyName, EqualityKeyInternal.fromJson);
    _createAnnotationFromJson<ToString>(toStringLib, toStringName, ToString.fromJson);
    _createAnnotationFromMap<ToStringKeyInternal>(toStringLib, toStringKeyName, (map) => createToStringKey(resolvedLibrary, map));
  }

  void _createAnnotationFromJson<T>(LibraryElement library, String annoName, AnnotationFromJson<T> fromJson) {
    ClassElement? annoElement = library.exportNamespace.get2(annoName) as ClassElement?;

    if (annoElement != null) {
      _libraryAnnotations[annoName] = JsonAnnotationConverter<T>(
        annotationClass: annoElement,
        buildAnnotation: fromJson,
      );
    }
  }

  void _createAnnotationFromMap<T>(LibraryElement library, String annoName, AnnotationFromMap<T> fromMap) {
    ClassElement? annoElement = library.exportNamespace.get2(annoName) as ClassElement?;

    if (annoElement != null) {
      _libraryAnnotations[annoName] = AnnotationConverter<T>(
        annotationClass: annoElement,
        buildAnnotation: fromMap,
      );
    }
  }

  Future<void> _initBuildContext(BuildStep buildStep) async {
    AssetId widgetsAsset = AssetId.resolve(Uri.parse(widgetsPackage));
    LibraryElement widgetsLib = await buildStep.resolver.libraryFor(widgetsAsset);
    ClassElement? buildContextElement = widgetsLib.exportNamespace.get2(buildContextName) as ClassElement?;

    if (buildContextElement != null) {
      _dartTypes[buildContextName] = buildContextElement.thisType.extensionTypeErasure;
    }
  }
}

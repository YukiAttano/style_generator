import "package:analyzer/dart/analysis/results.dart";
import "package:analyzer/dart/ast/ast.dart";
import "package:analyzer/dart/ast/syntactic_entity.dart";
import "package:analyzer/dart/element/element.dart";
import "package:analyzer/dart/element/nullability_suffix.dart";
import "package:analyzer/dart/element/type.dart";
import "package:analyzer/dart/element/type_provider.dart";
import "package:meta/meta.dart";

import "../extensions/dart_type_extension.dart";
import "../extensions/element/element_extension.dart";
import "resolved_import.dart";

class TypeInformation {
  final TypeParameterElement parameter;
  final ResolvedType argument;

  const TypeInformation(this.parameter, this.argument);
}

class ResolvedType {
  /// should only be null when [type] is [DynamicType]
  final LibraryElement? library;
  final DartType type;

  // TypedElement get typedElement => TypedElement(
  //       type: type as InterfaceType,
  //       element: type.element! as ClassElement,
  //       getTypeForArgument: (argument) => typeArguments.firstWhere((element) => element.type == argument),
  //     );

  final TypeAnnotation? typeAnnotation;

  /// whether code gen tools require to add this import, if they list imports
  bool get requireImport => (!type.isFromDartCore || typeImport.hasPrefix) && type is! DynamicType;

  /// set, if the [type] is defined with a prefix `pre.Type variable`
  ///
  /// Example:
  /// ```dart
  /// import '../something.dart' as s;
  ///
  /// class SomeClass {
  ///   final s.Some some; // <-- This prefix is stored
  ///
  ///   SomeClass(this.some);
  /// }
  /// ```
  final ImportPrefixReference? prefixReference;

  /// set, if the import is explicitly defined
  /// _AND_ the element (which created this object) is not used in this library directly
  ///
  /// Example:
  /// ```dart
  /// import '../something.dart'; // <-- This is stored
  /// // import '../something.dart' as s; // <-- might carry a prefix
  ///
  /// class SomeClass extends SuperClass {
  ///   SomeClass(super.some); // <-- not used directly in this library
  /// }
  /// ```
  final ImportDirective? importDirective;

  final List<TypeInformation> typeInformation;

  /// if [type] has type arguments, these are the imports of them
  ///
  /// Example:
  /// `Map<SomeType, SomeOtherType<SomeNestedType>>`
  List<ResolvedImport> typeArgumentImports({bool requiredOnly = true}) {
    List<ResolvedImport> imports = [];

    for (var info in typeInformation) {
      if (requiredOnly) {
        if (info.argument.requireImport) {
          imports.add(info.argument.import);
        }
      } else {
        imports.add(info.argument.import);
      }
    }

    return imports;
  }

  ResolvedImport get prefixedFieldImport => ResolvedImport(
        prefix: prefixReference?.name.lexeme ?? "",
        uri: type.element?.library?.uri ?? Uri(),
      );

  ResolvedImport get indirectFieldImport => ResolvedImport(
        prefix: importDirective?.prefix?.name ?? "",
        uri: (importDirective?.uri != null
                ? Uri.tryParse(importDirective!.uri.stringValue ?? importDirective!.uri.toString())
                : null) ??
            Uri(),
      );

  /// the source library of [type]
  ResolvedImport get typeImport => ResolvedImport(
        uri: type.element?.library?.uri ?? Uri(),
      );

  /// The string representation of [prefixReference]
  ///
  /// Contains a trailing dot.
  ///
  /// Example: `fake.TextStyle` -> `fake.`
  String get typePrefix {
    var i = import;

    return i.prefix.isEmpty ? "" : "${i.prefix}.";
  }

  /// [typePrefix] and the display name of [type] combined
  ///
  /// Example: `fake.TextStyle`
  String getDisplayString() => //"$typePrefix${type.getDisplayString()}";
      "$typePrefix${type.element?.displayName}${typeAsString()}${type.isNullable ? "?" : ""}";

  String typeAsString() {
    if (typeInformation.isEmpty) return "";

    return "<${typeInformation.map((e) => e.argument.getDisplayString()).join(",")}>";
  }

  late final ResolvedImport import = () {
    if (prefixReference != null) return prefixedFieldImport;
    if (importDirective != null) return indirectFieldImport;
    return typeImport;
  }();

  ResolvedType({
    required this.library,
    required this.type,
    required this.typeAnnotation,
    required this.prefixReference,
    required this.importDirective,
    required this.typeInformation,
  });

  factory ResolvedType.resolve({required ResolvedLibraryResult resolvedLib, required PropertyInducingElement element}) {
    TypeAnnotation? typeAnnotation = _getPrefixType(resolvedLib, element);

    ImportDirective? importDirective;

    // we can safely use _searchImportDirectiveIn without the library check.
    // we prevent lookups for FieldElements that are defined in the same library,
    // because multiple import directives could cause false positives. See [DartTypeExtension._importImportsType] for an explanation.
    // This wouldn't be 'wrong', but because we only need this as a fallback if no explicit prefix on the type is given, right now, we can also safe some computing resources here.
    if (resolvedLib.element.library != element.library) {
      importDirective = element.type.searchImportDirectiveIn(resolvedLib);
    }

    var ref = _getPrefixReference(typeAnnotation);

    return ResolvedType(
      library: element.library,
      type: element.type,
      typeAnnotation: typeAnnotation,
      prefixReference: ref,
      importDirective: importDirective,
      typeInformation: element.type is InterfaceType
          ? (element.type as InterfaceType).resolveTypeInformation(resolvedLib)
          : const [],
    );
  }

  factory ResolvedType.resolveInterfaceType({required ResolvedLibraryResult resolvedLib, required InterfaceType type}) {
    TypeAnnotation? typeAnnotation = _getPrefixType(resolvedLib, type.element);

    InterfaceElement element = type.element;

    ImportDirective? importDirective;

    // we can safely use _searchImportDirectiveIn without the library check.
    // we prevent lookups for FieldElements that are defined in the same library,
    // because multiple import directives could cause false positives. See [DartTypeExtension._importImportsType] for an explanation.
    // This wouldn't be 'wrong', but because we only need this as a fallback if no explicit prefix on the type is given, right now, we can also safe some computing resources here.
    if (resolvedLib.element.library != element.library) {
      importDirective = type.searchImportDirectiveIn(resolvedLib);
    }

    return ResolvedType(
      library: element.library,
      type: type,
      typeAnnotation: typeAnnotation,
      prefixReference: _getPrefixReference(typeAnnotation),
      importDirective: importDirective,
      typeInformation: type.resolveTypeInformation(resolvedLib),
    );
  }

  factory ResolvedType.resolveTypeParameterType({
    required ResolvedLibraryResult resolvedLib,
    required TypeParameterType type,
  }) {
    TypeAnnotation? typeAnnotation = _getPrefixType(resolvedLib, type.element);

    TypeParameterElement element = type.element;

    return ResolvedType(
      library: element.library,
      type: type,
      typeAnnotation: typeAnnotation,
      prefixReference: _getPrefixReference(typeAnnotation),
      importDirective: null,
      typeInformation: [],
    );
  }

  factory ResolvedType.dynamicType({
    required ResolvedLibraryResult resolvedLib,
    required DynamicType type,
  }) {
    TypeAnnotation? typeAnnotation = _getPrefixType(resolvedLib, type.element!);

    Element element = type.element!;

    return ResolvedType(
      library: element.library,
      type: type,
      typeAnnotation: typeAnnotation,
      prefixReference: _getPrefixReference(typeAnnotation),
      importDirective: null,
      typeInformation: [],
    );
  }

  /// returns the resolved type of [element]
  ///
  /// only a resolved type carries an import prefix information
  ///
  /// Example:
  /// ```dart
  /// import 'fake' as fake;
  ///
  /// TextStyle? titleStyle;
  /// fake.Color color;
  /// ```
  /// The type annotations in the example are `TextStyle?` and `fake.Color`
  static TypeAnnotation? _getPrefixType(ResolvedLibraryResult resolvedLib, Element element) {
    return element.getPrefixedType(resolvedLib);
  }

  static ImportPrefixReference? _getPrefixReference(TypeAnnotation? annotation) {
    Iterable<SyntacticEntity>? entities = annotation?.childEntities;

    if (entities != null) {
      for (var e in entities) {
        if (e is ImportPrefixReference) {
          return e;
        }
      }
    }

    return null;
  }

  /// Allows overwriting the resolved [type].
  ///
  /// Under some circumstances, it is possible that the resolved [DartType] is a [TypeParameterType].
  /// This happens for example, when a Constructor parameter refers to an (at least) two layer inherited generic parent class.
  /// ```dart
  /// // Example
  /// class DataStuff {}
  ///
  /// class GenChild extends GenIntermediate<DataStuff, String> with _$GenChild {
  ///   final String local;
  ///
  ///   const GenChild({
  ///     required this.local,
  ///     required super.some,
  ///     required super.something, // <-- This one
  ///   });
  /// }
  ///
  /// class GenIntermediate<T, L> extends GenParent<T, L> {
  ///   const GenIntermediate({required super.some, required super.something});
  /// }
  ///
  /// class GenParent<T, L> {
  ///   final String some;
  ///   final T? something; // <-- resolves to type 'T?' and not 'DataStuff?'
  ///
  ///   const GenParent({
  ///     required this.some,
  ///     required this.something, // <-- This one
  ///   });
  /// }
  ///
  /// ```
  ///
  /// In such a case, we allow the internal overwrite because we most probably don't want 'T?'
  /// but the used Datatype
  @internal
  ResolvedType overwriteType(DartType type) {
    assert(
      this.type is TypeParameterType,
      "The override is only expected to be called when the resolved type is a TypeParameterType (generics like T, K, ...)",
    );

    return ResolvedType(
      library: library,
      type: type,
      typeAnnotation: typeAnnotation,
      prefixReference: prefixReference,
      importDirective: importDirective,
      typeInformation: typeInformation,
    );
  }

  ResolvedType get extensionTypeErasure => ResolvedType(
        library: library,
        type: type.extensionTypeErasure,
        typeAnnotation: typeAnnotation,
        prefixReference: prefixReference,
        importDirective: importDirective,
        typeInformation: typeInformation,
      );

  bool requiresDeepEquality() {
    var lib = library;
    if (type is! InterfaceType || lib == null) return false;

    // requires an element
    // var element = type.element;
    // if (element is! InterfaceElement) return false;
    // return element.allSupertypes.any((element) {
    //   return element.isDartCoreIterable || element.isDartCoreList || element.isDartCoreMap;
    // },);

    TypeProvider tp = lib.typeProvider;

    InterfaceType dynamicIterableType = tp.iterableElement.instantiate(
      typeArguments: [tp.dynamicType],
      nullabilitySuffix: NullabilitySuffix.none,
    );

    InterfaceType dynamicMapType = tp.mapElement.instantiate(
      typeArguments: [tp.dynamicType, tp.dynamicType],
      nullabilitySuffix: NullabilitySuffix.none,
    );

    DartType nonNullType = lib.typeSystem.promoteToNonNull(type);

    return lib.typeSystem.isSubtypeOf(nonNullType, dynamicIterableType) ||
        lib.typeSystem.isSubtypeOf(nonNullType, dynamicMapType);
  }
}

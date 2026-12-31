import "package:analyzer/dart/analysis/results.dart";
import "package:analyzer/dart/ast/ast.dart";
import "package:analyzer/dart/ast/visitor.dart";
import "package:analyzer/dart/element/element.dart";

import "../logger.dart";

class AnnotationParameterLookupVisitor extends RecursiveAstVisitor<void> {
  final String parameterName;
  final ExecutableElement? element;
  String? result;

  AnnotationParameterLookupVisitor({required this.parameterName, required this.element});

  void run(List<ResolvedUnitResult> resolvedUnits) {
    if (element == null || resolvedUnits.isEmpty) return;

    for (var declaration in resolvedUnits) {
      declaration.unit.accept(this);

      if (result != null) break;
    }
  }

  @override
  void visitFieldFormalParameter(FieldFormalParameter node) {
    if (result != null) return;

    _evaluateNode(node);

    super.visitFieldFormalParameter(node);
  }

  @override
  void visitFieldDeclaration(FieldDeclaration node) {
    if (result != null) return;

    _evaluateNode(node);

    return super.visitFieldDeclaration(node);
  }

  void _evaluateNode(AnnotatedNode node) {
    for (var meta in node.metadata) {
      var arguments = meta.arguments?.arguments ?? const <Argument>[];

      for (var arg in arguments) {
        if (arg is NamedArgument && arg.name.lexeme == parameterName) {
          Expression expr = arg.argumentExpression;

          Element? referred = _getElementFromExpression(expr);

          if (referred == null) {
            unrecognizedExpression(expr, node);
          } else if (referred is ExecutableElement && referred == element) {
            result = expr.toSource();
          }
        }
      }
    }
  }
}

Element? _getElementFromExpression(Expression expression) {
  Element? element;

  switch (expression) {
    case PrefixedIdentifier():
      element = expression.element;
    case SimpleIdentifier():
      element = expression.element;
    // case Identifier():
    //   element = expression.element;
    case PropertyAccess():
      element = expression.propertyName.element;
    case FunctionReference():
      element = _getElementFromExpression(expression.function);
    case MethodReferenceExpression():
      element = expression.element;
    case ConstructorReference():
      element = expression.constructorName.element;
  }

  return element;
}

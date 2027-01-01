import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

/// Syntax-only inspection. Browser compilation remains the type check.
///
/// Fragments (statement lists rather than whole libraries) produce analyzer
/// diagnostics when parsed at top level; [parseDemoResult] keeps those
/// diagnostics so callers can locate valid top-level declarations alongside
/// them.
ParseStringResult parseDemoResult(String source, String path) =>
    parseString(content: source, path: path, throwIfDiagnostics: false);

CompilationUnit parseDemo(String source, String path) => parseDemoResult(source, path).unit;

extension DemoDeclarations on CompilationUnit {
  ClassDeclaration? classNamed(String name) =>
      declarations.whereType<ClassDeclaration>().where((node) => node.namePart.typeName.lexeme == name).firstOrNull;

  FunctionDeclaration? functionNamed(String name) => declarations
      .whereType<FunctionDeclaration>()
      .where((node) => node.name.lexeme == name && !node.isGetter && !node.isSetter)
      .firstOrNull;

  Iterable<String> get sourceUris sync* {
    for (final directive in directives.whereType<UriBasedDirective>()) {
      if (directive.uri.stringValue case final String uri) yield uri;
      if (directive is NamespaceDirective) {
        for (final configuration in directive.configurations) {
          if (configuration.uri.stringValue case final String uri) yield uri;
        }
      }
    }
  }
}

extension DemoClass on ClassDeclaration {
  bool get isModel =>
      extendsClause?.superclass.name.lexeme == 'Model' ||
      (implementsClause?.interfaces.any((type) => type.name.lexeme == 'Model') ?? false);

  bool canCreate(String? factory) {
    final constructors = body.members.whereType<ConstructorDeclaration>();
    if (factory == null && constructors.isEmpty) return true;
    if (factory != null && factory.startsWith('_')) return false;
    for (final ctor in constructors) {
      if (ctor.name?.lexeme == factory) {
        return !ctor.parameters.parameters.any((parameter) => parameter.isRequired);
      }
    }
    return body.members.whereType<MethodDeclaration>().any(
      (method) =>
          method.isStatic &&
          method.name.lexeme == factory &&
          method.parameters?.parameters.every((parameter) => !parameter.isRequired) == true,
    );
  }
}

/// Collect calls from actual expressions, including interpolated expressions.
/// Unresolved Dart parses implicit constructors as method calls.
class SnippetCalls extends RecursiveAstVisitor<void> {
  final calls = <String>{};
  final names = <String>{};
  final runs = <Expression?>[];
  bool notifies = false;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    names.add(node.name);
    super.visitSimpleIdentifier(node);
  }

  @override
  void visitNamedType(NamedType node) {
    names.add(node.name.lexeme);
    super.visitNamedType(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    calls.add(name);
    final target = node.realTarget?.toSource();
    if (name == 'runProgram' || name == 'runApp') {
      runs.add(node.argumentList.arguments.firstOrNull);
    }
    if (target == 'console' && name == 'notify') notifies = true;
    super.visitMethodInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    calls.add(node.constructorName.type.name.lexeme);
    super.visitInstanceCreationExpression(node);
  }

  bool get usesPrompts => calls.any(
    const {
      'ask',
      'confirm',
      'choice',
      'secret',
      'number',
      'selectChoice',
      'multiSelectChoice',
      'search',
      'multiSearch',
      'dataTable',
      'suggest',
    }.contains,
  );
}

({String name, String? factory, bool hasArguments})? modelCall(Expression? expression) {
  if (expression is InstanceCreationExpression) {
    final constructor = expression.constructorName;
    return (
      name: constructor.type.name.lexeme,
      factory: constructor.name?.name,
      hasArguments: expression.argumentList.arguments.isNotEmpty,
    );
  }
  if (expression is MethodInvocation) {
    final target = expression.target;
    if (target != null && target is! SimpleIdentifier) return null;
    return (
      name: target?.toSource() ?? expression.methodName.name,
      factory: target == null ? null : expression.methodName.name,
      hasArguments: expression.argumentList.arguments.isNotEmpty,
    );
  }
  return null;
}

/// Return the argument list for a supported top-level main.
String? mainArguments(FunctionDeclaration declaration) {
  final parameters = declaration.functionExpression.parameters!.parameters;
  if (parameters.isEmpty) return '()';
  if (parameters.length != 1 || !parameters.single.isPositional) return null;
  final parameter = parameters.single;
  if (parameter is SimpleFormalParameter && parameter.type?.toSource() == 'List<String>') {
    return '(<String>[])';
  }
  return null;
}

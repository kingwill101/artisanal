import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

/// Inspect declarations without executing the example.
CompilationUnit parseDemo(String source, String path) =>
    parseString(content: source, path: path, throwIfDiagnostics: false).unit;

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

/// Return the argument list for a supported top-level main.
String? mainArguments(FunctionDeclaration declaration) {
  final parameters = declaration.functionExpression.parameters!.parameters;
  if (parameters.isEmpty) return '()';
  if (parameters.length != 1 || !parameters.single.isPositional) return null;
  final parameter = parameters.single;
  if (parameter.type?.toSource() == 'List<String>') {
    return '(<String>[])';
  }
  return null;
}

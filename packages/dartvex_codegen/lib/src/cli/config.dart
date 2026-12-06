import 'package:path/path.dart' as path;

/// Immutable configuration for the `dartvex_codegen generate` command.
class GenerateConfig {
  /// Creates a code generation configuration.
  const GenerateConfig({
    required this.outputDirectory,
    required this.clientImport,
    required this.dryRun,
    required this.verbose,
    required this.watch,
    this.discriminator = 'kind',
    this.flutterWidgets = false,
    this.riverpod = false,
    this.riverpodMutations = false,
    this.projectDirectory,
    this.specFile,
  });

  /// The Convex project directory used when shelling out to `convex function-spec`.
  final String? projectDirectory;

  /// A pre-generated function spec file to read instead of invoking the CLI.
  final String? specFile;

  /// The output directory for generated bindings.
  final String outputDirectory;

  /// The import path used for the generated runtime client dependency.
  final String clientImport;

  /// Whether generation should print files instead of writing them.
  final bool dryRun;

  /// Whether verbose process output should be forwarded to the console.
  final bool verbose;

  /// Whether the generator should watch for source changes and rerun automatically.
  final bool watch;

  /// Object-union field used to select generated sealed subclasses.
  final String discriminator;

  /// Whether to emit typed Flutter query and mutation widgets.
  final bool flutterWidgets;

  /// Whether to emit Riverpod providers for live and paginated queries.
  final bool riverpod;

  /// Whether to emit bindings for Riverpod's experimental mutations.
  final bool riverpodMutations;

  /// Returns a copy with filesystem paths normalized to absolute paths.
  GenerateConfig normalize() {
    return GenerateConfig(
      projectDirectory:
          projectDirectory == null
              ? null
              : path.normalize(path.absolute(projectDirectory!)),
      specFile:
          specFile == null ? null : path.normalize(path.absolute(specFile!)),
      outputDirectory: path.normalize(path.absolute(outputDirectory)),
      clientImport: clientImport,
      dryRun: dryRun,
      verbose: verbose,
      watch: watch,
      discriminator: discriminator,
      flutterWidgets: flutterWidgets,
      riverpod: riverpod,
      riverpodMutations: riverpodMutations,
    );
  }

  /// Validates that the configuration contains a single spec source and output path.
  void validate() {
    if ((projectDirectory == null) == (specFile == null)) {
      throw ArgumentError(
        'Exactly one of --project or --spec-file must be provided.',
      );
    }
    if (outputDirectory.trim().isEmpty) {
      throw ArgumentError('--output is required.');
    }
    if (discriminator.trim().isEmpty) {
      throw ArgumentError('--discriminator cannot be empty.');
    }
  }
}

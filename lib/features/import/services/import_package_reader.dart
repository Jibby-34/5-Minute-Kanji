import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../models/import_result.dart';

/// Bytes of a package the learner picked. Dropped after the import is parsed.
class PickedImportPackage {
  const PickedImportPackage({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

/// Opens the platform file picker for an Anki package. Tests supply their own.
abstract class ImportPackageReader {
  const ImportPackageReader();

  Future<PickedImportPackage?> pickAnkiPackage();
}

class FilePickerAnkiPackageReader extends ImportPackageReader {
  const FilePickerAnkiPackageReader();

  @override
  Future<PickedImportPackage?> pickAnkiPackage() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['apkg', 'colpkg'],
    );
    if (file == null) return null;
    try {
      final bytes = await file.readAsBytes();
      return PickedImportPackage(name: file.name, bytes: bytes);
    } catch (_) {
      throw const ImportException("Couldn't read that file.");
    }
  }
}

bool isAnkiPackageName(String name) {
  final lower = name.toLowerCase();
  return lower.endsWith('.apkg') || lower.endsWith('.colpkg');
}

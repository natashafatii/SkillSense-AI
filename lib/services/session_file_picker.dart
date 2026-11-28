import 'package:file_picker/file_picker.dart';
import 'session_scope.dart';

/// Ignore an interrupted picker result after sign-out/account replacement.
/// Android's document picker grants access only to the selected document.
Future<FilePickerResult?> pickSessionFiles({
  required List<String> allowedExtensions,
  bool withData = true,
  Future<FilePickerResult?> Function()? pick,
}) async {
  final generation = SessionScope.generation;
  final result =
      await (pick ??
          () => FilePicker.platform.pickFiles(
            type: FileType.custom,
            allowedExtensions: allowedExtensions,
            withData: withData,
            allowMultiple: false,
          ))();
  return generation == SessionScope.generation ? result : null;
}

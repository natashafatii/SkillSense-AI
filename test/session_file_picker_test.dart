import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/services/session_file_picker.dart';
import 'package:skillsense_ai/services/session_scope.dart';

void main() {
  test('account replacement discards an in-flight document result', () async {
    final pending = Completer<FilePickerResult?>();
    final selection = pickSessionFiles(
      allowedExtensions: ['pdf'],
      pick: () => pending.future,
    );
    SessionScope.invalidate();
    pending.complete(
      FilePickerResult([PlatformFile(name: 'synthetic.pdf', size: 4)]),
    );
    expect(await selection, isNull);
  });
  test('cancelled picker can be opened again', () async {
    expect(
      await pickSessionFiles(
        allowedExtensions: ['pdf'],
        pick: () async => null,
      ),
      isNull,
    );
    final result = FilePickerResult([
      PlatformFile(name: 'synthetic.pdf', size: 4),
    ]);
    expect(
      await pickSessionFiles(
        allowedExtensions: ['pdf'],
        pick: () async => result,
      ),
      same(result),
    );
  });
}

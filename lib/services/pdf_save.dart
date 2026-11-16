// Ekspor penuh (markdown → PDF) sederhana, tanpa melanggar pustaka syncfusion.
library;

export 'pdf_save_native.dart' if (dart.library.html) 'pdf_save_web.dart';

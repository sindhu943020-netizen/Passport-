import 'dart:typed_data';
import 'package:gal/gal.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

class ExportService {
  /// Direct 1-tap save to Android Gallery (PassportPro album)
  static Future<void> saveToGallery(Uint8List bytes, {required String name}) async {
    final hasPerm = await Gal.hasPermission(toAlbum: true);
    if (!hasPerm) {
      final granted = await Gal.requestPermission(toAlbum: true);
      if (!granted) {
        throw Exception('Gallery permission allow karein photo save karne ke liye.');
      }
    }
    await Gal.putImageBytes(bytes, name: name, album: 'PassportPro');
  }

  /// Direct 1-tap A4 Print via Android PrintManager (supports USB OTG & Wi-Fi printers)
  static Future<void> printA4Sheet(Uint8List a4PngBytes) async {
    final doc = pw.Document();
    final sheetImg = pw.MemoryImage(a4PngBytes);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.zero,
        build: (pw.Context context) {
          return pw.FullPage(
            ignoreMargins: true,
            child: pw.Image(sheetImg, fit: pw.BoxFit.contain),
          );
        },
      ),
    );

    await Printing.layoutPdf(
      name: 'PassportPro_KE_A4_300DPI.pdf',
      format: PdfPageFormat.a4,
      onLayout: (PdfPageFormat format) async => doc.save(),
    );
  }
}

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart' as ml_face;
import 'package:google_mlkit_subject_segmentation/google_mlkit_subject_segmentation.dart' as ml_seg;
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

enum StudioQuality { natural, studioHd, ultraCrisp }

class PreparedCutout {
  /// Raw face-cropped RGBA cutout (826 x 1063) BEFORE color/sharpness presets
  /// so switching Natural / Studio HD / Ultra Crisp is instant!
  final Uint8List baseCutoutRgba;
  final int width;
  final int height;
  final bool faceDetected;
  final double tiltCorrectedDeg;
  final String statusNote;

  const PreparedCutout({
    required this.baseCutoutRgba,
    required this.width,
    required this.height,
    required this.faceDetected,
    required this.tiltCorrectedDeg,
    required this.statusNote,
  });
}

class PassportProcessor {
  static const int singleWidth = 826;
  static const int singleHeight = 1063;

  // Exact locked 300 DPI A4 Sheet constants (210 x 297 mm @ 300 DPI)
  static const int a4Width = 2480;
  static const int a4Height = 3508;
  static const int photosPerRow = 6;
  static const int maxPhotos = 36;
  static const int tileWidth = 370;
  static const int tileHeight = 476;
  static const int marginX = 70;
  static const int baseMarginY = 85;
  static const int gapX = 24;
  static const int gapY = 30;

  /// Full on-device pipeline:
  /// 1. Orientation bake & resize
  /// 2. ML Kit Face Detection + Auto Head-Tilt Straightening
  /// 3. ML Kit Subject Segmentation (soft confidence matte)
  /// 4. Face-centered 35:45 passport crop (826x1063)
  static Future<PreparedCutout> analyzeAndCutout(
    Uint8List rawBytes, {
    void Function(String step)? onProgress,
  }) async {
    onProgress?.call('Photo normalize ho raha hai...');
    final normalizedJpg = await compute(_normalizeInputBytes, rawBytes);
    if (normalizedJpg == null) {
      throw Exception('Photo decode nahi ho paya. Kripya valid JPG/PNG photo chunein.');
    }

    final tempDir = await getTemporaryDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    var workFile = File('${tempDir.path}/passport_work_$ts.jpg');
    await workFile.writeAsBytes(normalizedJpg, flush: true);

    ml_face.FaceDetector? faceDetector;
    ml_seg.SubjectSegmenter? segmenter;

    try {
      onProgress?.call('Face analyse ho raha hai...');
      faceDetector = ml_face.FaceDetector(
        options: ml_face.FaceDetectorOptions(
          performanceMode: ml_face.FaceDetectorMode.accurate,
          enableLandmarks: true,
          minFaceSize: 0.12,
        ),
      );

      var faces = await faceDetector.processImage(
        ml_face.InputImage.fromFilePath(workFile.path),
      );

      bool faceDetected = faces.isNotEmpty;
      double tiltCorrected = 0.0;
      Rect? faceRect;

      if (faceDetected) {
        faces.sort((a, b) {
          final areaA = a.boundingBox.width * a.boundingBox.height;
          final areaB = b.boundingBox.width * b.boundingBox.height;
          return areaB.compareTo(areaA);
        });
        final primaryFace = faces.first;
        final rotZ = primaryFace.headEulerAngleZ ?? 0.0;

        // Auto-level slight head tilt like a pro studio
        if (rotZ.abs() >= 1.2 && rotZ.abs() <= 16.0) {
          onProgress?.call('Face angle straight ho raha hai...');
          tiltCorrected = rotZ;
          final rotatedJpg = await compute(
            _rotateJpgBytes,
            _RotateArgs(normalizedJpg, -rotZ),
          );
          if (rotatedJpg != null) {
            workFile = File('${tempDir.path}/passport_rot_$ts.jpg');
            await workFile.writeAsBytes(rotatedJpg, flush: true);
            final reFaces = await faceDetector.processImage(
              ml_face.InputImage.fromFilePath(workFile.path),
            );
            if (reFaces.isNotEmpty) {
              reFaces.sort((a, b) =>
                  (b.boundingBox.width * b.boundingBox.height)
                      .compareTo(a.boundingBox.width * a.boundingBox.height));
              faceRect = reFaces.first.boundingBox;
            } else {
              faceRect = primaryFace.boundingBox;
            }
          } else {
            faceRect = primaryFace.boundingBox;
          }
        } else {
          faceRect = primaryFace.boundingBox;
        }
      }

      onProgress?.call('Background cleanly remove ho raha hai...');
      segmenter = ml_seg.SubjectSegmenter(
        options: ml_seg.SubjectSegmenterOptions(
          enableForegroundBitmap: false,
          enableForegroundConfidenceMask: true,
          enableMultipleSubjects: ml_seg.SubjectResultOptions(
            enableConfidenceMask: false,
            enableSubjectBitmap: false,
          ),
        ),
      );

      final segResult = await segmenter.processImage(
        ml_seg.InputImage.fromFilePath(workFile.path),
      );
      final mask = segResult.foregroundConfidenceMask;

      onProgress?.call('Studio HD quality enhance ho raha hai...');
      final workBytes = await workFile.readAsBytes();
      final cutoutRgba = await compute(
        _buildCroppedCutoutIsolate,
        _CutoutArgs(
          jpgBytes: workBytes,
          confidenceMask: mask,
          faceLeft: faceRect?.left,
          faceTop: faceRect?.top,
          faceRight: faceRect?.right,
          faceBottom: faceRect?.bottom,
        ),
      );

      final note = faceDetected
          ? (tiltCorrected.abs() >= 1.2
              ? 'Face Verified • Auto-Straightened (${tiltCorrected.toStringAsFixed(1)}°)'
              : 'Face Verified • Studio Aligned')
          : 'Smart Center Crop • Subject Cutout Ready';

      return PreparedCutout(
        baseCutoutRgba: cutoutRgba,
        width: singleWidth,
        height: singleHeight,
        faceDetected: faceDetected,
        tiltCorrectedDeg: tiltCorrected,
        statusNote: note,
      );
    } finally {
      await faceDetector?.close();
      await segmenter?.close();
      // Best-effort temp cleanup
      try {
        if (await workFile.exists()) await workFile.delete();
      } catch (_) {}
    }
  }

  /// Renders the final single 35x45 studio passport PNG with selected BG color,
  /// Studio Quality enhancement preset, and optional Medium Black Border.
  static Future<Uint8List> renderSinglePassport({
    required PreparedCutout cutout,
    required Color bgColor,
    required StudioQuality quality,
    required bool addBorder,
  }) {
    return compute(
      _renderSingleIsolate,
      _RenderSingleArgs(
        rgba: cutout.baseCutoutRgba,
        width: cutout.width,
        height: cutout.height,
        bgR: (bgColor.r * 255).round(),
        bgG: (bgColor.g * 255).round(),
        bgB: (bgColor.b * 255).round(),
        qualityIndex: quality.index,
        addBorder: addBorder,
      ),
    );
  }

  /// Renders exact 300 DPI A4 Sheet (2480 x 3508 px, 6 per line, max 36, Up/Down line position)
  static Future<Uint8List> renderA4Sheet({
    required Uint8List singlePassportPng,
    required int quantity,
    required double linePosition, // 0.0 (Top) -> 1.0 (Bottom)
  }) {
    return compute(
      _renderA4Isolate,
      _RenderA4Args(
        singlePng: singlePassportPng,
        quantity: quantity.clamp(1, maxPhotos),
        linePosition: linePosition.clamp(0.0, 1.0),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Isolate Data Classes & Pure Dart High-Speed Image Processing Kernels
// ---------------------------------------------------------------------------

class _RotateArgs {
  final Uint8List jpgBytes;
  final double angleDeg;
  const _RotateArgs(this.jpgBytes, this.angleDeg);
}

class _CutoutArgs {
  final Uint8List jpgBytes;
  final List<double>? confidenceMask;
  final double? faceLeft;
  final double? faceTop;
  final double? faceRight;
  final double? faceBottom;

  const _CutoutArgs({
    required this.jpgBytes,
    required this.confidenceMask,
    this.faceLeft,
    this.faceTop,
    this.faceRight,
    this.faceBottom,
  });
}

class _RenderSingleArgs {
  final Uint8List rgba;
  final int width;
  final int height;
  final int bgR;
  final int bgG;
  final int bgB;
  final int qualityIndex;
  final bool addBorder;

  const _RenderSingleArgs({
    required this.rgba,
    required this.width,
    required this.height,
    required this.bgR,
    required this.bgG,
    required this.bgB,
    required this.qualityIndex,
    required this.addBorder,
  });
}

class _RenderA4Args {
  final Uint8List singlePng;
  final int quantity;
  final double linePosition;

  const _RenderA4Args({
    required this.singlePng,
    required this.quantity,
    required this.linePosition,
  });
}

Uint8List? _normalizeInputBytes(Uint8List rawBytes) {
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) return null;
  var fixed = img.bakeOrientation(decoded);

  // Keep plenty of facial detail (up to 1600px max side) while avoiding 48MP OOM
  const maxDim = 1600;
  if (fixed.width > maxDim || fixed.height > maxDim) {
    if (fixed.width >= fixed.height) {
      fixed = img.copyResize(fixed, width: maxDim, interpolation: img.Interpolation.cubic);
    } else {
      fixed = img.copyResize(fixed, height: maxDim, interpolation: img.Interpolation.cubic);
    }
  }
  return Uint8List.fromList(img.encodeJpg(fixed, quality: 96));
}

Uint8List? _rotateJpgBytes(_RotateArgs args) {
  final decoded = img.decodeImage(args.jpgBytes);
  if (decoded == null) return null;
  final rotated = img.copyRotate(
    decoded,
    angle: args.angleDeg,
    interpolation: img.Interpolation.cubic,
  );
  return Uint8List.fromList(img.encodeJpg(rotated, quality: 96));
}

Uint8List _buildCroppedCutoutIsolate(_CutoutArgs args) {
  final src = img.decodeImage(args.jpgBytes)!;
  final w = src.width;
  final h = src.height;

  // Build RGBA image combining source RGB + refined ML Kit soft-matte alpha
  final rgbaImg = img.Image(width: w, height: h, numChannels: 4);
  final mask = args.confidenceMask;
  final hasMask = mask != null && mask.length == w * h;

  for (int y = 0; y < h; y++) {
    final rowOff = y * w;
    for (int x = 0; x < w; x++) {
      final p = src.getPixel(x, y);
      int a = 255;
      if (hasMask) {
        final rawM = mask[rowOff + x];
        // Smooth studio matte curve: eliminates stray background fuzz & preserves soft hair
        final norm = ((rawM - 0.16) / (0.82 - 0.16)).clamp(0.0, 1.0);
        // Smoothstep for natural anti-aliased edge
        final smooth = norm * norm * (3.0 - 2.0 * norm);
        a = (smooth * 255.0).round().clamp(0, 255);
      }
      rgbaImg.setPixelRgba(x, y, p.r.toInt(), p.g.toInt(), p.b.toInt(), a);
    }
  }

  // Compute mathematically accurate 35:45 Passport Crop centered on detected face
  const targetRatio = 35.0 / 45.0;
  double cropW;
  double cropH;
  double cropX;
  double cropY;

  if (args.faceLeft != null &&
      args.faceTop != null &&
      args.faceRight != null &&
      args.faceBottom != null) {
    final fW = (args.faceRight! - args.faceLeft!).abs();
    final fH = (args.faceBottom! - args.faceTop!).abs();
    final fCx = args.faceLeft! + fW * 0.5;

    // Standard passport framing: face height ~46% of total frame, ~20% headroom above forehead
    cropH = math.max(fH / 0.46, fW / 0.38);
    cropW = cropH * targetRatio;

    // Clamp to image dimensions while maintaining exact 35:45 ratio
    if (cropW > w) {
      cropW = w.toDouble();
      cropH = cropW / targetRatio;
    }
    if (cropH > h) {
      cropH = h.toDouble();
      cropW = cropH * targetRatio;
    }

    cropX = fCx - cropW * 0.5;
    cropY = args.faceTop! - cropH * 0.21;

    cropX = cropX.clamp(0.0, math.max(0.0, w - cropW));
    cropY = cropY.clamp(0.0, math.max(0.0, h - cropH));
  } else {
    // Fallback smart portrait upper-center crop
    if (w / h > targetRatio) {
      cropH = h.toDouble();
      cropW = cropH * targetRatio;
    } else {
      cropW = w.toDouble();
      cropH = cropW / targetRatio;
    }
    cropX = (w - cropW) * 0.5;
    cropY = (h - cropH) * 0.15;
  }

  final cropped = img.copyCrop(
    rgbaImg,
    x: cropX.round().clamp(0, w - 1),
    y: cropY.round().clamp(0, h - 1),
    width: cropW.round().clamp(1, w),
    height: cropH.round().clamp(1, h),
  );

  final resized = img.copyResize(
    cropped,
    width: PassportProcessor.singleWidth,
    height: PassportProcessor.singleHeight,
    interpolation: img.Interpolation.cubic,
  );

  // Pack flat RGBA bytes (w * h * 4) for ultra-fast re-rendering on UI tweaks
  final out = Uint8List(resized.width * resized.height * 4);
  int idx = 0;
  for (int y = 0; y < resized.height; y++) {
    for (int x = 0; x < resized.width; x++) {
      final p = resized.getPixel(x, y);
      out[idx++] = p.r.toInt();
      out[idx++] = p.g.toInt();
      out[idx++] = p.b.toInt();
      out[idx++] = p.a.toInt();
    }
  }
  return out;
}

Uint8List _renderSingleIsolate(_RenderSingleArgs args) {
  final w = args.width;
  final h = args.height;
  final total = w * h;
  final src = args.rgba;

  // Step 1: Analyze foreground-only luminance & RGB averages for Studio Auto-Exposure & WB
  double sumR = 0, sumG = 0, sumB = 0, sumLum = 0;
  int fgCount = 0;
  for (int i = 0; i < total; i++) {
    final o = i * 4;
    if (src[o + 3] > 200) {
      final r = src[o].toDouble();
      final g = src[o + 1].toDouble();
      final b = src[o + 2].toDouble();
      sumR += r;
      sumG += g;
      sumB += b;
      sumLum += 0.299 * r + 0.587 * g + 0.114 * b;
      fgCount++;
    }
  }

  final avgR = fgCount > 0 ? sumR / fgCount : 128.0;
  final avgG = fgCount > 0 ? sumG / fgCount : 128.0;
  final avgB = fgCount > 0 ? sumB / fgCount : 128.0;
  final avgGray = (avgR + avgG + avgB) / 3.0;
  final avgLum = fgCount > 0 ? sumLum / fgCount : 128.0;

  // Quality preset strengths: 0 = Natural, 1 = Studio HD, 2 = Ultra Crisp
  final double wbStrength = args.qualityIndex == 0 ? 0.22 : (args.qualityIndex == 1 ? 0.42 : 0.52);
  final double contrastBoost = args.qualityIndex == 0 ? 1.04 : (args.qualityIndex == 1 ? 1.10 : 1.16);
  final double satBoost = args.qualityIndex == 0 ? 1.02 : (args.qualityIndex == 1 ? 1.07 : 1.11);
  final double usmAmount = args.qualityIndex == 0 ? 0.35 : (args.qualityIndex == 1 ? 0.78 : 1.18);

  // Gentle white-balance gains (clamped so natural skin tone is never shifted weirdly)
  final gainR = (1.0 + wbStrength * ((avgGray / math.max(avgR, 1.0)) - 1.0)).clamp(0.88, 1.14);
  final gainG = (1.0 + wbStrength * ((avgGray / math.max(avgG, 1.0)) - 1.0)).clamp(0.90, 1.10);
  final gainB = (1.0 + wbStrength * ((avgGray / math.max(avgB, 1.0)) - 1.0)).clamp(0.88, 1.15);

  // Studio softbox exposure lift for dim mobile photos
  final double targetLum = args.qualityIndex == 0 ? 132.0 : 142.0;
  double gamma = 1.0;
  if (avgLum < targetLum) {
    gamma = (math.log(targetLum / 255.0) / math.log(math.max(avgLum, 35.0) / 255.0))
        .clamp(0.68, 1.0);
  } else if (avgLum > 185.0) {
    gamma = 1.08;
  }

  // Precompute gamma + gentle S-curve LUT (0..255) for blazing speed
  final lut = List<double>.filled(256, 0.0);
  for (int v = 0; v < 256; v++) {
    double n = math.pow(v / 255.0, gamma).toDouble();
    // Subtle studio S-curve contrast around midpoint 0.5
    n = ((n - 0.5) * contrastBoost + 0.5).clamp(0.0, 1.0);
    lut[v] = n * 255.0;
  }

  // Step 2: Apply WB + Studio Exposure + Saturation to foreground buffer
  final fgR = Float32List(total);
  final fgG = Float32List(total);
  final fgB = Float32List(total);

  for (int i = 0; i < total; i++) {
    final o = i * 4;
    double r = lut[(src[o] * gainR).round().clamp(0, 255)];
    double g = lut[(src[o + 1] * gainG).round().clamp(0, 255)];
    double b = lut[(src[o + 2] * gainB).round().clamp(0, 255)];

    final lum = 0.299 * r + 0.587 * g + 0.114 * b;
    fgR[i] = (lum + (r - lum) * satBoost).clamp(0.0, 255.0);
    fgG[i] = (lum + (g - lum) * satBoost).clamp(0.0, 255.0);
    fgB[i] = (lum + (b - lum) * satBoost).clamp(0.0, 255.0);
  }

  // Step 3: Fast separable 3x3 Gaussian blur for Unsharp Mask (USM) + micro-noise gate
  final blurR = _boxBlur3x3(fgR, w, h);
  final blurG = _boxBlur3x3(fgG, w, h);
  final blurB = _boxBlur3x3(fgB, w, h);

  // Step 4: Composite sharp studio foreground cleanly onto solid background color
  final outImg = img.Image(width: w, height: h);
  final bgR = args.bgR.toDouble();
  final bgG = args.bgG.toDouble();
  final bgB = args.bgB.toDouble();

  for (int y = 0; y < h; y++) {
    final row = y * w;
    for (int x = 0; x < w; x++) {
      final i = row + x;
      final a = src[i * 4 + 3] / 255.0;

      if (a <= 0.004) {
        outImg.setPixelRgb(x, y, args.bgR, args.bgG, args.bgB);
        continue;
      }

      // Edge-preserving USM: ignore tiny sensor grain (< 4.5), sharpen real eyes/hair/edges
      final dR = fgR[i] - blurR[i];
      final dG = fgG[i] - blurG[i];
      final dB = fgB[i] - blurB[i];
      final diffMag = (dR.abs() + dG.abs() + dB.abs()) / 3.0;

      double sR, sG, sB;
      if (diffMag < 4.5) {
        // Gentle skin grain smoothing on flat noise regions
        sR = fgR[i] * 0.65 + blurR[i] * 0.35;
        sG = fgG[i] * 0.65 + blurG[i] * 0.35;
        sB = fgB[i] * 0.65 + blurB[i] * 0.35;
      } else {
        // Crisp DSLR-like micro-sharpening on eyes, eyelashes, hair, collar
        sR = (fgR[i] + dR * usmAmount).clamp(0.0, 255.0);
        sG = (fgG[i] + dG * usmAmount).clamp(0.0, 255.0);
        sB = (fgB[i] + dB * usmAmount).clamp(0.0, 255.0);
      }

      // Subtle edge de-fringe on semi-transparent hair pixels to avoid light halo on blue BG
      final invA = 1.0 - a;
      final finalR = (sR * a + bgR * invA).round().clamp(0, 255);
      final finalG = (sG * a + bgG * invA).round().clamp(0, 255);
      final finalB = (sB * a + bgB * invA).round().clamp(0, 255);

      outImg.setPixelRgb(x, y, finalR, finalG, finalB);
    }
  }

  // Step 5: Optional crisp Medium Black Border (10px on 826x1063px studio photo)
  if (args.addBorder) {
    const borderPx = 10;
    final black = img.ColorRgb8(12, 12, 16);
    for (int t = 0; t < borderPx; t++) {
      img.drawRect(
        outImg,
        x1: t,
        y1: t,
        x2: w - 1 - t,
        y2: h - 1 - t,
        color: black,
      );
    }
  }

  return Uint8List.fromList(img.encodePng(outImg));
}

Float32List _boxBlur3x3(Float32List src, int w, int h) {
  final tmp = Float32List(w * h);
  final dst = Float32List(w * h);

  // Horizontal pass [1, 2, 1] / 4
  for (int y = 0; y < h; y++) {
    final row = y * w;
    tmp[row] = src[row];
    for (int x = 1; x < w - 1; x++) {
      tmp[row + x] = (src[row + x - 1] + 2.0 * src[row + x] + src[row + x + 1]) * 0.25;
    }
    tmp[row + w - 1] = src[row + w - 1];
  }

  // Vertical pass [1, 2, 1] / 4
  for (int x = 0; x < w; x++) {
    dst[x] = tmp[x];
    dst[(h - 1) * w + x] = tmp[(h - 1) * w + x];
  }
  for (int y = 1; y < h - 1; y++) {
    final r0 = (y - 1) * w;
    final r1 = y * w;
    final r2 = (y + 1) * w;
    for (int x = 0; x < w; x++) {
      dst[r1 + x] = (tmp[r0 + x] + 2.0 * tmp[r1 + x] + tmp[r2 + x]) * 0.25;
    }
  }
  return dst;
}

Uint8List _renderA4Isolate(_RenderA4Args args) {
  final sheet = img.Image(
    width: PassportProcessor.a4Width,
    height: PassportProcessor.a4Height,
  );
  img.fill(sheet, color: img.ColorRgb8(255, 255, 255));

  final single = img.decodeImage(args.singlePng);
  if (single == null) return Uint8List.fromList(img.encodePng(sheet));

  final tile = img.copyResize(
    single,
    width: PassportProcessor.tileWidth,
    height: PassportProcessor.tileHeight,
    interpolation: img.Interpolation.cubic,
  );

  final qty = args.quantity;
  final rows = (qty / PassportProcessor.photosPerRow).ceil();
  final blockH = rows * PassportProcessor.tileHeight +
      (rows - 1) * PassportProcessor.gapY;
  final maxTravelY = math.max(
    0,
    PassportProcessor.a4Height - 2 * PassportProcessor.baseMarginY - blockH,
  );
  final startY =
      PassportProcessor.baseMarginY + (maxTravelY * args.linePosition).round();

  for (int i = 0; i < qty; i++) {
    final row = i ~/ PassportProcessor.photosPerRow;
    final col = i % PassportProcessor.photosPerRow;
    final dx = PassportProcessor.marginX +
        col * (PassportProcessor.tileWidth + PassportProcessor.gapX);
    final dy =
        startY + row * (PassportProcessor.tileHeight + PassportProcessor.gapY);

    img.compositeImage(sheet, tile, dstX: dx, dstY: dy);
  }

  return Uint8List.fromList(img.encodePng(sheet));
}

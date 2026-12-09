import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import '../services/export_service.dart';
import '../services/passport_processor.dart';
import '../theme/app_theme.dart';

class StudioScreen extends StatefulWidget {
  const StudioScreen({super.key});

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  final ImagePicker _picker = ImagePicker();

  PreparedCutout? _cutout;
  Uint8List? _singlePassportPng;

  Color _selectedBg = AppColors.passportBlue;
  StudioQuality _quality = StudioQuality.studioHd;
  bool _addBorder = true;

  int _quantity = 6;
  double _linePosition = 0.0; // 0.0 = Top, 1.0 = Bottom

  bool _isProcessing = false;
  bool _isExporting = false;
  String _progressText = '';
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _recoverLostPickerData();
  }

  /// Prevents silent photo loss if Android kills & recreates the Activity while Photo Picker is open
  Future<void> _recoverLostPickerData() async {
    try {
      final response = await _picker.retrieveLostData();
      if (response.isEmpty || response.file == null) return;
      final bytes = await response.file!.readAsBytes();
      if (bytes.isNotEmpty && mounted) {
        await _processRawBytes(bytes);
      }
    } catch (_) {
      // Ignore if no lost data exists
    }
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (_isProcessing) return;
    setState(() {
      _errorMessage = null;
    });

    try {
      final XFile? picked = await _picker.pickImage(
        source: source,
        requestFullMetadata: false,
      );
      if (picked == null) return; // User cancelled

      // Always read bytes directly from XFile (100% reliable on Android 13+ Photo Picker URIs)
      final Uint8List rawBytes = await picked.readAsBytes();
      if (rawBytes.isEmpty) {
        throw Exception('Selected photo khali ya unreadable hai. Koi aur photo chunein.');
      }

      await _processRawBytes(rawBytes);
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      setState(() {
        _isProcessing = false;
        _errorMessage = msg;
      });
      _showToast(msg, isError: true);
    }
  }

  Future<void> _processRawBytes(Uint8List rawBytes) async {
    setState(() {
      _isProcessing = true;
      _errorMessage = null;
      _progressText = 'Photo load ho raha hai...';
    });

    try {
      final cutout = await PassportProcessor.analyzeAndCutout(
        rawBytes,
        onProgress: (step) {
          if (mounted) setState(() => _progressText = step);
        },
      );

      final singlePng = await PassportProcessor.renderSinglePassport(
        cutout: cutout,
        bgColor: _selectedBg,
        quality: _quality,
        addBorder: _addBorder,
      );

      if (!mounted) return;
      setState(() {
        _cutout = cutout;
        _singlePassportPng = singlePng;
        _isProcessing = false;
        _progressText = '';
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      setState(() {
        _isProcessing = false;
        _progressText = '';
        _errorMessage = msg;
      });
      _showToast(msg, isError: true);
    }
  }

  Future<void> _reRenderSingle() async {
    final cutout = _cutout;
    if (cutout == null) return;
    try {
      final png = await PassportProcessor.renderSinglePassport(
        cutout: cutout,
        bgColor: _selectedBg,
        quality: _quality,
        addBorder: _addBorder,
      );
      if (mounted) {
        setState(() => _singlePassportPng = png);
      }
    } catch (e) {
      _showToast('Render error: $e', isError: true);
    }
  }

  Future<void> _saveSingleToGallery() async {
    final png = _singlePassportPng;
    if (png == null || _isExporting) return;
    setState(() => _isExporting = true);
    try {
      final ts = DateTime.now().millisecondsSinceEpoch;
      await ExportService.saveToGallery(png, name: 'Passport_KE_$ts');
      _showToast('Single HD Passport Photo Gallery mein save ho gaya!');
    } catch (e) {
      _showToast(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _saveA4ToGallery() async {
    final png = _singlePassportPng;
    if (png == null || _isExporting) return;
    setState(() => _isExporting = true);
    try {
      final a4Bytes = await PassportProcessor.renderA4Sheet(
        singlePassportPng: png,
        quantity: _quantity,
        linePosition: _linePosition,
      );
      final ts = DateTime.now().millisecondsSinceEpoch;
      await ExportService.saveToGallery(a4Bytes, name: 'Passport_A4_${_quantity}x_$ts');
      _showToast('A4 Sheet ($_quantity photos • 300 DPI) Gallery mein save ho gaya!');
    } catch (e) {
      _showToast(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _printA4Direct() async {
    final png = _singlePassportPng;
    if (png == null || _isExporting) return;
    setState(() => _isExporting = true);
    try {
      final a4Bytes = await PassportProcessor.renderA4Sheet(
        singlePassportPng: png,
        quantity: _quantity,
        linePosition: _linePosition,
      );
      await ExportService.printA4Sheet(a4Bytes);
    } catch (e) {
      _showToast('Print error: ${e.toString().replaceFirst('Exception: ', '')}', isError: true);
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  void _showToast(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: GoogleFonts.spaceGrotesk(
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
        backgroundColor: isError ? AppColors.danger : AppColors.ink,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: _buildHeader()),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  if (_errorMessage != null) _buildErrorBanner(_errorMessage!),
                  if (_isProcessing)
                    _buildProcessingCard()
                  else if (_singlePassportPng == null)
                    _buildHeroUploadCard()
                  else ...[
                    _buildSinglePreviewCard(),
                    const SizedBox(height: 22),
                    _buildA4PrintStudioCard(),
                  ],
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border, width: 1.5)),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: Image.asset(
              'assets/logo.png',
              width: 40,
              height: 40,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'PassportPro',
                  style: GoogleFonts.montserrat(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: AppColors.ink,
                    height: 1.05,
                  ),
                ),
                Text(
                  'KE Studio • 35×45 mm',
                  style: GoogleFonts.spaceGrotesk(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: AppColors.lime,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AppColors.border, width: 1.4),
            ),
            child: Text(
              'OFFLINE HD',
              style: GoogleFonts.montserrat(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
                letterSpacing: 0.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(String msg) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1F2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.danger, width: 1.6),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              msg,
              style: GoogleFonts.spaceGrotesk(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroUploadCard() {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(22),
      decoration: AppTheme.editorialCard(shadowY: 8),
      child: Column(
        children: [
          Container(
            width: 84,
            height: 84,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.surface2,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: AppColors.border, width: 1.6),
            ),
            child: Image.asset('assets/logo.png', fit: BoxFit.contain),
          ),
          const SizedBox(height: 18),
          Text(
            'Studio Passport Photo\nEk Click Mein',
            textAlign: TextAlign.center,
            style: GoogleFonts.montserrat(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: AppColors.ink,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Auto Face Analysis • Solid Passport Blue BG • Studio HD Sharpness • 300 DPI A4 Print Sheet',
            textAlign: TextAlign.center,
            style: GoogleFonts.spaceGrotesk(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.muted,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 22),
          _editorialPrimaryButton(
            icon: Icons.photo_library_rounded,
            label: 'Gallery se Photo Chunein',
            color: AppColors.indigo,
            textColor: Colors.white,
            onTap: () => _pickPhoto(ImageSource.gallery),
          ),
          const SizedBox(height: 12),
          _editorialPrimaryButton(
            icon: Icons.camera_alt_rounded,
            label: 'Camera se Photo Khinchein',
            color: AppColors.surface2,
            textColor: AppColors.ink,
            onTap: () => _pickPhoto(ImageSource.camera),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              _featurePill('100% Real Face'),
              _featurePill('6 Photos / Line'),
              _featurePill('USB OTG Print'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildProcessingCard() {
    return Container(
      margin: const EdgeInsets.only(top: 24),
      padding: const EdgeInsets.symmetric(vertical: 38, horizontal: 22),
      decoration: AppTheme.editorialCard(shadowY: 7),
      child: Column(
        children: [
          const SizedBox(
            width: 48,
            height: 48,
            child: CircularProgressIndicator(
              strokeWidth: 4.5,
              color: AppColors.indigo,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Studio AI Kaam Kar Raha Hai',
            style: GoogleFonts.montserrat(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _progressText,
            textAlign: TextAlign.center,
            style: GoogleFonts.spaceGrotesk(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: AppColors.indigo,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSinglePreviewCard() {
    final cutout = _cutout!;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: AppTheme.editorialCard(shadowY: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Passport Photo Ready',
                      style: GoogleFonts.montserrat(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w900,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      cutout.statusNote,
                      style: GoogleFonts.spaceGrotesk(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.indigo,
                      ),
                    ),
                  ],
                ),
              ),
              _miniActionBtn(
                icon: Icons.photo_library_outlined,
                label: 'Change',
                onTap: () => _pickPhoto(ImageSource.gallery),
              ),
              const SizedBox(width: 6),
              _miniActionBtn(
                icon: Icons.camera_alt_outlined,
                label: 'Cam',
                onTap: () => _pickPhoto(ImageSource.camera),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Centered 35:45 Passport Preview
          Center(
            child: Container(
              width: 196,
              decoration: BoxDecoration(
                color: AppColors.surface2,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border, width: 1.6),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.ink.withValues(alpha: 0.12),
                    blurRadius: 16,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(8),
              child: AspectRatio(
                aspectRatio: 35 / 45,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.memory(
                    _singlePassportPng!,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: 18),

          // Studio Quality Presets
          Text(
            'Studio Quality Boost',
            style: GoogleFonts.montserrat(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _qualityChip('Natural', StudioQuality.natural),
              const SizedBox(width: 8),
              _qualityChip('Studio HD', StudioQuality.studioHd),
              const SizedBox(width: 8),
              _qualityChip('Ultra Crisp', StudioQuality.ultraCrisp),
            ],
          ),

          const SizedBox(height: 16),

          // Background Color Swatches (Default #006BFF Passport Blue)
          Text(
            'Background Color',
            style: GoogleFonts.montserrat(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: AppColors.bgSwatches.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, idx) {
                final sw = AppColors.bgSwatches[idx];
                final selected = sw.color.toARGB32() == _selectedBg.toARGB32();
                return GestureDetector(
                  onTap: () {
                    setState(() => _selectedBg = sw.color);
                    _reRenderSingle();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: selected ? AppColors.ink : AppColors.surface2,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: AppColors.border, width: 1.5),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: sw.color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: selected ? Colors.white : AppColors.border,
                              width: 1.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Text(
                          sw.name,
                          style: GoogleFonts.spaceGrotesk(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: selected ? Colors.white : AppColors.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          const SizedBox(height: 14),

          // Medium Black Border Toggle
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surface2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border, width: 1.4),
            ),
            child: Row(
              children: [
                const Icon(Icons.crop_square_rounded, size: 20, color: AppColors.ink),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Medium Black Border',
                    style: GoogleFonts.spaceGrotesk(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                ),
                Switch(
                  value: _addBorder,
                  activeThumbColor: Colors.white,
                  activeTrackColor: AppColors.indigo,
                  onChanged: (v) {
                    setState(() => _addBorder = v);
                    _reRenderSingle();
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          _editorialPrimaryButton(
            icon: Icons.download_rounded,
            label: _isExporting ? 'Saving...' : 'Save Single Photo (Gallery)',
            color: AppColors.ink,
            textColor: Colors.white,
            onTap: _isExporting ? null : _saveSingleToGallery,
          ),
        ],
      ),
    );
  }

  Widget _buildA4PrintStudioCard() {
    final rows = (_quantity / PassportProcessor.photosPerRow).ceil();
    final posPercent = (_linePosition * 100).round();
    final posLabel = posPercent == 0
        ? 'Top (0%)'
        : (posPercent == 100 ? 'Bottom (100%)' : '$posPercent%');

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: AppTheme.editorialCard(shadowColor: AppColors.border, shadowY: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'A4 Print Sheet (300 DPI)',
                      style: GoogleFonts.montserrat(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w900,
                        color: AppColors.ink,
                      ),
                    ),
                    Text(
                      '6 photos/line • Max 36 ek A4 page par',
                      style: GoogleFonts.spaceGrotesk(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: AppColors.lime,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border, width: 1.4),
                ),
                child: Text(
                  '$_quantity ($rows ${rows == 1 ? 'line' : 'lines'})',
                  style: GoogleFonts.montserrat(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // Quantity Stepper + Quick Presets
          Row(
            children: [
              _qtyCircleBtn(Icons.remove, _quantity > 1 ? () => setState(() => _quantity--) : null),
              Expanded(
                child: Center(
                  child: Text(
                    '$_quantity Photos',
                    style: GoogleFonts.montserrat(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: AppColors.ink,
                    ),
                  ),
                ),
              ),
              _qtyCircleBtn(
                Icons.add,
                _quantity < PassportProcessor.maxPhotos ? () => setState(() => _quantity++) : null,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [6, 12, 18, 24, 30, 36].map((preset) {
              final active = _quantity == preset;
              return Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _quantity = preset),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: active ? AppColors.indigo : AppColors.surface2,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border, width: 1.4),
                    ),
                    child: Text(
                      '$preset',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.montserrat(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: active ? Colors.white : AppColors.ink,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),

          const SizedBox(height: 16),

          // Live 60fps Interactive A4 Sheet Preview (exact 210:297 ratio)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.surface2,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border, width: 1.5),
            ),
            child: AspectRatio(
              aspectRatio: 210 / 297,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFD1D5DB), width: 1),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final pw = constraints.maxWidth;
                    final ph = constraints.maxHeight;
                    final scaleX = pw / PassportProcessor.a4Width;
                    final scaleY = ph / PassportProcessor.a4Height;

                    final tileW = PassportProcessor.tileWidth * scaleX;
                    final tileH = PassportProcessor.tileHeight * scaleY;
                    final mX = PassportProcessor.marginX * scaleX;
                    final baseMY = PassportProcessor.baseMarginY * scaleY;
                    final gX = PassportProcessor.gapX * scaleX;
                    final gY = PassportProcessor.gapY * scaleY;

                    final blockH = rows * tileH + (rows - 1) * gY;
                    final maxTravel = (ph - 2 * baseMY - blockH).clamp(0.0, ph);
                    final startY = baseMY + maxTravel * _linePosition;

                    return Stack(
                      children: List.generate(_quantity, (i) {
                        final r = i ~/ PassportProcessor.photosPerRow;
                        final c = i % PassportProcessor.photosPerRow;
                        return Positioned(
                          left: mX + c * (tileW + gX),
                          top: startY + r * (tileH + gY),
                          width: tileW,
                          height: tileH,
                          child: Image.memory(
                            _singlePassportPng!,
                            fit: BoxFit.fill,
                            gaplessPlayback: true,
                          ),
                        );
                      }),
                    );
                  },
                ),
              ),
            ),
          ),

          const SizedBox(height: 14),

          // Smooth Line Position (Up / Down) Handle Slider
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            decoration: BoxDecoration(
              color: AppColors.surface2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border, width: 1.4),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(Icons.swap_vert_rounded, size: 20, color: AppColors.indigo),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Line Position (Up / Down)',
                        style: GoogleFonts.montserrat(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    Text(
                      posLabel,
                      style: GoogleFonts.spaceGrotesk(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.indigo,
                      ),
                    ),
                  ],
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: AppColors.indigo,
                    inactiveTrackColor: const Color(0xFFD4D8F0),
                    thumbColor: AppColors.indigo,
                    overlayColor: AppColors.indigo.withValues(alpha: 0.16),
                    trackHeight: 5,
                  ),
                  child: Slider(
                    value: _linePosition,
                    min: 0.0,
                    max: 1.0,
                    onChanged: (v) => setState(() => _linePosition = v),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Dual Action Buttons: Direct Save A4 + Direct Print A4 (USB OTG / Wi-Fi)
          Row(
            children: [
              Expanded(
                child: _editorialPrimaryButton(
                  icon: Icons.save_alt_rounded,
                  label: 'Save A4',
                  color: AppColors.indigo,
                  textColor: Colors.white,
                  onTap: _isExporting ? null : _saveA4ToGallery,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _editorialPrimaryButton(
                  icon: Icons.print_rounded,
                  label: 'Print A4',
                  color: AppColors.lime,
                  textColor: AppColors.ink,
                  onTap: _isExporting ? null : _printA4Direct,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _qualityChip(String label, StudioQuality value) {
    final selected = _quality == value;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() => _quality = value);
          _reRenderSingle();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? AppColors.indigo : AppColors.surface2,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border, width: 1.5),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: GoogleFonts.montserrat(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: selected ? Colors.white : AppColors.ink,
            ),
          ),
        ),
      ),
    );
  }

  Widget _editorialPrimaryButton({
    required IconData icon,
    required String label,
    required Color color,
    required Color textColor,
    required VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: onTap == null ? 0.55 : 1.0,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border, width: 1.8),
            boxShadow: const [
              BoxShadow(
                color: AppColors.border,
                offset: Offset(0, 4),
                blurRadius: 0,
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: textColor),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.montserrat(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: textColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniActionBtn({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: AppColors.surface2,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border, width: 1.4),
        ),
        child: Row(
          children: [
            Icon(icon, size: 15, color: AppColors.ink),
            const SizedBox(width: 4),
            Text(
              label,
              style: GoogleFonts.spaceGrotesk(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _qtyCircleBtn(IconData icon, VoidCallback? onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? 0.35 : 1.0,
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: AppColors.surface2,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border, width: 1.6),
          ),
          child: Icon(icon, size: 22, color: AppColors.ink),
        ),
      ),
    );
  }

  Widget _featurePill(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.surface2,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.border, width: 1.2),
      ),
      child: Text(
        text,
        style: GoogleFonts.spaceGrotesk(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
        ),
      ),
    );
  }
}

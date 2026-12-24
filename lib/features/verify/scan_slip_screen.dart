import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/theme.dart';

/// Reads the QR printed on a slip and pops with its code.
class ScanSlipScreen extends StatefulWidget {
  const ScanSlipScreen({super.key});

  static const _prefix = 'loopair://slip/';
  static final _code = RegExp(r'^LA-[A-Z2-9]{4}-[A-Z2-9]{4}$');

  static String? parse(String raw) {
    if (!raw.startsWith(_prefix)) return null;
    final c = raw.substring(_prefix.length).toUpperCase();
    return _code.hasMatch(c) ? c : null;
  }

  @override
  State<ScanSlipScreen> createState() => _ScanSlipScreenState();
}

class _ScanSlipScreenState extends State<ScanSlipScreen> {
  final _ctl = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _done = false;
  String _hint = 'Point at the QR on the student\'s slip';

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture cap) {
    final raw = cap.barcodes.firstOrNull?.rawValue;
    if (_done || raw == null) return;
    final code = ScanSlipScreen.parse(raw);
    if (code == null) {
      setState(() => _hint = 'That QR isn\'t a LoopAir slip');
      return;
    }
    _done = true;
    Navigator.pop(context, code);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.navy,
        appBar: AppBar(
            backgroundColor: AppColors.navy,
            foregroundColor: Colors.white,
            title: Text('Scan slip', style: AppText.heading.copyWith(color: Colors.white))),
        body: Column(children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: MobileScanner(
                  controller: _ctl,
                  onDetect: _onDetect,
                  errorBuilder: (_, _) => ColoredBox(
                    color: AppColors.navySoft,
                    child: Center(
                        child: Icon(Icons.no_photography_outlined, color: Colors.white54, size: 44)),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(_hint,
                  style: AppText.body.copyWith(color: Colors.white70), textAlign: TextAlign.center),
            ),
          ),
        ]),
      );
}

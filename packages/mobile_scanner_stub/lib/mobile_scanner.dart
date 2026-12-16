import 'package:flutter/widgets.dart';

enum BarcodeFormat {
  all,
  qrCode,
}

enum MobileScannerErrorCode {
  unsupported,
  permissionDenied,
  genericError,
}

class Barcode {
  final String? rawValue;

  const Barcode({this.rawValue});
}

class BarcodeCapture {
  final List<Barcode> barcodes;

  const BarcodeCapture({this.barcodes = const []});
}

class MobileScannerException implements Exception {
  final MobileScannerErrorCode errorCode;
  final Object? errorDetails;

  const MobileScannerException({
    required this.errorCode,
    this.errorDetails,
  });
}

class MobileScannerController {
  final List<BarcodeFormat> formats;

  MobileScannerController({this.formats = const []});

  Future<void> toggleTorch() async {}

  void dispose() {}
}

class MobileScanner extends StatelessWidget {
  final MobileScannerController? controller;
  final void Function(BarcodeCapture capture)? onDetect;
  final Widget Function(BuildContext context, MobileScannerException error)?
      errorBuilder;

  const MobileScanner({
    super.key,
    this.controller,
    this.onDetect,
    this.errorBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final builder = errorBuilder;
    if (builder != null) {
      return builder(
        context,
        const MobileScannerException(
          errorCode: MobileScannerErrorCode.unsupported,
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

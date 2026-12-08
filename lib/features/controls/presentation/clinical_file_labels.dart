import 'package:flutter/material.dart';

const clinicalFormats =
    'JPG, PNG, WebP, PDF sin clave o DOCX sin macros. Hasta 5 MB por archivo.';

String clinicalSize(Object? size) {
  if (size is! num) return 'Tamaño sin informar';
  return size >= 1024 * 1024
      ? '${(size / (1024 * 1024)).toStringAsFixed(1)} MB'
      : size >= 1024
          ? '${(size / 1024).toStringAsFixed(1)} KB'
          : '$size bytes';
}

IconData clinicalIcon(Object? mime) {
  if (mime == 'application/pdf') return Icons.picture_as_pdf_outlined;
  if (mime is String && mime.startsWith('image/')) return Icons.image_outlined;
  return Icons.description_outlined;
}

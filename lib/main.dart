import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app.dart';
import 'upload_manager/foreground_transfer_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ForegroundTransferService.initialize();
  runApp(const ProviderScope(child: TankDriveApp()));
}

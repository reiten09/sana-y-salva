import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Versión de la app y modelo del teléfono, en texto corto. Solo se usa si
/// la persona activa "Incluir versión y teléfono" en Sugerencias.
abstract class InfoDispositivo {
  /// Por ejemplo "1.0.0 (1)".
  Future<String?> versionApp();

  /// Por ejemplo "Samsung SM-A515F · Android 13". Sin identificadores únicos.
  Future<String?> dispositivo();
}

class InfoDispositivoReal implements InfoDispositivo {
  @override
  Future<String?> versionApp() async {
    try {
      final p = await PackageInfo.fromPlatform();
      return '${p.version} (${p.buildNumber})';
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> dispositivo() async {
    try {
      final info = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final a = await info.androidInfo;
        return '${a.manufacturer} ${a.model} · Android ${a.version.release}';
      }
      if (Platform.isIOS) {
        final i = await info.iosInfo;
        return '${i.utsname.machine} · iOS ${i.systemVersion}';
      }
      return Platform.operatingSystem;
    } catch (_) {
      return null;
    }
  }
}

/// Para pruebas.
class InfoDispositivoSimulado implements InfoDispositivo {
  const InfoDispositivoSimulado();
  @override
  Future<String?> versionApp() async => '1.0.0 (1)';
  @override
  Future<String?> dispositivo() async => 'Pixel 8 · Android 15';
}

import 'package:local_auth/local_auth.dart';

/// Desbloqueo con la huella, el rostro o el bloqueo de pantalla del
/// teléfono (patrón, PIN o contraseña).
abstract class Desbloqueo {
  /// `true` si el teléfono tiene huella o bloqueo de pantalla configurado.
  Future<bool> disponible();

  /// Muestra el diálogo del sistema. `true` si la usuaria se identificó.
  Future<bool> autenticar(String motivo);
}

class DesbloqueoDelTelefono implements Desbloqueo {
  final _auth = LocalAuthentication();

  @override
  Future<bool> disponible() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> autenticar(String motivo) async {
    try {
      return await _auth.authenticate(
        localizedReason: motivo,
        // Huella si hay; si no, o si falla, el patrón / PIN del teléfono.
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
    } on LocalAuthException {
      return false;
    }
  }
}

/// Para pruebas.
class DesbloqueoSimulado implements Desbloqueo {
  DesbloqueoSimulado({this.hay = true, this.acepta = true});
  bool hay;
  bool acepta;
  int pedidos = 0;

  @override
  Future<bool> disponible() async => hay;

  @override
  Future<bool> autenticar(String motivo) async {
    pedidos++;
    return acepta;
  }
}

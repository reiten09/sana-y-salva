import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:app_segura/funciones/cuenta/repositorio_cuenta.dart';
import 'package:app_segura/servicios/almacen_seguro.dart';
import 'package:app_segura/servicios/servicios.dart';
import 'package:app_segura/src/rust/frb_generated.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => await RustLib.init());

  test('crear, entrar y recuperar la cuenta', () async {
    Servicios.almacen = AlmacenEnMemoria();
    final cuenta = RepositorioCuenta.instancia;
    await cuenta.cargar();

    final palabras = await cuenta.crear(
      usuario: 'Luna',
      contrasena: 'clave segura',
    );
    expect(palabras, hasLength(6));
    expect(cuenta.usuario, 'luna');

    cuenta.cerrarSesion();
    await expectLater(cuenta.iniciarSesion('otra clave'), throwsException);
    await cuenta.iniciarSesion('clave segura');
    expect(cuenta.sesionIniciada, isTrue);

    cuenta.cerrarSesion();
    await cuenta.recuperar(palabras: palabras, nuevaContrasena: 'clave nueva');
    expect(cuenta.sesionIniciada, isTrue);
  });
}

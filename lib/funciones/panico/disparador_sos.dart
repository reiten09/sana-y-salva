import 'package:material_ui/material_ui.dart';

import '../../servicios/servicio_alertas.dart';
import '../../servicios/servicios.dart';
import '../../src/rust/api/sos.dart';
import '../../src/rust/api/ubicacion.dart';
import '../contactos/repositorio_contactos.dart';
import '../mensajes/repositorio_mensajes.dart';
import '../perfil/repositorio_perfil.dart';

/// Envía la alerta SOS. Vive fuera de la pantalla para que la pueda activar
/// el botón grande, un patrón de botones del teléfono (con la pantalla
/// apagada) o un enlace `sanaysalva://app/sos`.
class DisparadorSos extends ChangeNotifier {
  DisparadorSos._();
  static final instancia = DisparadorSos._();

  bool _enviando = false;
  String? _estado;

  bool get enviando => _enviando;

  /// Último mensaje para mostrar bajo el botón. `null` si no hay ninguno.
  String? get estado => _estado;

  /// Borra el mensaje de la alerta anterior (al volver a la pestaña).
  void limpiar() {
    if (_enviando || _estado == null) return;
    _estado = null;
    notifyListeners();
  }

  /// Envía la alerta con la ubicación actual. Si ya se está enviando una,
  /// no hace nada y devuelve `null`. [detalle] se agrega al final del
  /// mensaje (p. ej. "No confirmó su llegada a casa").
  Future<ResultadoEnvio?> activar({String? detalle}) async {
    if (_enviando) return null;
    _enviando = true;
    _estado = 'Obteniendo tu ubicación…';
    notifyListeners();

    try {
      // El GPS y la carga de datos guardados corren a la vez. Si la carga
      // falló, se envía igual con lo que haya en memoria.
      final perfil = RepositorioPerfil.instancia;
      final (ubicacion, _) = await (
        Servicios.ubicacion.ubicacionParaSos(),
        Future.wait([RepositorioContactos.instancia.listo, perfil.listo])
            .catchError((_) => const <void>[]),
      ).wait;
      final base = crearAlertaSos(
        nombreUsuaria: perfil.nombre.isEmpty ? 'Tu contacto' : perfil.nombre,
        ubicacion: ubicacion,
        contactos: RepositorioContactos.instancia.contactos,
      );
      final alerta = detalle == null || detalle.isEmpty
          ? base
          : AlertaSos(
              mensaje: '${base.mensaje} $detalle',
              destinatarios: base.destinatarios,
            );
      // Por la app va en paralelo y nunca frena ni retrasa los SMS. Si no
      // hay conexión, queda en cola y se reintenta sola.
      final porApp = RepositorioMensajes.instancia.enviarAlertaSos(
        texto: alerta.mensaje,
        enlace: ubicacion == null ? null : enlaceMapa(punto: ubicacion),
      );
      final resultado = await Servicios.alertas.enviar(alerta);

      final n = alerta.destinatarios.length;
      final sinGps = ubicacion == null
          ? ' No se pudo obtener tu ubicación.'
          : '';
      _estado = switch (resultado) {
        ResultadoEnvio.enviado =>
          'Alerta enviada por SMS a $n contacto(s).$sinGps',
        ResultadoEnvio.abiertoEnMensajes =>
          'Toca "Enviar" en Mensajes para avisar a $n contacto(s).$sinGps',
        ResultadoEnvio.sinDestinatarios =>
          RepositorioMensajes.instancia.contactosSos > 0
              ? 'No tienes contactos de confianza con teléfono, así que no '
                    'se enviaron SMS.'
              : 'No tienes contactos de confianza. Agrégalos en la pestaña '
                    'Contactos.',
        ResultadoEnvio.fallo => 'No se pudo enviar la alerta. Llama al 133.',
      };
      final estadoSms = _estado;
      porApp.then((r) {
        // Solo si nadie borró o reemplazó el mensaje mientras tanto.
        if (_estado != estadoSms || _estado == null) return;
        final extra = switch (r) {
          ResultadoSosApp(enviadas: 0, pendientes: 0) => '',
          ResultadoSosApp(pendientes: 0, :final enviadas) =>
            ' También se avisó en la app a $enviadas contacto(s).',
          ResultadoSosApp(enviadas: 0) =>
            ' El aviso por la app se enviará cuando haya conexión.',
          ResultadoSosApp(:final enviadas) =>
            ' En la app llegó a $enviadas contacto(s); al resto se enviará '
                'cuando haya conexión.',
        };
        if (extra.isEmpty) return;
        _estado = '$_estado$extra';
        notifyListeners();
      });
      return resultado;
    } catch (_) {
      _estado = 'No se pudo enviar la alerta. Llama al 133.';
      return ResultadoEnvio.fallo;
    } finally {
      _enviando = false;
      notifyListeners();
    }
  }
}

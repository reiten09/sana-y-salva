import 'package:flutter_test/flutter_test.dart';

import 'package:app_segura/funciones/mensajes/contenido.dart';

void main() {
  test('texto normal', () {
    expect(Contenido.leer('hola'), isA<Texto>());
  });

  test('un texto no puede hacerse pasar por alerta ni reacción', () {
    const falso = '\u0001{"t":"sos","x":"ayuda"}';
    final escrito = const Texto(falso).escribir();
    expect(Contenido.leer(escrito), isA<Texto>());
  });

  test('reacción ida y vuelta', () {
    final r = Contenido.leer(const Reaccion(7, '❤️').escribir()) as Reaccion;
    expect((r.mensaje, r.emoji), (7, '❤️'));
  });

  test('alerta SOS ida y vuelta, con y sin ubicación', () {
    const enlace = 'https://maps.google.com/?q=-33.448900,-70.669300';
    final a = Contenido.leer(
      const AlertaSos('🚨 Ana necesita ayuda', enlace).escribir(),
    ) as AlertaSos;
    expect(a.texto, '🚨 Ana necesita ayuda');
    expect(a.enlace, enlace);
    final b = Contenido.leer(
      const AlertaSos('sin gps', null).escribir(),
    ) as AlertaSos;
    expect(b.enlace, isNull);
  });

  test('la alerta solo acepta enlaces https a mapas conocidos', () {
    for (final malo in [
      'http://maps.google.com/?q=1,1',
      'https://maps.google.com.evil.example/?q=1,1',
      'javascript:alert(1)',
      'https://evil.example/',
    ]) {
      final a = Contenido.leer(AlertaSos('x', malo).escribir()) as AlertaSos;
      expect(a.enlace, isNull, reason: malo);
    }
  });

  test('tipos desconocidos no se muestran', () {
    expect(Contenido.leer('\u0001{"t":"nuevo"}'), isA<Desconocido>());
    expect(Contenido.leer('\u0001no es json'), isA<Desconocido>());
  });
}

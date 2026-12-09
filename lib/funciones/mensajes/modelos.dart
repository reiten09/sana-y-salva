import 'dart:typed_data';

/// Otra usuaria, tal como la ve la app.
class Perfil {
  const Perfil({required this.id, required this.usuario, this.clavePublica});

  final String id;
  final String usuario;

  /// `null` si todavía no abrió la mensajería (no se le puede escribir).
  final Uint8List? clavePublica;
}

enum TipoConversacion { directa, grupo }

class Integrante {
  const Integrante({
    required this.usuaria,
    required this.admin,
    required this.desdeEpoca,
  });

  final String usuaria;
  final bool admin;
  final int desdeEpoca;
}

/// Chat directo o grupo.
class Conversacion {
  Conversacion({
    required this.id,
    required this.tipo,
    required this.epoca,
    required this.requiereRotacion,
    required this.actualizada,
    required this.integrantes,
    this.nombreCifrado,
    Map<String, int>? lecturas,
  }) : lecturas = lecturas ?? {};

  final String id;
  final TipoConversacion tipo;
  final int epoca;
  final bool requiereRotacion;
  final DateTime actualizada;
  final List<Integrante> integrantes;
  final Uint8List? nombreCifrado;

  /// Nombre del grupo ya descifrado (lo pone el repositorio).
  String? nombre;

  /// Hasta qué mensaje leyó cada integrante (id de mensaje).
  final Map<String, int> lecturas;

  /// Último mensaje visible (no reacción), para la lista de chats.
  Mensaje? ultimo;

  /// Id del mensaje más nuevo de cualquier tipo.
  int ultimoId = 0;

  bool get esGrupo => tipo == TipoConversacion.grupo;

  Iterable<String> get ids => integrantes.map((i) => i.usuaria);

  bool esAdmin(String usuaria) =>
      integrantes.any((i) => i.usuaria == usuaria && i.admin);
}

/// Un mensaje descifrado (o el motivo por el que no se pudo).
class Mensaje {
  const Mensaje({
    required this.id,
    required this.conversacion,
    required this.de,
    required this.creado,
    this.texto,
    this.error,
    this.estado = EstadoEnvio.enviado,
    this.sos = false,
    this.enlace,
  });

  /// Negativo mientras se envía (aún no tiene id del servidor).
  final int id;
  final String conversacion;
  final String de;
  final DateTime creado;
  final String? texto;
  final String? error;
  final EstadoEnvio estado;

  /// Alerta SOS (se muestra distinta) y su enlace a la ubicación.
  final bool sos;
  final String? enlace;
}

enum EstadoEnvio { enviando, enviado, fallido }

/// Cómo va un mensaje mío: enviado, leído por alguien o por todas.
enum Lectura { enviando, fallido, enviado, leidoPorAlguna, leido }

/// Solicitud de contacto pendiente.
class Solicitud {
  const Solicitud({
    required this.de,
    required this.para,
    required this.recibida,
    required this.creada,
  });

  final String de;
  final String para;

  /// `true` si me la enviaron a mí.
  final bool recibida;
  final DateTime creada;

  String get otra => recibida ? de : para;
}

/// Motivos de reporte (deben coincidir con la tabla `reportes`).
const motivosReporte = <String, String>{
  'acoso': 'Acoso',
  'amenazas': 'Amenazas',
  'contenido_sexual': 'Contenido sexual no deseado',
  'suplantacion': 'Se hace pasar por otra persona',
  'spam': 'Spam o estafa',
  'otro': 'Otro motivo',
};

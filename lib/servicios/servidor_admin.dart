import 'package:supabase_flutter/supabase_flutter.dart';

import 'servicios.dart';
import 'servidor_cuentas.dart';

/// Estados de una sugerencia (iguales a la tabla `sugerencias`).
const estadosSugerencia = <String, String>{
  'nueva': 'Nueva',
  'leida': 'Leída',
  'en_curso': 'En curso',
  'hecha': 'Hecha',
  'descartada': 'Descartada',
};

/// Estados de un reporte (iguales a la tabla `reportes`).
const estadosReporte = <String, String>{
  'nuevo': 'Nuevo',
  'revisado': 'Revisado',
  'cerrado': 'Cerrado',
};

DateTime _fecha(Object? v) => DateTime.parse(v as String).toLocal();
DateTime? _fechaONula(Object? v) => v == null ? null : _fecha(v);

class ResumenAdmin {
  const ResumenAdmin({
    this.sugerenciasNuevas = 0,
    this.reportesNuevos = 0,
    this.cuentasSuspendidas = 0,
  });
  factory ResumenAdmin.desde(Map<String, dynamic> m) => ResumenAdmin(
    sugerenciasNuevas: (m['sugerencias_nuevas'] as num).toInt(),
    reportesNuevos: (m['reportes_nuevos'] as num).toInt(),
    cuentasSuspendidas: (m['cuentas_suspendidas'] as num).toInt(),
  );
  final int sugerenciasNuevas;
  final int reportesNuevos;
  final int cuentasSuspendidas;
}

class SugerenciaAdmin {
  const SugerenciaAdmin({
    required this.id,
    required this.creada,
    required this.categoria,
    required this.texto,
    required this.estado,
    this.valoracion,
    this.versionApp,
    this.dispositivo,
    this.autora,
    this.nota,
  });
  factory SugerenciaAdmin.desde(Map<String, dynamic> m) => SugerenciaAdmin(
    id: m['id'] as String,
    creada: _fecha(m['creada_en']),
    categoria: m['categoria'] as String,
    texto: m['texto'] as String,
    estado: m['estado'] as String,
    valoracion: (m['valoracion'] as num?)?.toInt(),
    versionApp: m['version_app'] as String?,
    dispositivo: m['dispositivo'] as String?,
    autora: m['autora_usuario'] as String?,
    nota: m['nota_interna'] as String?,
  );
  final String id;
  final DateTime creada;
  final String categoria;
  final String texto;
  final String estado;
  final int? valoracion;
  final String? versionApp;
  final String? dispositivo;

  /// `null` si es anónima.
  final String? autora;
  final String? nota;
}

/// Un mensaje que la persona que reportó eligió compartir.
class MensajeCompartido {
  const MensajeCompartido({required this.de, required this.texto, this.fecha});
  final String de;
  final String texto;
  final DateTime? fecha;
}

class ReporteAdmin {
  const ReporteAdmin({
    required this.id,
    required this.creado,
    required this.motivo,
    required this.estado,
    required this.usuarioReportado,
    required this.reportesContra,
    required this.reportadaSuspendida,
    this.reportada,
    this.reportante,
    this.detalle,
    this.mensajes = const [],
    this.nota,
    this.revisadoPor,
    this.revisadoEn,
  });
  factory ReporteAdmin.desde(Map<String, dynamic> m) {
    final compartidos = m['mensajes_compartidos'];
    return ReporteAdmin(
      id: (m['id'] as num).toInt(),
      creado: _fecha(m['creado_en']),
      motivo: m['motivo'] as String,
      estado: m['estado'] as String,
      usuarioReportado: m['usuario_reportado'] as String,
      reportesContra: (m['reportes_contra'] as num?)?.toInt() ?? 0,
      reportadaSuspendida: m['reportada_suspendida'] == true,
      reportada: m['reportada'] as String?,
      reportante: m['reportante_usuario'] as String?,
      detalle: m['detalle'] as String?,
      mensajes: [
        if (compartidos is List)
          for (final x in compartidos)
            if (x is Map && x['texto'] is String)
              MensajeCompartido(
                de: '${x['de'] ?? '?'}',
                texto: x['texto'] as String,
                fecha: DateTime.tryParse('${x['fecha']}')?.toLocal(),
              ),
      ],
      nota: m['nota_interna'] as String?,
      revisadoPor: m['revisado_por_usuario'] as String?,
      revisadoEn: _fechaONula(m['revisado_en']),
    );
  }
  final int id;
  final DateTime creado;
  final String motivo;
  final String estado;
  final String usuarioReportado;

  /// Id de la cuenta reportada (`null` si se borró).
  final String? reportada;
  final String? reportante;
  final int reportesContra;
  final bool reportadaSuspendida;
  final String? detalle;
  final List<MensajeCompartido> mensajes;
  final String? nota;
  final String? revisadoPor;
  final DateTime? revisadoEn;
}

class CuentaAdmin {
  const CuentaAdmin({
    required this.id,
    required this.usuario,
    required this.creada,
    required this.reportesRecibidos,
    required this.esAdmin,
    this.suspension,
    this.hasta,
    this.motivo,
  });
  factory CuentaAdmin.desde(Map<String, dynamic> m) => CuentaAdmin(
    id: m['id'] as String,
    usuario: m['usuario'] as String,
    creada: _fecha(m['creada_en']),
    reportesRecibidos: (m['reportes_recibidos'] as num).toInt(),
    esAdmin: m['es_admin'] == true,
    suspension: m['suspension'] as String?,
    hasta: _fechaONula(m['suspendida_hasta']),
    motivo: m['motivo_suspension'] as String?,
  );
  final String id;
  final String usuario;
  final DateTime creada;
  final int reportesRecibidos;
  final bool esAdmin;

  /// `'suspendida'`, `'bloqueada'` o `null` si está activa.
  final String? suspension;
  final DateTime? hasta;
  final String? motivo;
}

class AccionAdmin {
  const AccionAdmin({
    required this.fecha,
    required this.admin,
    required this.accion,
    this.objetivo,
    this.detalle,
  });
  factory AccionAdmin.desde(Map<String, dynamic> m) => AccionAdmin(
    fecha: _fecha(m['creado_en']),
    admin: m['admin_usuario'] as String,
    accion: m['accion'] as String,
    objetivo: m['objetivo'] as String?,
    detalle: (m['detalle'] as Map?)?.cast<String, dynamic>(),
  );
  final DateTime fecha;
  final String admin;
  final String accion;
  final String? objetivo;
  final Map<String, dynamic>? detalle;
}

/// Acciones de moderación sobre una cuenta.
enum AccionCuenta { suspender, bloquear, reactivar }

/// Funciones del servidor solo para administradoras. El servidor revisa el
/// rol en cada llamada: que la app muestre o no la sección es solo comodidad.
abstract class ServidorAdmin {
  Future<bool> soyAdministradora();
  Future<ResumenAdmin> resumen();
  Future<List<SugerenciaAdmin>> sugerencias({String? estado});
  Future<void> cambiarSugerencia(String id, String estado, String? nota);
  Future<List<ReporteAdmin>> reportes({String? estado});
  Future<void> cambiarReporte(int id, String estado, String? nota);
  Future<List<CuentaAdmin>> buscarCuentas(String texto);
  Future<void> moderarCuenta(
    String usuaria,
    AccionCuenta accion, {
    int? dias,
    String? motivo,
  });
  Future<List<AccionAdmin>> registro();
}

class ServidorAdminSupabase implements ServidorAdmin {
  SupabaseClient get _c {
    final s = Servicios.cuentas;
    if (s is! ServidorSupabase) {
      throw ErrorServidor('Sin conexión con el servidor.');
    }
    return s.cliente;
  }

  Future<T> _rpc<T>(String nombre, [Map<String, dynamic>? params]) async {
    try {
      return await _c.rpc(nombre, params: params) as T;
    } on PostgrestException catch (e) {
      // 42501: sin permisos. 22023: dato inválido (mensaje para mostrar).
      if (e.code == '42501') {
        throw ErrorServidor(
          'No tienes permisos de administración.',
          codigo: 403,
        );
      }
      if (e.code == '22023') throw ErrorServidor(e.message, codigo: 400);
      throw ErrorServidor('El servidor no pudo responder.');
    } on ErrorServidor {
      rethrow;
    } catch (_) {
      throw ErrorServidor('No se pudo conectar con el servidor.');
    }
  }

  List<Map<String, dynamic>> _filas(Object? r) => [
    for (final f in (r as List? ?? const []))
      (f as Map).cast<String, dynamic>(),
  ];

  @override
  Future<bool> soyAdministradora() async =>
      await _rpc<Object?>('soy_administradora') == true;

  @override
  Future<ResumenAdmin> resumen() async => ResumenAdmin.desde(
    (await _rpc<Map>('admin_resumen')).cast<String, dynamic>(),
  );

  @override
  Future<List<SugerenciaAdmin>> sugerencias({String? estado}) async => [
    for (final f in _filas(
      await _rpc<Object?>('admin_sugerencias', {'p_estado': estado}),
    ))
      SugerenciaAdmin.desde(f),
  ];

  @override
  Future<void> cambiarSugerencia(String id, String estado, String? nota) =>
      _rpc<Object?>('admin_cambiar_sugerencia', {
        'p_id': id,
        'p_estado': estado,
        'p_nota': nota,
      });

  @override
  Future<List<ReporteAdmin>> reportes({String? estado}) async => [
    for (final f in _filas(
      await _rpc<Object?>('admin_reportes', {'p_estado': estado}),
    ))
      ReporteAdmin.desde(f),
  ];

  @override
  Future<void> cambiarReporte(int id, String estado, String? nota) =>
      _rpc<Object?>('admin_cambiar_reporte', {
        'p_id': id,
        'p_estado': estado,
        'p_nota': nota,
      });

  @override
  Future<List<CuentaAdmin>> buscarCuentas(String texto) async => [
    for (final f in _filas(
      await _rpc<Object?>('admin_buscar_cuentas', {'p_texto': texto}),
    ))
      CuentaAdmin.desde(f),
  ];

  @override
  Future<void> moderarCuenta(
    String usuaria,
    AccionCuenta accion, {
    int? dias,
    String? motivo,
  }) async {
    try {
      await _c.functions.invoke(
        'admin-cuentas',
        body: {
          'accion': accion.name,
          'usuaria': usuaria,
          'dias': ?dias,
          'motivo': ?motivo,
        },
      );
    } on FunctionException catch (e) {
      final d = e.details;
      throw ErrorServidor(
        d is Map && d['error'] is String
            ? d['error'] as String
            : 'No se pudo conectar con el servidor.',
        codigo: e.status,
      );
    } on ErrorServidor {
      rethrow;
    } catch (_) {
      throw ErrorServidor('No se pudo conectar con el servidor.');
    }
  }

  @override
  Future<List<AccionAdmin>> registro() async => [
    for (final f in _filas(await _rpc<Object?>('admin_registro')))
      AccionAdmin.desde(f),
  ];
}

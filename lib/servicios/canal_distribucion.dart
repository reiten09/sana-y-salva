import 'package:flutter/services.dart' show appFlavor;

/// Por dónde se distribuye la app (sabor de Android, `--flavor`).
///
/// - `play` (por defecto): Google Play. Sin permiso SEND_SMS, porque Play
///   solo lo permite a la app de SMS predeterminada. La alerta abre la app
///   de Mensajes con el texto y los números listos (un toque en "Enviar"),
///   y en paralelo sale por la app a los contactos con cuenta.
/// - `sideload`: APK que se instala a mano. Conserva el envío automático de
///   SMS, sin tocar nada, incluso con la pantalla apagada.
///
/// `appFlavor` es una constante de compilación: en el sabor `play` el
/// compilador elimina el código de envío directo.
const bool smsDirectoPermitido = appFlavor == 'sideload';

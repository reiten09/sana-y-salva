// Envía notificaciones push con Firebase Cloud Messaging (API HTTP v1).
// En iPhone, FCM las entrega a través de APNs.
//
// Solo la llama la base de datos (migración 20261209120000_notificaciones_push.sql),
// con el secreto compartido en la cabecera `x-push-secreto`:
//   { tipo: "mensaje" | "sos" | "solicitud", usuarias: [uuid…], ref?: "conversación:id" }
//
// Los mensajes están cifrados de extremo a extremo: esta función no los ve y
// las notificaciones solo dicen que hay algo nuevo, sin nombres ni texto. El
// contenido se descifra en el teléfono al abrir la app.
//
// Secretos de la función (Edge Functions → Secrets):
//   PUSH_SECRETO         = el mismo valor que `push_secreto` en Vault.
//   FCM_CUENTA_SERVICIO  = el JSON completo de la cuenta de servicio de
//                          Firebase (Configuración del proyecto → Cuentas de
//                          servicio → Generar nueva clave privada).
// SUPABASE_URL y SUPABASE_SERVICE_ROLE_KEY los pone Supabase solo.
import { createClient } from "npm:@supabase/supabase-js@2";

const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false } },
);

const UUID =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const REF = /^[0-9a-f-]{36}:[0-9]{1,19}$/;

type Tipo = "mensaje" | "sos" | "solicitud";

const respuesta = (cuerpo: unknown, estado = 200) =>
  new Response(JSON.stringify(cuerpo), {
    status: estado,
    headers: { "Content-Type": "application/json" },
  });

/** Compara sin filtrar por el tiempo cuántos caracteres coinciden. */
function iguales(a: string, b: string): boolean {
  const x = new TextEncoder().encode(a);
  const y = new TextEncoder().encode(b);
  let dif = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) {
    dif |= (x[i] ?? 0) ^ (y[i] ?? 0);
  }
  return dif === 0;
}

// ------------------------------------------------------------ acceso a FCM

interface CuentaServicio {
  project_id: string;
  client_email: string;
  private_key: string;
}

let cuenta: CuentaServicio | null = null;
let acceso: { token: string; vence: number } | null = null;

function leerCuenta(): CuentaServicio {
  if (cuenta) return cuenta;
  const crudo = Deno.env.get("FCM_CUENTA_SERVICIO");
  if (!crudo) throw new Error("Falta el secreto FCM_CUENTA_SERVICIO");
  const c = JSON.parse(crudo);
  if (!c.project_id || !c.client_email || !c.private_key) {
    throw new Error("FCM_CUENTA_SERVICIO no es una cuenta de servicio válida");
  }
  cuenta = c;
  return c;
}

const b64url = (datos: Uint8Array | string) => {
  const bytes = typeof datos === "string"
    ? new TextEncoder().encode(datos)
    : datos;
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};

/** Token OAuth de Google (dura 1 hora; se reutiliza mientras sirva). */
async function tokenAcceso(): Promise<string> {
  const ahora = Math.floor(Date.now() / 1000);
  if (acceso && acceso.vence > ahora + 60) return acceso.token;
  const c = leerCuenta();
  const pem = c.private_key
    .replace(/-----[A-Z ]+-----/g, "")
    .replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (ch) => ch.charCodeAt(0));
  const clave = await crypto.subtle.importKey(
    "pkcs8",
    der,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const cabecera = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const cuerpo = b64url(JSON.stringify({
    iss: c.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: ahora,
    exp: ahora + 3600,
  }));
  const firma = new Uint8Array(
    await crypto.subtle.sign(
      "RSASSA-PKCS1-v1_5",
      clave,
      new TextEncoder().encode(`${cabecera}.${cuerpo}`),
    ),
  );
  const r = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${cabecera}.${cuerpo}.${b64url(firma)}`,
    }),
  });
  if (!r.ok) throw new Error(`Google OAuth respondió ${r.status}`);
  const j = await r.json();
  acceso = { token: j.access_token, vence: ahora + (j.expires_in ?? 3600) };
  return acceso.token;
}

// ------------------------------------------------------------ mensajes

/** Arma la notificación. Nunca lleva contenido ni nombres. */
function armar(tipo: Tipo, token: string, ref: string | null) {
  const [conversacion, id] = ref ? ref.split(":") : [null, null];
  const data: Record<string, string> = { tipo };
  if (conversacion) data.conversacion = conversacion;

  if (tipo === "sos") {
    return {
      token,
      notification: {
        title: "Alerta SOS",
        body: "Alguien de tus contactos activó una alerta SOS. " +
          "Abre la app para ver dónde está.",
      },
      data,
      android: {
        priority: "HIGH",
        ttl: "86400s",
        notification: {
          channel_id: "sos",
          // Cada alerta es una notificación aparte.
          tag: `sos-${id}`,
          sound: "sos",
          notification_priority: "PRIORITY_MAX",
          visibility: "PRIVATE",
          default_vibrate_timings: false,
          vibrate_timings: ["0s", "0.6s", "0.3s", "0.6s", "0.3s", "0.6s"],
        },
      },
      apns: {
        headers: { "apns-priority": "10", "apns-push-type": "alert" },
        payload: {
          aps: {
            sound: "default",
            "interruption-level": "time-sensitive",
            "thread-id": "sos",
          },
        },
      },
    };
  }

  const texto = tipo === "solicitud"
    ? "Tienes una solicitud de contacto nueva"
    : "Tienes un mensaje nuevo";
  // Varias notificaciones del mismo chat se reemplazan por una sola.
  const grupo = tipo === "solicitud" ? "solicitudes" : `chat-${conversacion}`;
  return {
    token,
    notification: { title: "Sana y Salva", body: texto },
    data,
    android: {
      priority: "HIGH",
      ttl: "604800s",
      notification: {
        channel_id: "mensajes",
        tag: grupo,
        visibility: "PRIVATE",
      },
    },
    apns: {
      headers: {
        "apns-priority": "10",
        "apns-push-type": "alert",
        "apns-collapse-id": grupo.slice(0, 64),
      },
      payload: { aps: { sound: "default", "thread-id": grupo } },
    },
  };
}

/** Envía a un token. Devuelve `true` si el token ya no sirve. */
async function enviar(mensaje: unknown, proyecto: string): Promise<boolean> {
  for (let intento = 0; intento < 2; intento++) {
    const r = await fetch(
      `https://fcm.googleapis.com/v1/projects/${proyecto}/messages:send`,
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${await tokenAcceso()}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ message: mensaje }),
      },
    );
    if (r.ok) return false;
    const j = await r.json().catch(() => ({}));
    const codigo = (j?.error?.details ?? [])
      .map((d: { errorCode?: string }) => d.errorCode)
      .find(Boolean);
    if (codigo === "UNREGISTERED" || r.status === 404) return true;
    if (
      r.status === 400 &&
      /registration token/i.test(j?.error?.message ?? "")
    ) return true;
    if (r.status === 401) {
      acceso = null; // token OAuth vencido: se pide otro y se reintenta
      continue;
    }
    if (r.status === 429 || r.status >= 500) {
      await new Promise((ok) => setTimeout(ok, 1000));
      continue;
    }
    console.error("FCM", r.status, codigo ?? j?.error?.status);
    return false;
  }
  return false;
}

// ------------------------------------------------------------ entrada

Deno.serve(async (req) => {
  if (req.method !== "POST") return respuesta({ error: "Método" }, 405);
  const esperado = Deno.env.get("PUSH_SECRETO") ?? "";
  if (
    esperado.length < 32 ||
    !iguales(req.headers.get("x-push-secreto") ?? "", esperado)
  ) {
    return respuesta({ error: "No autorizado" }, 401);
  }

  const c = await req.json().catch(() => null);
  const tipos: Tipo[] = ["mensaje", "sos", "solicitud"];
  if (
    !c || !tipos.includes(c.tipo) || !Array.isArray(c.usuarias) ||
    c.usuarias.length === 0 || c.usuarias.length > 100 ||
    !c.usuarias.every((u: unknown) => typeof u === "string" && UUID.test(u)) ||
    (c.ref != null && (typeof c.ref !== "string" || !REF.test(c.ref)))
  ) {
    return respuesta({ error: "Datos inválidos" }, 400);
  }

  const { data: filas, error } = await admin
    .from("dispositivos")
    .select("token")
    .in("usuaria", c.usuarias);
  if (error) {
    console.error("dispositivos", error.code);
    return respuesta({ error: "Base de datos" }, 500);
  }
  if (!filas?.length) return respuesta({ enviados: 0 });

  let proyecto: string;
  try {
    proyecto = leerCuenta().project_id;
  } catch (e) {
    console.error(String(e));
    return respuesta({ error: "Falta configurar FCM" }, 500);
  }

  const resultados = await Promise.all(
    filas.map((f) =>
      enviar(armar(c.tipo, f.token, c.ref ?? null), proyecto)
        .then((viejo) => (viejo ? f.token : null))
        .catch((e) => {
          console.error("envío", String(e));
          return null;
        })
    ),
  );
  const viejos = resultados.filter((t): t is string => t !== null);
  if (viejos.length) {
    await admin.from("dispositivos").delete().in("token", viejos);
  }
  return respuesta({ enviados: filas.length - viejos.length });
});

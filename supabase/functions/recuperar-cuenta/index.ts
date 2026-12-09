// Recupera una cuenta con las 6 palabras, en un teléfono nuevo o no.
//
// 1. { usuario, verificador }  → devuelve clave_envuelta_palabras, para que
//    el teléfono abra la clave de cuenta con las palabras.
// 2. { usuario, verificador, nueva_clave_acceso,
//      nueva_clave_envuelta_contrasena } → cambia la contraseña.
//
// El verificador sale de las palabras vía Argon2id en el teléfono; aquí solo
// se compara su SHA-256. Los fallos se cuentan por usuario y bloquean con
// espera creciente (ver registrar_fallo_recuperacion).
// ---- utilidades (repetidas en cada función para poder pegarla sola en el panel)
import { createClient } from "npm:@supabase/supabase-js@2";

/** Cliente con la llave de servicio (solo existe dentro de la función). */
const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false } },
);

/** Correo sintético: Supabase Auth lo exige, pero nunca recibe nada. */
const correoSintetico = (usuario: string) =>
  `${usuario}@usuarios.app-segura.invalid`;

const USUARIO = /^[a-z0-9._-]{3,32}$/;
const HEX_32 = /^[0-9a-f]{64}$/;
const BASE64 = /^[A-Za-z0-9+/]+={0,2}$/;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

function respuesta(cuerpo: unknown, estado = 200) {
  return new Response(JSON.stringify(cuerpo), {
    status: estado,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

const error = (mensaje: string, estado = 400) =>
  respuesta({ error: mensaje }, estado);

/** SHA-256 de un hex de 32 bytes, en base64 (igual que hash_verificador). */
async function sha256Base64(hex: string): Promise<string> {
  const bytes = new Uint8Array(hex.match(/../g)!.map((b) => parseInt(b, 16)));
  const h = new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));
  return btoa(String.fromCharCode(...h));
}

/** Base64 de largo razonable (las claves envueltas miden ~80 caracteres). */
const base64Corto = (v: unknown, max = 200) =>
  typeof v === "string" && v.length <= max && BASE64.test(v);

/**
 * Límite de usos por IP y por función. La IP se guarda como huella SHA-256,
 * nunca en claro. Si la base de datos falla, deja pasar (mejor que dejar a
 * alguien sin poder recuperar su cuenta en una emergencia).
 */
async function dentroDelLimite(
  req: Request,
  funcion: string,
  maximo: number,
  segundos: number,
): Promise<boolean> {
  // cf-connecting-ip la pone Cloudflare y no se puede falsear desde el
  // teléfono; x-forwarded-for sí, por eso va al final.
  const ip = req.headers.get("cf-connecting-ip") ||
    req.headers.get("x-real-ip") ||
    (req.headers.get("x-forwarded-for") ?? "").split(",")[0].trim() ||
    "desconocida";
  const h = new Uint8Array(
    await crypto.subtle.digest("SHA-256", new TextEncoder().encode(ip)),
  );
  const huella = Array.from(h, (b) => b.toString(16).padStart(2, "0")).join("");
  const { data, error } = await admin.rpc("consumir_limite_ip", {
    p_clave: `${funcion}:${huella}`,
    p_maximo: maximo,
    p_ventana_segundos: segundos,
  });
  return error ? true : data !== false;
}

/** Comparación en tiempo constante. */
function iguales(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}
// ---- fin de utilidades

const INCORRECTO = "Usuario o palabras incorrectos";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return error("Método no permitido", 405);

  const c = await req.json().catch(() => null);
  if (!c || !USUARIO.test(c.usuario) || !HEX_32.test(c.verificador)) {
    return error("Datos inválidos");
  }
  // Además del límite por usuario: hasta 30 intentos por hora desde la misma
  // IP, para que nadie pruebe palabras contra muchas cuentas a la vez.
  if (!await dentroDelLimite(req, "recuperar-cuenta", 30, 3600)) {
    return error("Demasiados intentos. Prueba más tarde.", 429);
  }

  const { data: intento } = await admin
    .from("intentos_recuperacion")
    .select("bloqueada_hasta")
    .eq("usuario", c.usuario)
    .maybeSingle();
  if (intento?.bloqueada_hasta && new Date(intento.bloqueada_hasta) > new Date()) {
    return error("Demasiados intentos. Prueba más tarde.", 429);
  }

  const { data: cuenta } = await admin
    .from("cuentas")
    .select("id, clave_envuelta_palabras, hash_verificador_palabras")
    .eq("usuario", c.usuario)
    .maybeSingle();

  const hash = await sha256Base64(c.verificador);
  // Se cuenta el fallo también si el usuario no existe: así no se puede
  // averiguar qué usuarios existen.
  if (!cuenta || !iguales(hash, cuenta.hash_verificador_palabras)) {
    await admin.rpc("registrar_fallo_recuperacion", { p_usuario: c.usuario });
    return error(INCORRECTO, 401);
  }
  await admin.from("intentos_recuperacion").delete().eq("usuario", c.usuario);

  if (c.nueva_clave_acceso === undefined) {
    return respuesta({ clave_envuelta_palabras: cuenta.clave_envuelta_palabras });
  }

  if (
    !HEX_32.test(c.nueva_clave_acceso) ||
    !base64Corto(c.nueva_clave_envuelta_contrasena)
  ) {
    return error("Datos inválidos");
  }
  const { error: eAuth } = await admin.auth.admin.updateUserById(cuenta.id, {
    password: c.nueva_clave_acceso,
  });
  if (eAuth) return error("No se pudo cambiar la contraseña", 500);
  const { error: eFila } = await admin
    .from("cuentas")
    .update({ clave_envuelta_contrasena: c.nueva_clave_envuelta_contrasena })
    .eq("id", cuenta.id);
  if (eFila) return error("No se pudo cambiar la contraseña", 500);
  return respuesta({ ok: true });
});

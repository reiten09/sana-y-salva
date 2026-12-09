// Crea una cuenta sin correo.
//
// Recibe lo que devuelve `crearCuenta` del núcleo Rust: usuario, clave de
// acceso (no la contraseña real) y las claves envueltas. Crea el usuario de
// Supabase Auth con un correo sintético ya confirmado (no se envía correo) y
// su fila en `cuentas`.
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

/** Comparación en tiempo constante. */
function iguales(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}
// ---- fin de utilidades

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return error("Método no permitido", 405);

  const c = await req.json().catch(() => null);
  if (
    !c || !USUARIO.test(c.usuario) || !HEX_32.test(c.clave_acceso) ||
    !BASE64.test(c.clave_envuelta_contrasena) ||
    !BASE64.test(c.clave_envuelta_palabras) ||
    !BASE64.test(c.hash_verificador_palabras)
  ) {
    return error("Datos inválidos");
  }

  const { data, error: e } = await admin.auth.admin.createUser({
    email: correoSintetico(c.usuario),
    password: c.clave_acceso,
    email_confirm: true,
  });
  if (e || !data.user) {
    const ocupado = e?.message?.toLowerCase().includes("already");
    return ocupado
      ? error("Ese usuario ya existe. Elige otro.", 409)
      : error("No se pudo crear la cuenta", 500);
  }

  const { error: eFila } = await admin.from("cuentas").insert({
    id: data.user.id,
    usuario: c.usuario,
    clave_envuelta_contrasena: c.clave_envuelta_contrasena,
    clave_envuelta_palabras: c.clave_envuelta_palabras,
    hash_verificador_palabras: c.hash_verificador_palabras,
  });
  if (eFila) {
    await admin.auth.admin.deleteUser(data.user.id);
    return error("No se pudo crear la cuenta", 500);
  }
  return respuesta({ ok: true }, 201);
});

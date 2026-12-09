// Crea una cuenta sin correo.
//
// Recibe lo que devuelve `crearCuenta` del núcleo Rust: usuario, clave de
// acceso (no la contraseña real) y las claves envueltas. Crea el usuario de
// Supabase Auth con un correo sintético ya confirmado (no se envía correo) y
// su fila en `cuentas`.
import {
  admin,
  BASE64,
  correoSintetico,
  cors,
  error,
  HEX_32,
  respuesta,
  USUARIO,
} from "../_compartido/util.ts";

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

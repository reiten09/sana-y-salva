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
import {
  admin,
  BASE64,
  cors,
  error,
  HEX_32,
  iguales,
  respuesta,
  sha256Base64,
  USUARIO,
} from "../_compartido/util.ts";

const INCORRECTO = "Usuario o palabras incorrectos";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return error("Método no permitido", 405);

  const c = await req.json().catch(() => null);
  if (!c || !USUARIO.test(c.usuario) || !HEX_32.test(c.verificador)) {
    return error("Datos inválidos");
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
    !BASE64.test(c.nueva_clave_envuelta_contrasena)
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

// Suspende, bloquea o reactiva una cuenta. Solo para administradoras.
//
// Cuerpo: { accion: "suspender" | "bloquear" | "reactivar",
//           usuaria: <uuid>, dias?: 1..365, motivo?: texto }
//
// 1. Comprueba el token de quien llama con Supabase Auth (no confía en nada
//    que diga el cuerpo sobre quién es).
// 2. aplicar_suspension() revisa en la base de datos que sea administradora,
//    que la cuenta no sea de otra administradora ni la suya, guarda la
//    suspensión y lo anota en registro_admin.
// 3. Cierra (o reabre) el acceso en Supabase Auth: una cuenta suspendida no
//    puede iniciar sesión ni renovar su sesión. Mientras tanto, la base de
//    datos ya le impide escribir mensajes, pedir contactos o reportar.
//
// Esta función no lee mensajes ni evidencia de nadie: no podría (están
// cifrados de extremo a extremo) y no lo intenta.
import { createClient } from "npm:@supabase/supabase-js@2";

/** Cliente con la llave de servicio (solo existe dentro de la función). */
const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false } },
);

const UUID =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const ACCIONES = ["suspender", "bloquear", "reactivar"];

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

/** Errores de la base de datos que se pueden mostrar tal cual. */
const MOSTRABLES = new Set(["22023", "42501"]);

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return error("Método no permitido", 405);

  const token = (req.headers.get("authorization") ?? "")
    .replace(/^Bearer\s+/i, "");
  if (!token) return error("Inicia sesión", 401);
  const { data: quien, error: eToken } = await admin.auth.getUser(token);
  if (eToken || !quien?.user) return error("Inicia sesión", 401);

  const c = await req.json().catch(() => null);
  if (
    !c || !ACCIONES.includes(c.accion) || typeof c.usuaria !== "string" ||
    !UUID.test(c.usuaria) ||
    (c.dias !== undefined && c.dias !== null && !Number.isInteger(c.dias)) ||
    (c.motivo !== undefined && c.motivo !== null &&
      (typeof c.motivo !== "string" || c.motivo.length > 500))
  ) {
    return error("Datos inválidos");
  }

  const { data, error: eDb } = await admin.rpc("aplicar_suspension", {
    p_admin: quien.user.id,
    p_usuaria: c.usuaria,
    p_accion: c.accion,
    p_dias: c.accion === "suspender" ? c.dias : null,
    p_motivo: c.motivo ?? null,
  });
  if (eDb) {
    if (MOSTRABLES.has(eDb.code ?? "")) {
      return error(eDb.message, eDb.code === "42501" ? 403 : 400);
    }
    return error("No se pudo guardar el cambio", 500);
  }

  const duracion = c.accion === "suspender"
    ? `${c.dias * 24}h`
    : c.accion === "bloquear"
    ? "876000h" // 100 años: sin fecha de término
    : "none";
  const { error: eAuth } = await admin.auth.admin.updateUserById(c.usuaria, {
    ban_duration: duracion,
  });
  if (eAuth) {
    // El cambio ya quedó guardado (y la base de datos ya lo aplica). Repetir
    // la acción es seguro.
    return error(
      "Se guardó, pero no se pudo actualizar el inicio de sesión. Vuelve a intentarlo.",
      502,
    );
  }
  return respuesta({ ok: true, ...data });
});

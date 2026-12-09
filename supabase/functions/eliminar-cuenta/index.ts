// Elimina la cuenta de quien llama y todos sus datos del servidor.
//
// Google Play exige que una app que permite crear cuentas también permita
// eliminarlas desde la app. La app pide la contraseña antes de llamar y
// además inicia sesión de nuevo, así que el token es reciente.
//
// 1. Comprueba el token con Supabase Auth (no confía en nada del cuerpo).
// 2. Borra los audios de evidencia de su carpeta (evidencia/<id>/…).
// 3. Borra el usuario de Supabase Auth. Todo lo demás cae en cascada:
//    cuentas → identidades, contactos, solicitudes, bloqueos, miembros,
//    claves, mensajes, avisos, trayectos. Las sugerencias quedan sin autora
//    (on delete set null) y los reportes también.
import { createClient } from "npm:@supabase/supabase-js@2";

const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false } },
);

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

/** Borra todos los archivos bajo `carpeta` (en tandas de 100). */
async function vaciarCarpeta(bucket: string, carpeta: string) {
  for (let vuelta = 0; vuelta < 50; vuelta++) {
    const { data, error: e } = await admin.storage.from(bucket).list(carpeta, {
      limit: 100,
    });
    if (e) throw e;
    if (!data || data.length === 0) return;
    const rutas = data.map((o) => `${carpeta}/${o.name}`);
    const { error: eBorrar } = await admin.storage.from(bucket).remove(rutas);
    if (eBorrar) throw eBorrar;
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return error("Método no permitido", 405);

  const token = (req.headers.get("authorization") ?? "")
    .replace(/^Bearer\s+/i, "");
  if (!token) return error("Inicia sesión", 401);
  const { data: quien, error: eToken } = await admin.auth.getUser(token);
  if (eToken || !quien?.user) return error("Inicia sesión", 401);
  const id = quien.user.id;

  try {
    await vaciarCarpeta("evidencia", id);
  } catch (_) {
    return error("No se pudieron borrar tus audios. Vuelve a intentarlo.", 500);
  }

  const { error: eBorrar } = await admin.auth.admin.deleteUser(id);
  if (eBorrar) {
    return error("No se pudo eliminar la cuenta. Vuelve a intentarlo.", 500);
  }
  return respuesta({ ok: true });
});

import { createClient } from "npm:@supabase/supabase-js@2";

/** Cliente con la llave de servicio (solo existe dentro de la función). */
export const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false } },
);

/** Correo sintético: Supabase Auth lo exige, pero nunca recibe nada. */
export const correoSintetico = (usuario: string) =>
  `${usuario}@usuarios.app-segura.invalid`;

export const USUARIO = /^[a-z0-9._-]{3,32}$/;
export const HEX_32 = /^[0-9a-f]{64}$/;
export const BASE64 = /^[A-Za-z0-9+/]+={0,2}$/;

export const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

export function respuesta(cuerpo: unknown, estado = 200) {
  return new Response(JSON.stringify(cuerpo), {
    status: estado,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

export const error = (mensaje: string, estado = 400) =>
  respuesta({ error: mensaje }, estado);

/** SHA-256 de un hex de 32 bytes, en base64 (igual que hash_verificador). */
export async function sha256Base64(hex: string): Promise<string> {
  const bytes = new Uint8Array(hex.match(/../g)!.map((b) => parseInt(b, 16)));
  const h = new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));
  return btoa(String.fromCharCode(...h));
}

/** Comparación en tiempo constante. */
export function iguales(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}

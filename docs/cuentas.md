# Cuentas sin correo

La usuaria crea su cuenta solo con **usuario y contraseña**. Al crearla, la
app le muestra **6 palabras** (lista española de BIP39) que le permiten
recuperar la cuenta si olvida la contraseña. No se pide correo, teléfono ni
nombre real.

## Dónde está cada cosa

| Parte | Archivo |
|---|---|
| Criptografía (Argon2id, palabras, claves) | `rust/src/api/cuentas.rs` |
| Lista de 2048 palabras | `rust/src/api/palabras_es.txt`: BIP39 en español (original con SHA-256 `46846a5a…48c0b`) sin 162 palabras ofensivas o dolorosas |
| Palabras reemplazadas (solo se aceptan, nunca se muestran) | `rust/src/api/palabras_es_reemplazadas.txt` |
| Estado de la cuenta en la app | `lib/funciones/cuenta/repositorio_cuenta.dart` |
| Pantallas (crear, palabras, entrar, recuperar) | `lib/funciones/cuenta/pantallas_cuenta.dart` |
| Base de datos Supabase | `supabase/migrations/20261209000000_cuentas.sql` |
| Funciones Supabase | `supabase/functions/crear-cuenta`, `supabase/functions/recuperar-cuenta` |

## Cómo funciona

```
contraseña ──Argon2id(64 MiB, 3)──► 64 bytes ─┬─► clave de acceso  (va al servidor como "contraseña")
                                              └─► clave de envoltura ─┐
                                                                      ├─► abren la CLAVE DE CUENTA (32 bytes al azar)
6 palabras ──Argon2id(64 MiB, 3)──► 64 bytes ─┬─► clave de envoltura ─┘
                                              └─► verificador  (el servidor guarda solo su SHA-256)
```

- La **clave de cuenta** es aleatoria y se guarda cifrada dos veces
  (ChaCha20-Poly1305): con la contraseña y con las palabras. Con cualquiera de
  las dos se abre. Servirá para cifrar respaldos de contactos en el servidor.
- El servidor **nunca** recibe la contraseña ni las palabras: solo valores
  derivados con Argon2id. Aunque roben la base de datos, no pueden leer los
  datos cifrados.
- La sal de Argon2id se deriva del usuario (como hace Bitwarden con el
  correo). Así un teléfono nuevo puede iniciar sesión sin pedir nada antes al
  servidor.
- El cifrado está ligado al usuario: una clave envuelta no sirve en otra
  cuenta.
- Las palabras se aceptan con o sin tildes y en mayúsculas o minúsculas.

### ¿Son seguras 6 palabras?

6 palabras de 2048 = 66 bits de azar.

- **En línea** (contra el servidor): `recuperar-cuenta` bloquea tras 5 fallos
  con espera creciente (1, 2, 4… minutos, hasta 24 h). Es inalcanzable.
- **Sin conexión** (si roban los datos): cada intento cuesta una derivación
  Argon2id de 64 MiB. Recorrer la mitad de 2^66 combinaciones costaría miles
  de millones de años-GPU.

En un teléfono actual, cada derivación tarda unos 0,3–0,8 s (crear la cuenta
hace dos). En el servidor de pruebas, crear la cuenta tomó 0,2 s.

## Por qué Supabase (y qué cambia sin él)

| | Solo en el teléfono (hoy) | Con Supabase |
|---|---|---|
| Recuperar en el **mismo** teléfono | Sí | Sí |
| Recuperar en un **teléfono nuevo** | No (los datos se pierden con el teléfono) | Sí |
| Usuario único entre teléfonos | No aplica | Sí |
| Límite de intentos | En la app (se puede saltar con acceso al disco) | En el servidor |
| Datos personales guardados | Ninguno | Ninguno: usuario, claves cifradas y un hash |

La app funciona también sin servidor (si `urlSupabase` está vacía): guarda la cuenta cifrada en el teléfono. El
registro local tiene la misma forma que la tabla `cuentas`, así que conectar
Supabase solo cambia dónde se guarda.

### Sin correo en Supabase

Supabase Auth exige un correo. Cada cuenta usa uno sintético,
`<usuario>@usuarios.app-segura.invalid`. El dominio `.invalid` está reservado
(RFC 2606): nunca recibe correo. Las cuentas se crean desde la función
`crear-cuenta` con `email_confirm: true`, así que Supabase no envía nada, y el
registro público de Auth queda apagado (`enable_signup = false`).

Flujos con Supabase:

1. **Crear**: `crearCuenta` (Rust) → POST `crear-cuenta` con el registro y la
   clave de acceso → `signInWithPassword(correo sintético, clave de acceso)`.
2. **Entrar** (cualquier teléfono): `derivarDesdeContrasena` →
   `signInWithPassword` → leer su fila de `cuentas` → `abrirClaveCuenta`.
3. **Recuperar** (cualquier teléfono): `derivarDesdePalabras` → POST
   `recuperar-cuenta {usuario, verificador}` → `abrirClaveCuenta` con la
   clave envuelta que devuelve → `derivarDesdeContrasena(nueva)` +
   `envolverClaveCuenta` → POST `recuperar-cuenta` con la clave de acceso y
   la clave envuelta nuevas.

## Pendiente

- Probar contra el proyecto Supabase real (guía en `docs/supabase.md`).
- Botón "Cerrar sesión" y "Cambiar contraseña" en la app.
- Límite de creación de cuentas por IP en `crear-cuenta`.

## Sesión guardada

Al entrar (o crear la cuenta) la app recuerda la sesión: no vuelve a pedir la
contraseña al cerrarla y abrirla. Se guardan la clave de cuenta abierta y la
sesión de Supabase en el almacén seguro del sistema (Keystore / Keychain), en
`lib/funciones/cuenta/sesion_guardada.dart`. El menú de cuenta (ícono de
persona en la barra superior) tiene **Cerrar sesión**, que borra ambas.

Compromiso: quien tenga el teléfono desbloqueado puede abrir la app. Más
adelante se puede pedir huella o PIN al abrirla.

## Palabras ofensivas quitadas

Se revisaron las 2048 palabras y se reemplazaron 162 que podían ofender o
doler (violencia, abuso, temas sexuales, insultos, críticas al cuerpo,
enfermedad, muerte, drogas, delitos), por ejemplo *aborto*, *acoso* o
*gordo*. Cada una se cambió por una palabra neutra en **el mismo lugar**
(flores, frutas, naturaleza, objetos), así que siguen siendo 2048 palabras y
66 bits. Las nuevas cumplen la regla de BIP39: las 4 primeras letras no se
repiten.

Las cuentas creadas antes no se ven afectadas: lo que se deriva con Argon2id
son las posiciones de las palabras, no el texto, y las palabras antiguas se
siguen aceptando al recuperar (valen lo mismo que la nueva en su lugar).

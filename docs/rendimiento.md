# Rendimiento

Medido el 9 de diciembre de 2026 en una computadora Linux (Xeon 2.1 GHz). En un
teléfono los números absolutos cambian, pero las proporciones se mantienen.

## Cómo medir

```bash
# Lógica Rust pura (criterion)
cd rust && cargo bench

# Costo de cruzar el puente Dart ↔ Rust
cd rust && cargo build --release && cd ..
flutter test test/rendimiento --run-skipped
```

## Núcleo Rust (`cargo bench`, perfil release)

| Función | Antes | Con LTO + codegen-units=1 |
|---|---:|---:|
| `crear_alerta_sos` (5 contactos) | 0,70 µs | 0,56 µs |
| `validar_contacto` | 0,18 µs | 0,13 µs |
| `normalizar_telefono` | 0,14 µs | 0,12 µs |
| `distancia_metros` | 24 ns | 23 ns |
| `fuera_de_ruta` (1.000 puntos) | 17 µs | 16 µs |
| `cifrar` 4 KB | 5,7 µs | 5,5 µs |
| SHA-256 de evidencia | 1,2 GiB/s | 1,2 GiB/s |

Tamaño de `libnucleo_seguro.so`: 1.104 KB → 700 KB (−37 %). Frente al binario
sin símbolos que ya genera Android, la ganancia neta del LTO es ≈ 7 %.
`opt-level = "s"` o `"z"` no achican más (705 KB / 718 KB), así que se deja `3`.

## Puente Dart ↔ Rust (`flutter test test/rendimiento --run-skipped`)

| Llamada | Antes | Ahora |
|---|---:|---:|
| sync, llamada vacía | ≈ 10 µs | ≈ 10 µs |
| sync `crearAlertaSos` | 9 µs | 9 µs |
| `generarClave` | 133 µs (async) | 5 µs (sync) |
| `cifrar` 1 KB | 141 µs (async) | 11 µs (sync) |
| `descifrar` 1 KB | 127 µs (async) | 11 µs (sync) |
| Huella de evidencia 1 MB | 2,5 ms (copiando bytes) | 1,2 ms (desde la ruta) |

## Conclusiones

- La lógica Rust tarda menos de 1 µs; lo que se nota es el puente y, sobre
  todo, el sistema operativo (GPS, Keychain/Keystore, SMS).
- Las llamadas `async` cuestan ≈ 125 µs por el salto a otro hilo. Por eso
  `cifrar`, `descifrar` y `generar_clave` (datos de pocos KB) son `sync`.
  Lo que puede tardar milisegundos o más (leer archivos) sigue `async`.
- La evidencia se registra con `registrar_evidencia_archivo(ruta)`: Rust lee
  el archivo en bloques de 256 KB. No se copia a Dart ni cruza el puente, y
  la memoria usada no depende del tamaño (antes un video de 100 MB ocupaba
  100 MB extra).
- No enviar listas que crecen por el puente en cada redibujo: la distancia
  del trayecto se acumula punto a punto con `distanciaMetros`.
- Se mantiene `panic = "unwind"`: flutter_rust_bridge convierte un panic en
  una excepción de Dart; con `abort` la app se cerraría.

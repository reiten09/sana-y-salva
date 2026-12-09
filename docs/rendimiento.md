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

## Puente Dart ↔ Rust (`flutter test test/rendimiento`)

| Llamada | Tiempo total por llamada |
|---|---:|
| sync, llamada vacía | ≈ 5–10 µs |
| sync `crearAlertaSos` | 9 µs |
| sync `fueraDeRuta` (1.000 puntos) | 92 µs |
| async `cifrar` / `descifrar` 1 KB | 125–140 µs |
| async `registrarEvidencia` 1 MB | 2,5 ms |

## Conclusiones

- La lógica Rust tarda menos de 1 µs; lo que se nota es el puente y, sobre
  todo, el sistema operativo (GPS, Keychain/Keystore, SMS).
- Las llamadas `async` cuestan ≈ 125 µs por el salto a otro hilo, 40 veces
  más que el trabajo de cifrar 1 KB. Para datos pequeños conviene `sync`.
- `registrarEvidencia` copia el archivo entero de Dart a Rust: para un video
  de 100 MB son ≈ 250 ms y 100 MB extra de memoria. Mejor pasar la ruta del
  archivo y calcular la huella en Rust leyendo por partes.
- Se mantiene `panic = "unwind"`: flutter_rust_bridge convierte un panic en
  una excepción de Dart; con `abort` la app se cerraría.

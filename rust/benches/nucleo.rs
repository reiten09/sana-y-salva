//! Benchmarks del núcleo. Ejecutar con: `cargo bench`
//!
//! Miden el costo de la lógica Rust (sin contar el puente con Dart).

use criterion::{black_box, criterion_group, criterion_main, BenchmarkId, Criterion, Throughput};
use nucleo_seguro::api::{
    cifrado::{cifrar, descifrar, generar_clave},
    contactos::{normalizar_telefono, validar_contacto, ContactoConfianza},
    evidencia::{registrar_evidencia, registrar_evidencia_archivo, TipoEvidencia},
    sos::crear_alerta_sos,
    ubicacion::{distancia_metros, fuera_de_ruta, PuntoGeo},
};

fn punto(i: usize) -> PuntoGeo {
    PuntoGeo {
        latitud: -33.4489 + i as f64 * 0.0001,
        longitud: -70.6693 + i as f64 * 0.0001,
        marca_tiempo_ms: 0,
    }
}

fn contactos(n: usize) -> Vec<ContactoConfianza> {
    (0..n)
        .map(|i| ContactoConfianza {
            id: i.to_string(),
            nombre: format!("Contacto {i}"),
            telefono: format!("+5691234567{i}"),
            avisar_en_sos: i % 2 == 0,
            ver_ruta: true,
        })
        .collect()
}

fn bench_sos(c: &mut Criterion) {
    let cs = contactos(5);
    c.bench_function("crear_alerta_sos (5 contactos)", |b| {
        b.iter(|| crear_alerta_sos(black_box("Ana".into()), Some(punto(0)), black_box(cs.clone())))
    });
    c.bench_function("normalizar_telefono", |b| {
        b.iter(|| normalizar_telefono(black_box("9 1234 5678".into())))
    });
    c.bench_function("validar_contacto", |b| {
        b.iter(|| validar_contacto(black_box(cs[0].clone())))
    });
}

fn bench_ubicacion(c: &mut Criterion) {
    c.bench_function("distancia_metros", |b| {
        b.iter(|| distancia_metros(black_box(punto(0)), black_box(punto(1))))
    });
    let mut g = c.benchmark_group("fuera_de_ruta");
    for n in [100usize, 1_000, 10_000] {
        let ruta: Vec<_> = (0..n).map(punto).collect();
        // Posición lejos de la ruta: obliga a recorrerla entera (peor caso).
        let lejos = PuntoGeo { latitud: -34.0, longitud: -71.0, marca_tiempo_ms: 0 };
        g.throughput(Throughput::Elements(n as u64));
        g.bench_with_input(BenchmarkId::from_parameter(n), &ruta, |b, r| {
            b.iter(|| fuera_de_ruta(black_box(lejos), r.clone(), 50.0))
        });
    }
    g.finish();
}

fn bench_cifrado(c: &mut Criterion) {
    let clave = generar_clave().unwrap();
    c.bench_function("generar_clave", |b| b.iter(generar_clave));
    let mut g = c.benchmark_group("cifrado");
    for n in [256usize, 4 * 1024, 64 * 1024] {
        let datos = vec![7u8; n];
        let cifrado = cifrar(clave.clone(), datos.clone()).unwrap();
        g.throughput(Throughput::Bytes(n as u64));
        g.bench_with_input(BenchmarkId::new("cifrar", n), &datos, |b, d| {
            b.iter(|| cifrar(clave.clone(), d.clone()))
        });
        g.bench_with_input(BenchmarkId::new("descifrar", n), &cifrado, |b, m| {
            b.iter(|| descifrar(clave.clone(), m.clone()))
        });
    }
    g.finish();
}


fn bench_evidencia(c: &mut Criterion) {
    let mut g = c.benchmark_group("registrar_evidencia");
    g.sample_size(20);
    for mb in [1usize, 16] {
        let datos = vec![3u8; mb * 1024 * 1024];
        g.throughput(Throughput::Bytes(datos.len() as u64));
        g.bench_with_input(BenchmarkId::from_parameter(format!("{mb}MB")), &datos, |b, d| {
            b.iter(|| registrar_evidencia(TipoEvidencia::Audio, d.clone(), 0))
        });
        let ruta = std::env::temp_dir().join(format!("bench_evidencia_{mb}.bin"));
        std::fs::write(&ruta, &datos).unwrap();
        let ruta = ruta.to_string_lossy().into_owned();
        g.bench_with_input(BenchmarkId::new("archivo", format!("{mb}MB")), &ruta, |b, r| {
            b.iter(|| registrar_evidencia_archivo(TipoEvidencia::Audio, r.clone(), 0).unwrap())
        });
    }
    g.finish();
}

criterion_group!(benches, bench_sos, bench_ubicacion, bench_cifrado, bench_evidencia);
criterion_main!(benches);

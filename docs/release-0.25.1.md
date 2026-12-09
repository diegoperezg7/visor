# Visor 0.25.1 · Capturas y Chrome

- Capturas abre el carrusel en la más reciente. Al llegar una nueva, vuelve al borde izquierdo, aunque previamente estuvieras desplazado. Un refresco sin cambios no te saca del historial; Bandeja e Historial conservan su propio desplazamiento.
- Mientras Chrome está en primer plano, las expansiones automáticas son solo laterales. Si no caben, no ocupan parte de la página. El panel completo sigue disponible pulsando el centro del notch o mediante su atajo. El arrastre deliberado al panel sigue funcionando.

## Comprobar antes de firmar

1. Con capturas ficticias, abre el panel, desplázate a la derecha y reábrelo. Desplázate de nuevo y añade una captura. En ambos casos comprueba que la última queda a la izquierda; arrastra esa tarjeta y verifica el archivo de origen. Comprueba que Bandeja conserva su posición.
2. En Chrome, pasa el ratón por el notch y provoca avisos con la barra de menús poco despejada. No deben bajar sobre la página. Pulsa el centro, usa el atajo y prueba un arrastre explícito. Repite con otra app activa para descartar regresiones.
3. En el Mac de firma, ejecuta las pruebas de la app y el flujo habitual de `scripts/release.sh` con el Developer ID y el perfil de notarización ya configurados. Usa la clave EdDSA existente de Sparkle: cambiarla rompería la actualización desde 0.25.0. No exportes ni escribas claves en el repositorio.
4. Publica como release estable solo después de comprobar el DMG firmado y notarizado y el `appcast.xml` de la misma compilación (0.25.1, build 37). Deben publicarse juntos. Verifica los dos assets y el enlace del canal de actualizaciones de Visor.

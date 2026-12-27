# Instalar Obdoctor en tu iPhone

Mientras no haya cuenta del Apple Developer Program, la app se instala con el `.ipa` que compila GitHub,
firmado en tu PC con tu cuenta de Apple.

## Qué necesitas
- Un iPhone con iOS 26 o posterior.
- Este PC con Windows y un cable.
- Una cuenta de Apple. Sirve la gratuita.
- Para leer un coche, un adaptador ELM327 **Bluetooth LE** (también llamado Bluetooth 4.0) o **Wi-Fi**.
  Los de Bluetooth clásico no funcionan con el iPhone. Sin adaptador puedes usar el coche de demostración.
- Para el asistente, además, un iPhone con Apple Intelligence (15 Pro, o 16 y posteriores) con la función
  activada.

## 1. Descargar el .ipa
1. Entra en GitHub con tu cuenta y abre `github.com/adperem/obdoctor`, pestaña **Actions**.
2. Abre la última ejecución de **CI** en `master` que esté en verde.
3. Abajo, en **Artifacts**, descarga **Obdoctor-sin-firmar**. Es un zip: descomprímelo y dentro está
   `Obdoctor.ipa`.

El artefacto se borra a los 90 días. Para generar otro: **Actions**, **CI**, **Run workflow**.

## 2. Instalarlo con Sideloadly
[Sideloadly](https://sideloadly.io) es una herramienta de terceros: firma la app con tu cuenta de Apple, así
que le das tu correo y tu contraseña. Si no quieres darle los de tu cuenta principal, crea otra solo para esto.

1. Instala iTunes e iCloud **desde la web de Apple**. Si tienes las versiones de Microsoft Store,
   desinstálalas antes. Sideloadly no funciona con ellas.
2. Instala Sideloadly, conecta el iPhone por cable y pulsa **Confiar** en el iPhone.
3. Arrastra `Obdoctor.ipa` a Sideloadly, escribe tu cuenta de Apple y pulsa **Start**.
4. En el iPhone: **Ajustes, Privacidad y seguridad, Modo de desarrollador**, actívalo y reinicia.
5. En **Ajustes, General, VPN y gestión de dispositivos**, pulsa en tu cuenta y en **Confiar**.

## Lo que conviene saber
- Con una cuenta gratuita la app **caduca a los 7 días**: se vuelve a instalar igual, o activas en
  Sideloadly la renovación automática. Instalando encima con la misma cuenta se conservan los datos; si
  desinstalas la app, se pierden.
- Con el Apple Developer Program (99 dólares al año) se puede repartir por TestFlight, sin esta renovación
  semanal de 7 días.
- Esta compilación lleva **todo Pro incluido** y no cobra nada.
- El repositorio es público: cualquiera con cuenta de GitHub puede descargar el mismo `.ipa`.

## Primer uso
1. Abre la app y prueba **Tengo un testigo encendido**, **Probar sin adaptador**.
2. Con el adaptador: enchúfalo en el conector OBD-II (debajo del volante), pon el contacto y elige
   **Adaptador Bluetooth** o **Adaptador Wi-Fi**. Por Wi-Fi, conecta antes el iPhone a la red del adaptador.
3. Desenchúfalo al terminar.

La app no se ha probado todavía con un adaptador ni un coche reales, y nadie de taller ha revisado las
fichas. Ante una avería, la última palabra es del taller.

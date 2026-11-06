# Días de banda (Polar H10 en vida libre)

En vida libre, la referencia de frecuencia cardiaca es la banda de pecho (Polar H10). En lugar de una hora al azar cada día (un aviso más, que a menudo pilla al participante fuera de casa), el participante la lleva **todo el día en dos días que sortea la app**: uno laborable y otro de fin de semana. Como los días salen al azar y no los elige la persona, la referencia sigue siendo una muestra al azar de la semana (se pondera 5/7 y 2/7 para escalarla a la semana).

## Para el equipo del estudio

Menú → **Ajustes del estudio** → **Días de banda (Polar H10)**.

- Al activarlo, la app sortea los dos días dentro de los 7 días de vida libre, que empiezan **mañana** (el día siguiente a la visita del Día 0). Hazlo en la visita, con el participante delante, y dile qué días le han tocado.
- **Volver a sortear** borra el sorteo y sortea otra vez (solo en la visita: después, el sorteo debe quedarse).
- El resumen muestra los dos días y, si alguno se cambió, el día que salió en el sorteo.

## Para el participante

- **Recordatorios:** tres por día de banda: la víspera a las 21:00 («Mañana toca la banda de pecho»), la mañana a las 08:00 («Hoy toca la banda de pecho») y a las 23:00 «Al acostarte, termina la banda». No hay más avisos de la banda.
- La primera vez, la pantalla de la banda muestra un botón grande «Buscar y conectar la banda».
- **Cambiar un día:** en la tarjeta de la pantalla principal → **Cambiar**. Cada día se puede cambiar **una vez**, por otro día del mismo tipo (laborable por laborable, fin de semana por fin de semana), a partir de mañana. La app pide el motivo y guarda el día original.
- **El día de banda:** la tarjeta «Hoy toca la banda de pecho» abre la pantalla para conectarla (la primera vez, **Buscar la banda**; después, **Conectar mi banda**). La banda se lleva desde que se levanta hasta que se acuesta (fuera solo para ducharse) y, al acostarse, **Terminar al acostarme**.

## Qué se graba

Solo el pulso y los intervalos RR (servicio estándar de frecuencia cardiaca por Bluetooth), que ocupan poco: el ECG y el acelerómetro de la H10 pierden paquetes si el móvil está lejos (prueba del 02/11/2026: 27 % del acelerómetro).

- Un archivo por día en la carpeta `banda` de la app: `banda_<participante>_<AAAAMMDD>.csv`, con columnas `time_local` (hora local con su diferencia con UTC), `bpm` y `rr_ms` (intervalos RR en ms separados por `;`).
- Se escribe cada 30 s. Si la banda se desconecta (el móvil se queda lejos), la app vuelve a intentarlo cada 30 s.
- En Android, mientras se graba hay un servicio en primer plano (`StrapRecordingService.kt`, tipo `connectedDevice`) con una notificación fija «Grabando la banda de pecho», para que la grabación siga con la pantalla apagada y la app en segundo plano.
- **Guardar los archivos de la banda en Descargas** (en la pantalla de la banda) los copia a `Download/healthy_tracker` para pasarlos por cable.

## Pendiente de comprobar en el piloto

- Que la grabación aguanta 13-16 h con la pantalla apagada en los móviles de los participantes (ahorro de batería de cada marca) y cuánta batería del móvil gasta.
- La memoria interna de la H10 como respaldo cuando el móvil se queda lejos (grabación interna del Polar SDK): no está en esta versión.
- Los archivos de la banda aún no van en el envío a Google Drive ni en el archivo de registros.

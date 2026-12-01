part of 'example_library.dart';

const _exampleCourses = <_ExampleCourse>[
  (
    name: 'Sistemas Operativos',
    color: 0xFFA5C5E5,
    notes: [
      (
        topic: 'Fundamentos y arquitectura',
        createdOn: '2026-08-01',
        updatedOn: '2026-08-24',
        media: _ExampleMedia.none,
        content: r'''
01/08/2026
## Introducción a los sistemas operativos

profe dibujó app arriba, SO al medio y hardware abajo. Las apps piden abrir archivo o reservar memoria con **llamadas al sistema**. El kernel se encarga de lo que necesita permiso. El shell sirve para dar comandos, kernel y shell son cosas distintas.

04/08/2026
## Funciones del sistema operativo

- reparte CPU. un programa puede estar esperando disco y el SO deja avanzar a otro.
- administra memoria de los procesos, archivos y dispositivos.
- lleva permisos, un usuario normal no puede leer todo lo del otro.

Caso anotado: si la app quiere imprimir, manda el trabajo a una cola. El SO coordina turnos y usa el controlador de la impresora. A la app le basta pedir la operación.

10/08/2026
## Arquitectura de computadoras

### CPU, memoria y entrada/salida

CPU ejecuta instrucciones, memoria principal conserva las instrucciones y datos usados en ese momento. GPU, disco y periféricos tienen sus propios controladores. Interrupción = aviso para atender evento, por ej. cuando el disco acabó de leer.

### Modos de ejecución

Modo usuario con instrucciones limitadas, modo kernel con acceso privilegiado. Cambio al pedir una operación del sistema. Revisar diferencia entre entrar al kernel y cambiar de proceso, no son la misma cosa.

17/08/2026
## Taxonomía de Flynn

Se clasifica por **flujos de instrucciones y datos**, contarlos por separado.

- SISD: un flujo de instrucciones trabaja sobre un flujo de datos. ejemplo simple, procesador escalar con un hilo.
- SIMD: misma instrucción aplicada a varios datos. Sumar dos vectores de golpe en vez de ir elemento por elemento.
- MISD: distintas instrucciones con el mismo flujo de datos. es raro. Profe puso varias comprobaciones diferentes sobre la misma lectura de sensor como ejemplo para pensar.
- MIMD: distintos núcleos ejecutan flujos de instrucciones sobre datos distintos. Un núcleo procesa audio mientras otro calcula otra tarea.

24/08/2026
## Taxonomía de Flynn y gestión de memoria

Flynn no te dice por sí solo cómo se comparte la memoria. En MIMD puede haber núcleos sobre RAM compartida o equipos con memoria propia que se envían mensajes. Si comparten dato y cambian al mismo tiempo hay que coordinar acceso. En SIMD interesa que los datos estén acomodados para cargar el vector rápido. Pendiente repasar localidad.
''',
      ),
      (
        topic: 'Gestión de procesos y concurrencia',
        createdOn: '2026-09-10',
        updatedOn: '2026-09-29',
        media: _ExampleMedia.none,
        content: r'''
10/09/2026
## Procesos

profe dijo programa = archivo que está en el disco. Proceso = cuando ya lo ejecutas y tiene **PID**, memoria y estado. Si abro el mismo programa dos veces pueden salir dos PID. El SO les va dando ratitos de CPU.

Estados de la pizarra: listo → ejecutando → bloqueado (p. ej. espera lectura). Cuando llega el dato vuelve a listo, todavía tiene que esperar su turno. Si se acaba el turno de CPU también puede volver de ejecutar a listo.

10/09/2026
## Hilos

hilo = camino de ejecución dentro del proceso. los del mismo proceso comparten datos y heap, pero **cada uno con su pila** y su contador de instrucciones. Por eso dos hilos pueden tocar la misma variable sin copiarla. Y por eso sale el problema del contador de abajo.

ej del profe: app tiene un hilo para leer archivo y otro para atender la pantalla. Revisar cuándo conviene hilo vs proceso separado.

10/09/2026
## Gestión de procesos en Linux

- ps -ef para ver PID y PPID. top muestra quién está ocupando CPU en ese momento.
- fork() al padre le devuelve PID del hijo, al hijo le da 0. Con exec se cambia el programa que está corriendo en ese proceso.
- waitpid() recoge cómo terminó el hijo. Si el hijo ya acabó y el padre nunca recogió ese estado puede quedar zombie (ya no está ejecutando).

15/09/2026
## Señales en Linux

Ctrl+C manda **SIGINT** al grupo que está en primer plano. SIGTERM pide terminar y el proceso puede atenderlo para cerrar bien. SIGKILL termina directo, no lo puedes capturar.

ojo con el nombre del comando, kill manda señales. Primero probar kill -TERM PID cuando hicimos la práctica. sigaction() sirve para configurar qué se hace al llegar una señal. No meter cualquier función en el manejador.

15/09/2026
## Concurrencia de procesos

Concurrente: varias tareas avanzan en el mismo intervalo. Una sola CPU puede turnarlas. Paralelo es literalmente ejecutar a la vez, p. ej. en dos núcleos.

Prueba en clase: contador en 20. Hilo A lee 20 y se pausa, B también lee 20; los dos escriben 21. debería quedar 22. **Carrera** porque depende del orden.

18/09/2026
## Exclusión mutua

Un mutex es como la llave para entrar a la parte que toca el dato compartido. El que toma la llave libera al salir. Si los dos hilos usan mutex distintos para el mismo contador, no se estan coordinando.

pthread_mutex_lock(&m); luego contador++; al final pthread_mutex_unlock(&m);

18/09/2026
## Sección crítica

Parte donde se lee o cambia el dato compartido. En el contador es **leer, sumar y escribir** todo junto, no solo proteger la asignación final. En el búfer también hay que proteger la posición de lectura/escritura.

Nota práctica: si hay return por error dentro, igual liberar antes de salir. Revisar qué instrucciones sí necesitan estar bajo el lock.

22/09/2026
## Sincronización de procesos e hilos

exclusión es quién entra; sincronizar también puede ser **cuándo avanza**. Ej. el consumidor espera hasta que haya algo, no tiene sentido dejarlo dar vueltas preguntando cada rato.

pthread_join() espera que acabe un hilo. En la práctica poner el join antes de imprimir total. Si el otro todavía ejecuta, ese total es a medias.

22/09/2026
## Semáforos POSIX

Idea: contador de permisos. Con 3 permisos pasan hasta 3 tareas. Si ya no queda, la siguiente espera. Sirve para contar cupos o avisar que hay trabajo.

### Inicialización

sem_init(&libres, 0, N); el 0 acá es para compartir entre hilos del mismo proceso. N = número de huecos iniciales.

### Espera y liberación

sem_wait(&libres) toma un permiso si hay, si no se bloquea. sem_post(&libres) devuelve uno y puede despertar a alguien que espera. Revisar el retorno de wait, en Linux una señal puede interrumpirlo.

### Destrucción

sem_destroy(&libres) cuando los hilos terminaron y ya nadie lo está usando. No destruir mientras uno sigue esperando.

26/09/2026
## Operaciones atómicas

Atómica = la operación se observa como una sola. contador++ común en C no tiene esa garantía si comparten contador entre hilos. En el ejemplo usamos atomic_fetch_add(&total, 1) con contador atómico.

Si hay que mantener varias cosas juntas (el dato y el índice, ej.) hacer un incremento atómico solo no arregla todo. Tampoco basta poner volatile, dijo el profe.

29/09/2026
## Productor-consumidor

Productor mete datos y consumidor los saca. Búfer circular de N lugares. Si se llena espera productor, si está vacío espera consumidor. Cuando el índice llega al último lugar, la siguiente posición vuelve a 0.

De la pizarra, ocupación siempre entre 0 y N:

$$0 \leq \mathrm{ocupados} \leq N$$

29/09/2026
## Semáforos y mutex en el búfer

- arrancar libres=N y llenos=0. **m** para tocar arreglo e índices.
- productor espera libres, toma m, guarda dato, suelta m, avisa en llenos.
- consumidor espera llenos, toma m, retira dato, suelta m, avisa en libres.

me equivoqué en práctica, hice wait con el mutex tomado. Si el búfer está vacío, el consumidor se queda esperando y el productor no puede tomar m para meter el dato. Esperar el permiso primero.

29/09/2026
## Práctica en C con pthread

Crear un hilo productor y otro consumidor. pthread_create recibe la variable del hilo, atributos, función y argumento. La función recibe void* y devuelve void*. Para la practica usamos un total fijo de elementos en ambos para que terminen.

pthread_create(&prod, NULL, producir, &datos);
pthread_create(&cons, NULL, consumir, &datos);
pthread_join(prod, NULL);
pthread_join(cons, NULL);

Compilar con gcc buffer.c -pthread -o buffer. Probar N=1 para ver más rápido si el orden de espera está mal. Revisar retornos de create y join en la versión final y destruir el mutex y semáforos después de terminar los hilos.
''',
      ),
      (
        topic: 'Memoria, asignación y reemplazo de páginas',
        createdOn: '2026-10-12',
        updatedOn: '2026-11-19',
        media: _ExampleMedia.none,
        content: r'''
12/10/2026
## Gestión de memoria

Cuando abro programas el SO reserva y protege espacio para cada uno. Puede recuperar la memoria cuando terminan. Una dirección virtual de un proceso puede tener el mismo número que una de otro y apuntar a otro lugar fisico.

### Tipos y jerarquía

- registros y caché cerca de CPU, poco espacio y rápido. La caché guarda copias de lo que se espera usar pronto.
- RAM: principal de trabajo, más grande que la caché y volátil. ROM o memoria no volátil para guardar firmware.
- almacenamiento secundario: SSD/disco, más lento que RAM y conserva datos apagado. Cargar un programa es traer partes desde almacenamiento.
- virtual: espacio de direcciones que ve el proceso. algunas páginas pueden estar respaldadas por archivo o swap y no encontrarse en RAM.

16/10/2026
## Memoria virtual y paginación

MMU traduce dirección virtual a física. La página virtual y el marco físico tienen el mismo tamaño. La tabla indica dónde está la página. Un **fallo de página** puede ocurrir si la página válida todavía no está en RAM, el SO trae el contenido y vuelve a intentar. Una dirección no válida es otro caso.

4 KiB por página en ejercicio. dirección 8196 = página 2, desplazamiento 4. El offset se mantiene al traducir.

23/10/2026
## Asignación contigua y bloques libres

Proceso necesita un tramo seguido en esta práctica (modelo simplificado). Lista con inicio y tamaño de cada hueco. Si hay 20 + 30 libres separados, no entra un proceso de 40. Eso es **fragmentación externa**. Al liberar un bloque juntar los huecos de al lado si son vecinos.

28/10/2026
## Algoritmos de asignación de memoria

Huecos del ejercicio en orden: 80, 35, 60 KiB. Piden 32.

- **First-Fit** empieza del inicio, toma 80 porque es el primero suficiente. rápido si encuentra pronto.
- **Next-Fit** arranca donde se quedó y recorre circular. si el cursor está en 35, usa 35.
- **Best-Fit** busca el más chico que alcance, 35. desperdicia poco en esa elección, puede dejar muchos huequitos.
- **Worst-Fit** elige 80, deja resto grande, pero usa el hueco que podía servir a un pedido mayor.
- **Quick-Fit** guarda listas por tamaños comunes. rápido para tamaños previstos, cuesta mantener listas y juntar libres.

### Simulación en C

struct Bloque con inicio, tamaño y estado. Al asignar dividir si sobra espacio. Probar la misma secuencia de pedidos y liberaciones en Linux para comparar qué queda libre, hueco mayor y cuántos pedidos se rechazan. No comparar solo memoria libre total.

09/11/2026
## Sustitución de páginas

Al llegar un fallo y estar los marcos llenos, se elige una página para sacar. Si está modificada y hay que preservar el contenido, guardar primero. Despues cargar la nueva y actualizar la tabla. No confundir elegir víctima con elegir hueco contiguo.

### FIFO, LRU, reloj y óptimo

- FIFO: sale la que entró primero. fácil con cola. Puede sacar una que aún se usa mucho.
- LRU: la que hace más que no se usa. capturar uso exacto cuesta; reloj aproxima con bit de referencia.
- Reloj: giro por cada marco. si bit en 1, bajarlo y seguir. elegir el primero que encuentro en 0.
- Óptimo: sacar la que se usará más tarde (o nunca). Solo para comparar si conozco la secuencia.

19/11/2026
## Comparación de reemplazos

Ejemplo con 3 marcos y referencias 1, 2, 3, 1, 4, 1. Al pedir 4, FIFO saca 1, LRU saca 2. Al pedir 1 otra vez FIFO tiene fallo y LRU acierta. Para el informe repetir más secuencias con los mismos marcos. Contar fallos y mirar si la carga escribe mucho.
''',
      ),
    ],
  ),
  (
    name: 'Ingeniería Económica',
    color: 0xFFB7D7B0,
    notes: [
      (
        topic: 'Matemática financiera',
        createdOn: '2026-08-04',
        updatedOn: '2026-08-25',
        media: _ExampleMedia.none,
        content: r'''
04/08/2026
## Valor del dinero en el tiempo

S/ 100 hoy y S/ 100 en un año no son lo mismo. El **capital** es el monto inicial, interés es lo que se gana o paga por usarlo, tasa por periodo. Equivalentes si llevados a la misma fecha dan el mismo valor con la tasa del problema.

### Interés simple y compuesto

ej. 1000 a 10 % al año por dos años. simple gana 100 por año, VF=1200. compuesto el segundo año gana 110, sale 1210. Capitalizar es llevar adelante, descontar es regresar.

$$VF=VP(1+i)^n$$

### Flujo de caja y valor presente

Dibujar tiempo 0, 1, 2. Desde el lado del inversionista desembolso va abajo y cobro arriba. Mover cada flujo a 0 antes de sumar. n en la misma unidad que i, si i mensual usar meses.

14/08/2026
## Tasas nominales, efectivas y equivalentes

TNA 12 % capitalizable mensual: 1 % cada mes. TEA = (1.01)^12 - 1 = aprox 12.68 %, anotar como porcentaje al final. Si me dan 12 % **efectivo** al año sí despejo la tasa del mes con raíz doce.

### Vencida y anticipada

Vencida usa base al inicio y paga al fin. Descuento anticipado toma el valor al vencimiento como base, se cobra al inicio. Si d = 5 % por periodo entonces i = d/(1-d), aprox. 5.26 %.

### Préstamos y depósitos

Comparar ofertas en la misma frecuencia y con los cargos. En depósito mirar cuándo capitaliza y si retirar antes cambia el resultado. El ejercicio de la tienda da descuento si pago contado; sacar tasa implícita del saldo diferido.

25/08/2026
## Anualidades y series uniformes

Pagos iguales a intervalos iguales. **Vencida** paga al final del periodo, anticipada al principio. Diferida empieza después de una espera. Perpetuidad no acaba, con primer pago al fin del periodo VP=A/i si i>0.

### Cuota y valor presente

$$VP=A\frac{1-(1+i)^{-n}}{i}$$

Si piden cuota despejar A. Para anticipada multiplicar el factor de la vencida por (1+i). Para diferida anotar primero donde vale la fórmula y luego descontar hasta 0.

### Fondo de acumulación

Queremos juntar para cambiar máquina, depósito cada fin de mes. VF=A*((1+i)^n-1)/i. Si falta n o i, despejar cuando salga fácil o usar hoja de cálculo y comprobar el resultado. No redondear los factores antes del final.
''',
      ),
      (
        topic: 'Amortización y financiamiento',
        createdOn: '2026-09-16',
        updatedOn: '2026-10-02',
        media: _ExampleMedia.pdf,
        content: r'''
16/09/2026
## Operaciones de crédito y fundamentos de amortización

Saldo insoluto = lo que todavía debo de **capital**. La cuota que pago no baja toda la deuda, primero va el interés del periodo y el resto amortiza. En la tabla del profe había saldo inicial, interes, cuota, amortización y saldo final.

ej: debo S/ 1 000 y mi tasa es 2 % al mes. La primera cuota es S/ 220. Interés 20, al capital van 200, queda 800. Si el mes sig. pago la misma cuota, el interés sale 16 porque ya es sobre 800.

### Tasa efectiva del periodo

Si la tasa que me dan es anual efectiva y pago al mes, usar la mensual equivalente. No hacer TEA / 12. El profe puso la \(i\) en decimal para usar la potencia.

$$i_m=(1+\mathrm{TEA})^{1/12}-1$$

### Cronograma y cuotas extra

Saldo final = inicial menos principal pagado, pasa al mes sig. Si hay gracia mirar contrato: a veces pago solo interés y sigue el saldo, a veces no pago nada y el interés se suma. Un abono extra reduce capital; revisar si mantiene plazo o cuota.

23/09/2026
## Sistemas francés, alemán y americano

Mismo ejemplo para comparar: S/ 900, 1 % mensual, 3 cuotas. En todos buscar que saldo final sea cero.

- Francés: cuota constante mientras tasa y plazo no cambien. Primer interés S/ 9. Cada mes baja interés y sube la parte al capital.
- Alemán: amortizo 300 cada mes. Cuotas 309, 306, 303. Intereses 18 en total.
- Americano: solo intereses durante los primeros meses. En el último 900 + 9. Intereses total 27, revisar si al final tengo caja.

En Excel hacer saldo inicio → interés → cuota → capital → saldo final. Si por redondeo queda céntimo ajustar última cuota según reglas.

02/10/2026
## Evaluación de alternativas de financiamiento

Para comparar créditos apuntar monto neto que recibo, plazo y lo que sale cada mes. Un crédito con menor cuota puede costar más si lo pago mucho más tiempo. Comisiones y seguro van como salidas. **TCEA** es la tasa anual equivalente del flujo completo según los cargos aplicables.

### Prepago y refinanciamiento

Comparar lo que falta pagar desde hoy con cronograma nuevo, incluido costo de cambiar. Pagos viejos ya salieron. Para una cuota extra pedir saldo actualizado. Traer ambos flujos a hoy con igual tasa de comparación, no sumar montos de fechas distintas como si fueran iguales.
''',
      ),
      (
        topic: 'Evaluación de inversiones',
        createdOn: '2026-10-21',
        updatedOn: '2026-11-23',
        media: _ExampleMedia.diagrams,
        content: r'''
21/10/2026
## Flujos de caja de un proyecto

Proyecto de máquina: tiempo 0 paga equipo, instalación y capital de trabajo. Años sig. ingresos por lo vendido menos costos y gastos que realmente cambian. flujo **incremental** = con proyecto menos sin proyecto, no incluir estudios que ya pagamos.

### Flujo económico y financiero

Económico evalúa el proyecto antes de movimientos de deuda. Financiero para el dueño: considerar préstamo recibido, intereses y amortización según el análisis. No cambiar tasa de descuento sin mirar de quién es el flujo.

### Depreciación y cierre

Depreciación es gasto contable, puede bajar impuestos según caso, no sale efectivo por depreciar. Al final sumar venta neta del equipo y recuperación del capital de trabajo si toca. Poner horizonte de evaluación explícito.

04/11/2026
## Indicadores de rentabilidad

TMAR = mínimo exigido para ese riesgo y costo de oportunidad. VAN trae al presente todos los flujos. Si es positivo con esa tasa, agrega valor según las proyecciones.

$$VAN=-I_0+\sum_{t=1}^{n}\frac{F_t}{(1+i)^t}$$

TIR hace VAN=0. Duda resuelta: puede haber varias si el flujo cambia de signo varias veces. B/C compara VP beneficios con VP costos, revisar qué metimos en cada lado. Payback dice cuántos periodos demoro en recuperar, el simple ignora valor del tiempo y lo que pasa después.

23/11/2026
## Comparación, riesgo y sensibilidad

Si solo cabe una máquina, son alternativas excluyentes. Comparar VAN con mismos supuestos. Vidas diferentes: VAE transforma a valor anual; CAE para alternativas de mismo servicio y comparar costo anual, verificar hipótesis de reemplazo.

### Punto de equilibrio y escenarios

Caso de clase: costo fijo 3000, precio 50, variable 20 por unidad. punto de equilibrio = 3000/(50-20) = 100 unidades. Sensibilidad cambia un dato por vez, p. ej. precio. Escenarios cambian varios juntos, pesimista menor demanda y más costo. Dejar claro qué supuesto nos cambia la decisión.
''',
      ),
    ],
  ),
  (
    name: 'Gestión Estratégica de TI (GETI)',
    color: 0xFFC5AFE0,
    notes: [
      (
        topic: 'Diagnóstico y planificación estratégica',
        createdOn: '2026-08-06',
        updatedOn: '2026-08-28',
        media: _ExampleMedia.none,
        content: r'''
06/08/2026
## Estrategia organizacional y gobierno de TI

Misión = por qué existe hoy, visión = a dónde quiere llegar. Si objetivo es entregar en 24 h, dibujar cadena de valor: pedido → inventario → preparación → envío. TI puede quitar el doble registro, pero primero medir dónde se demora.

### Alineamiento y planes

Vertical: dirección decide meta, nivel táctico arma iniciativas, operativo ejecuta y reporta. Horizontal: ventas y almacén usan el mismo estado de pedido. El **PEN** pone objetivos del negocio. El **PETI** traduce a proyectos TI, responsables e indicadores.

### Gobierno y cambio

Quién decide, quién ejecuta y quién revisa. Comité aprueba prioridad e inversión, dueño del proceso define problema, TI diseña. avisar a equipos y capacitar con tareas reales, si no el sistema queda aparte del trabajo.

13/08/2026
## Diagnóstico integral y brechas tecnológicas

Entrevistar usuarios y ver proceso real, inventario de sistemas y conexión. Caso: reportes de stock tardíos. Causa encontrada: cada local guarda Excel y manda al cierre. Impacto: venden lo que ya no queda. **Brecha** entre stock confiable en 5 min y actualización de un día.

### FODA, madurez y riesgos

Fortalezas y debilidades internas; oportunidades y amenazas de afuera. Ej. técnicos con experiencia vs proveedor único. Madurez mirar si el proceso depende de una persona o hay reglas, métricas y mejora. Anotar controles de acceso, obligaciones sobre datos y riesgo de caídas antes de proponer compras.

28/08/2026
## Formulación y seguimiento del PETI

Objetivo negocio: menos pedidos anulados. TI: inventario visible entre sedes. Iniciativas: catálogo limpio antes de tablero, sincronización antes de alertas. Priorizar por impacto, costo, gente disponible y dependencias. La hoja de ruta pone hitos, responsables y cómo comunicar avances.

### Balanced Scorecard

Mapa de clase: capacitación → registro correcto → menos reclamos → menor costo. Medidas de clientes, procesos, aprendizaje y finanzas. KPI con base, meta, frecuencia y dueño, ej. anulados/pedidos al mes. Revisar cada trimestre si el PETI sigue apuntando al problema correcto.
''',
      ),
      (
        topic: 'Sistemas de información y analítica',
        createdOn: '2026-09-21',
        updatedOn: '2026-10-05',
        media: _ExampleMedia.none,
        content: r'''
21/09/2026
## Sistemas de Información Estratégica

El operativo registra lo de todos los días (venta, stock, pedido). Lo estratégico usa info de varias áreas para decidir qué cambiar. ej: comparar quiebres de stock por tienda y decidir cómo repartir inventario. Tener un tablero bonito no prueba que mejoró la decisión.

### ERP, CRM, SCM y BI

- ERP junta procesos como compras, inventario y contabilidad.
- CRM lleva atención y relación con clientes. SCM mira proveedores, abastecimiento y cadena de entrega.
- BI cruza datos para analizar. Si ventas y almacén llaman distinto al mismo producto, revisar códigos antes de comparar.

Medir tiempo de reposición y pedidos incompletos antes y después. revisar si la temporada cambió, puede afectar los números.

### Impacto y ventaja competitiva

Caso A repone por historial de cada tienda, caso B sigue hoja general. Comparar disponibilidad y costo de inventario, no solo número de pantallas. La ventaja sería decidir antes y evitar ventas perdidas con datos compartidos. Ver quién actúa al recibir cada alerta.

28/09/2026
## Modelado funcional y arquitectura de datos del SIE

Primero la decisión: qué local reponer hoy. Quién: gerente de abastecimiento. Salida: faltantes por prioridad. Fuentes: pedidos y stock en ERP SAP, entregas de logística, costos de finanzas. En planta SCADA aporta mediciones; también se puede usar datos externos de demanda.

### ETL, ELT y calidad

ETL transforma antes de cargar al repositorio; ELT carga datos y transforma después. Alinear códigos y unidad de medida. Guardar fuente, hora de corte y regla de transformación. Si falta dato mostrarlo como faltante, cero significa otra cosa. Fuentes → preparación → repositorio → análisis → tablero → acción.

05/10/2026
## Analítica y apoyo a decisiones

Descriptiva qué pasó. Diagnóstica por qué o qué hipótesis explica. Predictiva estima qué puede pasar; modelo de ML necesita datos y evaluación. Prescriptiva compara qué hacer con restricciones. Profe: predicción de falta de stock no decide sola qué local recibe primero.

### Escenarios, indicadores y prioridades

Simular demanda alta y retraso proveedor, pesar costo, tiempo y riesgo en matriz. Tablero con margen para ventas, flujo y liquidez para finanzas, días de inventario para compras. Para transición energética comparar energía por unidad, emisiones estimadas y costo, anotar de dónde salió cada valor.
''',
      ),
      (
        topic: 'Infraestructura, seguridad e implementación',
        createdOn: '2026-10-24',
        updatedOn: '2026-11-25',
        media: _ExampleMedia.none,
        content: r'''
24/10/2026
## Infraestructura y arquitectura tecnológica

Dimensionar con usuarios concurrentes, datos por mes, crecimiento, retención y tiempo de respuesta. Separar cómputo, BD y almacenamiento. Probar carga antes de comprar por catálogo. Un piloto no tiene el pico de toda la empresa.

### Local, nube e híbrida

Local controlamos equipos, toca operarlos. En nube se escala según demanda pero revisar costos de salida y recuperación. Híbrida: mantener planta local e integrar análisis de varias sedes. Virtualizar separa cargas en un equipo; escalar vertical = más recursos a un nodo, horizontal = sumar nodos.

### Redes e integración

LAN dentro de sede, WAN conecta sedes. Enlace alterno probar que toma el tráfico si se cae el principal. Acceso remoto autenticado y permisos por rol. ERP y analítica comparten datos con interfaces definidas, IA con acceso acotado y pruebas separadas de producción.

06/11/2026
## Ciberseguridad, continuidad y servicios de TI

Identificar activos, riesgo y dueño del control. MFA y permisos mínimos. Cifrado en tránsito y almacenamiento, gestionar claves aparte. Protección de apps también validar sesión y actualizar. En planta separar TI/OT y vigilar eventos, permisos y cambios, respetar que parar máquina afecta producción.

### Respaldo y recuperación

Alta disponibilidad reduce cortes pero no sustituye respaldo. RPO cuánto dato puedo perder; RTO cuánto tiempo puedo estar caído. Caso pedido: regresar en 2 h y perder máx. 15 min. Probar restauración y documentar turnos. Servicio normal e incidente requieren responsables distintos si así escala.

25/11/2026
## Despliegue y mejora del PETI

Piloto en una sede, revisar datos y capacitación, luego olas por dependencias. Evaluar técnica (rendimiento), financiera (costo y beneficios) y operativa (apoyo y cambio). KPI productividad, costos, nivel de servicio y adopción. Auditar fuente y contrastar resultado con base. Si cambios de negocio, actualizar PETI y SIE, registrar por qué.
''',
      ),
    ],
  ),
  (
    name: 'Desarrollo de Software II',
    color: 0xFFE5CCA5,
    notes: [
      (
        topic: 'Fundamentos de Dart e interfaces Flutter',
        createdOn: '2026-08-09',
        updatedOn: '2026-08-29',
        media: _ExampleMedia.none,
        content: r'''
09/08/2026
## Entorno, Dart y orientación a objetos

Flutter trae el SDK para compilar y probar la app, Dart es el lenguaje. FVM fija versión por proyecto, apuntar el editor al SDK correcto. En lib código, pubspec para paquetes y recursos, test para pruebas. VS Code con extensiones para correr y depurar.

### Variables, colecciones y funciones

final decide una vez al ejecutar; const se conoce al compilar. List orden, Set sin repes, Map clave y valor. if para condición, for para recorrer, switch para separar estados. Funciones con parámetros nombrados ayudan a leer; callback anónimo para evento chico.

### Clases y null safety

Clase Nota define campos y constructor; varias instancias con datos distintos. Encapsular estado, usar interfaz/override si piezas tienen mismo contrato y distinto comportamiento. Heredar cuando tiene sentido compartir contrato, componer widgets normal. String? puede faltar, ?? da valor si null. Evitar ! por costumbre, revisar antes. Dato obligatorio con required.

19/08/2026
## Composición declarativa de widgets

build describe cómo se ve según datos. BuildContext ubica el widget en el árbol, para buscar tema o navegación por arriba. Text/estilo, Image/fit, Icon/tamaño. Container puede poner decorado y margen. Padding espacio dentro de zona, margin espacio hacia afuera del contenedor. EdgeInsets define lados, SizedBox separa o pide tamaño.

Sacar tarjeta repetida a widget chico que recibe título, texto y callback. Que la tarjeta no cargue toda la BD. Si solo una línea con nombre claro no crear otra clase por deporte.

29/08/2026
## Layout y restricciones

Padre da restricciones, hijo elige tamaño dentro, padre ubica. Tight cuando min=max, loose deja escoger hasta máx. Unbounded se da en eje del scroll, ojo con Expanded en ese eje. Row horizontal, Column vertical, Expanded llena espacio asignado, Flexible puede usar menos; Spacer para repartir hueco.

### Superposición y desborde

Stack para texto sobre imagen; Positioned da bordes, Alignment ubica, StackFit afecta tamaño de hijos sin posición, clipBehavior recorta si toca. Wrap baja a otra línea, spacing entre elementos y runSpacing entre filas. Para overflow mirar constraints en Inspector antes de cambiar tipografía. En la práctica poner texto largo en Flexible dentro de Row arregló la etiqueta.
''',
      ),
      (
        topic: 'Experiencia de usuario e interacción',
        createdOn: '2026-09-24',
        updatedOn: '2026-10-08',
        media: _ExampleMedia.none,
        content: r'''
24/09/2026
## Interfaces adaptativas, responsivas y accesibles

Nos pasó que en tablet se veía bien y en cel el botón salía cortado. Con LayoutBuilder miro el **ancho que recibe el widget**, no el ancho total. MediaQuery para tamaño de pantalla, orientación, escala de texto y otras cosas del dispositivo.

### Puntos de ruptura

Para el ejercicio, si el panel tiene menos de 600 px lógicos, una columna. Si hay más ancho, lista a la izq y detalle al lado. 600 es lo que sirvió para ese diseño, no asumir que todos los casos usan igual.

probar con letra grande, lista larga y pantalla girada. Si el botón todavía no entra, revisar qué puede desplazarse. Achicar todo hacía ilegible el texto.

28/09/2026
## Temas visuales

MaterialApp recibe ThemeData y tema oscuro, ThemeMode decide sistema/claro/oscuro. En ColorScheme roles como surface, onSurface, primary. Si fijo texto negro se pierde en oscuro. usar textTheme y estilos del componente desde tema, centralizar valores que se repiten.

Guardar preferencia de modo, leer antes de aplicar. Probar estado normal, seleccionado y deshabilitado, que ambos fondos tengan contraste.

02/10/2026
## Ciclo de vida, eventos y estado local

Stateless si la vista depende solo de datos que recibe. Stateful para estado propio que cambia. initState una vez al crear el State, build varias veces, didUpdateWidget si recibe configuración nueva, dispose para controlador y listener. No hacer petición adentro de build.

setState avisa reconstrucción después del cambio sincrónico. Para lista, crear copia con el nuevo elemento ayuda a evitar cambiar la referencia compartida. Pasar callbacks desde arriba y revisar mounted al volver de await antes de tocar estado.

08/10/2026
## Formularios, navegación y servicios remotos

Form con GlobalKey para pedir validate, TextFormField tiene validator que devuelve error o null. Controller lee texto, limpiar espacios, dispose al salir. Reutilizar regla de requerido si aparece en varias pantallas. Al guardar no lanzar si falta dato.

### Rutas y operaciones asíncronas

Navigator.push añade pantalla, pop devuelve dato si hay. Esperar resultado con await si quiero actualizar lista. Future completa con valor o error, try/catch y finalmente bajar cargando. Tocar enviar dos veces mientras espera puede repetir el pedido, desactivar.

### Servicios REST

GET lee, POST suele crear o mandar operación según API. PUT envía representación completa para reemplazar, PATCH cambia parte. Comprobar status antes de parsear JSON. Convertir a modelo, mostrar error o vacío sin dejar spinner eterno. Ej: 200 trae lista, 404 en detalle puede decir no encontrado.
''',
      ),
      (
        topic: 'Arquitectura, persistencia y seguridad',
        createdOn: '2026-10-22',
        updatedOn: '2026-11-27',
        media: _ExampleMedia.none,
        content: r'''
22/10/2026
## Arquitectura limpia

Presentación arma pantallas, dominio dice reglas y contratos, datos implementa acceso a BD/API. Dominio no importa Flutter ni cliente HTTP. Entidad Nota habla del problema, DTO de JSON/BD habla de su formato. Caso de uso coordina, repo abstrae dónde se guarda.

### SOLID y organización por módulos

Cambiar almacenamiento sin cambiar la regla. SRP una razón de cambio, interfaces con lo necesario, usar sustituciones que respeten contrato, permitir extender y depender de abstracciones. get_it une implementación y puerto en arranque. En diagrama flechas hacia contratos de dominio. Separar por feature y revisar que paquetes no formen ciclos.

31/10/2026
## Persistencia local y offline-first

Drift define tablas/consultas sobre SQLite. DAO junta consultas, mapeo fila a entidad al salir de Data. CRUD = crear, leer, actualizar, eliminar. Claves y restricciones evitan duplicados o filas colgadas. Usar transacción si cambio nota y tags y deben quedar juntos.

Si flujo es offline-first leer local primero; si existe remoto, definir sincronización, conflictos y reintentos. Si cambia esquema, subir versión y migrar datos existentes. Probar con una copia de versión anterior, no solo BD nueva. En UI traducir error de guardado en acción clara.

07/11/2026
## Protección de información y sesión

En reposo: archivo y copia. En tránsito: TLS. En uso: acceso del proceso y pantallas/logs. Mirar qué se expone si copian almacenamiento o teléfono compartido. flutter_secure_storage delega almacenamiento seguro a mecanismos de plataforma, Keystore en Android y Keychain en Apple, según implementación.

Token no en repo ni log. Guardar mínimo, renovar y limpiar según sesión; al cambiar cuenta no reutilizar credenciales. OWASP MASVS da requisitos, MASWE ayuda ubicar debilidades de móvil, comprobar con casos y almacenamiento real.

16/11/2026
## Estado compartido con Riverpod

setState bien para toggle local. Para misma lista en dos pantallas, provider comparte y controla dependencias. Provider para valores/servicios, FutureProvider para resultado asíncrono. Notifier para estado que responde a acciones. @riverpod genera el código de conexión si se usa generador.

Construir provider del contrato, luego caso de uso y estado. UI refleja carga, datos y error. En test sobrescribir proveedor por fake. No llamar dos veces a la API desde dos widgets si ya observan mismo estado.

27/11/2026
## Integración con Git y GitHub

En staging solo archivos del cambio, commit explica qué cambió. pull actualiza según flujo y push sube rama. Para trabajar juntos rama por tarea, resolver conflicto mirando intención de ambos lados. Merge conserva historial, squash puede dejar un commit del PR según regla del repo.

En PR decir qué se probó y pedir revisión de navegación, servicio y persistencia. .gitignore para caché, config local y claves; no sirve para quitar un secreto que ya se publicó. Integrar rutas y estados de error en el recorrido real, no solo cada clase sola. Profe pidió poder retomar por commits chicos.
''',
      ),
    ],
  ),
  (
    name: 'Arquitectura Empresarial',
    color: 0xFFD9BDC6,
    notes: [
      (
        topic: 'Fundamentos, gobernanza y visión',
        createdOn: '2026-08-12',
        updatedOn: '2026-08-31',
        media: _ExampleMedia.none,
        content: r'''
12/08/2026
## Arquitectura empresarial y TOGAF

Vieron 4 dominios: negocio (qué hacemos), datos (qué información), aplicaciones (qué sistemas) y tecnología (dónde corre). Caso reclamos: decisión negocio de ver estado requiere datos de ticket, app y plataforma. Alinear con la meta, no arrancar eligiendo proveedor.

### ADM y repositorio

ADM guía trabajo de arquitectura por fases con revisiones. Entregables sirven para acordar alcance y decisiones. En el repositorio dejar modelos, principios y estándares versionados. Continuum clasifica soluciones de genéricas a las de la organización, ayuda a ver qué puedo reutilizar.

### Capacidad y niveles

Capacidad arquitectónica = gente, forma de trabajo y gobierno para sostenerlo. Conceptual explica el qué, lógico organiza sin decidir productos, físico ya define detalle. Arquitectura de referencia da patrón reutilizable, ajustar a restricciones de este caso.

20/08/2026
## Fase Preliminar, principios y gobierno

Mirar áreas, flujo real, sistemas y quién toma decisiones. Alcance del piloto: solicitudes internas de 2 áreas. Principio: registrar una sola vez. Restricción: usar identidad corporativa. Estándar: identificador único de solicitud y formato acordado. Revisar conformidad al integrar, no esperar al final.

### Responsables e interesados

Patrocinador aprueba, comité revisa excepciones, dueños del proceso y datos validan cambios. Usar matriz de interesados y mapas de proceso. Rastrear problema → objetivo → regla → modelo. Si cambio una regla, ver entregables afectados.

31/08/2026
## Fase A, visión y requisitos estratégicos

Problema: saber quién tiene solicitud exige mandar correo. Objetivo medible: consultar estado y bajar tiempo de atención de 48 a 24 h. Interesados mesa, solicitante, jefatura. Escenario normal y urgente, definir qué queda fuera por ahora.

Visión: entrada única con seguimiento, sin bajar al diseño de BD. Valor en menos retrabajo y atención más previsible. Riesgo integración con directorio, restricción presupuesto. Revisar indicadores y obtener aprobación del alcance antes de modelar en detalle.
''',
      ),
      (
        topic: 'Arquitectura de negocio y aplicaciones',
        createdOn: '2026-09-26',
        updatedOn: '2026-10-10',
        media: _ExampleMedia.none,
        content: r'''
26/09/2026
## Fase B y arquitectura de negocio

Primero **AS-IS**, como se trabaja ahora. En el caso de solicitudes llegan por correo, alguien las copia en Excel y el responsable se entera después. El problema no era solo el software, tampoco estaba claro quién las atendía.

### TO-BE y brechas

En el TO-BE se registra una vez, se asigna responsable y se puede ver el estado. Brechas: falta regla de asignación, nadie mide cuánto demora y hay que capacitar a los que reciben solicitudes. Dijo profe que dibujemos quién hace cada paso antes de decidir qué sistema comprar.

RACI del ejemplo: quien atiende hace el trabajo, jefatura responde por el resultado, otras áreas se consultan o se enteran. Revisar dónde queda aprobación de casos especiales.

### Capacidades, funciones y controles

Capacidad es lo que la organización puede hacer, p. ej. atención de solicitudes. Servicio es lo ofrecido a quien pide. Función agrupa tareas, regla dice condición (urgentes antes, si cumplen criterio). Control del TO-BE: registrar quién asignó y cuándo, conservar estados válidos. Capacitar a mesa y coordinar los cambios de rol.

03/10/2026
## Ingeniería y gestión de requisitos

Negocio: bajar tiempo. Funcional: consultar estado. No funcional: la consulta debe responder en el tiempo acordado bajo carga de prueba. Restricción: inicio con cuenta corporativa. Prioridad según valor y riesgo, poner prueba de aceptación concreta. Rastrear requisito al paso de proceso y al componente que lo cumple.

### Autorización, integridad y continuidad

Solicitante ve las suyas, mesa asigna según rol; no permitir estado imposible. Log con quién, cuándo y qué cambió. Si cae sistema, tener operación temporal y reconciliar al volver. Validar en recorrido con usuarios y roles reales, comprobar arquitectura objetivo soporta cada requisito.

10/10/2026
## Fase C y arquitectura de aplicaciones

Inventario: directorio, web de solicitudes y reportes. Catálogo dice qué servicio brinda cada uno y quién es dueño. Diagrama de componentes muestra interfaces, secuencia muestra qué pasa en el alta. Flujos necesitan contrato, formato, respuesta de error y límite con sistemas que ya existen.

Prototipo para saber si encuentran estado rápido. Roles de lectura y de atención separados. Medir tiempos, cuidar dependencias para que cambiar el reporte no rompa el registro. Registrar qué componente conserva el dato original.
''',
      ),
      (
        topic: 'Arquitectura de datos e integración',
        createdOn: '2026-10-27',
        updatedOn: '2026-11-30',
        media: _ExampleMedia.none,
        content: r'''
27/10/2026
## Fase C y arquitectura de datos

Preguntar qué dato persiste, dueño, nivel de calidad y disponibilidad. Catálogo de Solicitud con id, fecha y estado. Usuario abre varias solicitudes; cada solicitud guarda cambios. Regla: id único y estado válido. Modelo **conceptual** entidades, lógico atributos y relaciones, físico tablas, índices y tipos.

### Integridad, centralización e historial

Normalizar para no copiar nombre del usuario en cada registro. BD central sirve de fuente para sedes. Si hay caché o trabajo sin Internet decidir cómo sincronizar y resolver edición simultánea. Bitácora conserva quién, cuándo y antes/después; accesos por rol, respaldo y cifrado según datos.

11/11/2026
## Estándares e integración de arquitecturas

Tecnología se elige por interoperabilidad, soporte, costos y requisitos. API con contrato de campos y formatos; decidir zona horaria y códigos de estado. Revisar consistencia: el proceso autoriza cerrar una solicitud, el componente aplica regla y el modelo guarda estado/fecha.

### Cambios y conformidad

Seguridad transversal: identidad, permisos y auditoría en toda relación. Gobierno pide revisar cambios que afectan otro módulo. Riesgo: actualizo interfaz y sistema legado sigue mandando campos viejos. versionar contratos e inventariar dependencias. Registrar decisión y comprobar conformidad en integración.

30/11/2026
## Brechas, viabilidad y evolución

AS-IS y TO-BE lado a lado. Brechas en personas, datos y sistemas. Estimar costo implementación y operación, ahorro de tiempo, riesgo de migrar. Si ahorro depende de que todos adopten, ponerlo como supuesto. Priorizar paquetes: limpiar catálogo antes de migrar, luego seguimiento y reportes.

Hoja de ruta con responsables, hitos y arquitectura de transición. Medir tasa de solicitudes resueltas, tiempo y satisfacción después de despliegue, comparar con base. Si tiempos no bajan, revisar casos lentos y ajustar flujo antes de declarar beneficio.
''',
      ),
    ],
  ),
];
